import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:mangayomi/eval/model/m_source.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    as flutter_inappwebview;
import 'package:mangayomi/models/settings.dart';
import 'package:http/io_client.dart';
import 'package:mangayomi/services/http/rhttp/src/model/settings.dart';
import 'package:mangayomi/utils/log/log.dart';
import 'package:mangayomi/services/http/rhttp/rhttp.dart' as rhttp;
import 'package:mangayomi/services/http/doh/doh_resolver.dart';
import 'package:mangayomi/services/http/doh/doh_providers.dart';
import 'package:mangayomi/services/http/doh/doh_custom_store.dart';
import 'package:mangayomi/services/http/cf_proxy_store.dart';
import 'package:mangayomi/services/http/cookie_domain.dart';
import 'package:mangayomi/services/remote_webview/remote_webview_host.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/login_domains.dart';
import 'package:mangayomi/services/source_login_store.dart';
import 'package:mangayomi/services/http/cookie_jar.dart';
import 'package:mangayomi/src/rust/frb_generated.dart' show RustLib;

flutter_inappwebview.WebViewEnvironment? webViewEnvironment;
String? customDns;

// Per un'API dichiarata dall'estensione la home su un altro host non
// dimostra che i dati siano disponibili. Non aprire nei controlli interattivi
// ricerche, parametri o identificativi privati della singola richiesta.
String? declaredApiPage(Uri? request, String? api, String? base) {
  final declared = Uri.tryParse(api ?? '');
  final main = Uri.tryParse(base ?? '');
  if (request == null ||
      request.scheme != 'https' ||
      request.host.isEmpty ||
      request.userInfo.isNotEmpty ||
      declared == null ||
      declared.scheme != 'https' ||
      declared.host.isEmpty ||
      declared.userInfo.isNotEmpty ||
      request.origin != declared.origin ||
      (main != null &&
          main.scheme == 'https' &&
          main.host.isNotEmpty &&
          main.origin == declared.origin)) {
    return null;
  }
  final path = request.path;
  final publicList = RegExp(r'^/[a-z]{2,20}/?$').hasMatch(path);
  return '${declared.origin}${publicList ? path : '/'}';
}

// Ogni operazione della fonte ha il suo stato. Una verifica durante la
// lettura di un'altra scheda non deve nascondere gli errori della ricerca.
class SourceBrowserCheck {
  SourceBrowserCheck(this.name, {this.onStarted, this.manualRetry = false});
  final String? name;
  final void Function()? onStarted;
  final bool manualRetry;
  bool started = false;
  bool blocked = false;
  String? blockedHost;
  String? blockedPage;
  final _checkedOrigins = <String>{};
  bool firstAttempt(Uri uri) => _checkedOrigins.add(uri.origin);
  final _sessions = <int, Future<SourceLoginSession?>>{};
  static final _key = Object();
  static SourceBrowserCheck? get current =>
      Zone.current[_key] as SourceBrowserCheck?;
  Future<T> run<T>(Future<T> Function() operation) =>
      runZoned(operation, zoneValues: {_key: this});

  Future<SourceLoginSession?> readSession(int id) =>
      _sessions.putIfAbsent(id, () => sourceLoginStore.readSession(id));

  void note(String phase) {
    recordDiagnosis(kind: 'verifica', sourceName: name, message: phase);
  }

  void begin() {
    if (started) return;
    started = true;
    note('Cloudflare: rilevata una pagina di verifica.');
    onStarted?.call();
  }

  // Un elenco può consultare più URL. Se la fonte recupera con una seconda
  // risposta, non attribuire il successivo errore alla vecchia verifica.
  void receivedResponse(Uri? address, int status) {
    if (address == null || status < 200 || status >= 600) return;
    if (blocked && address.host == blockedHost) {
      blocked = false;
      blockedHost = null;
      blockedPage = null;
    }
    if (started && !blocked) {
      note('Controllo concluso su ${address.host}: HTTP $status.');
      started = false;
    }
  }

  String failure(Object error, String? base, {String? api}) {
    final message = error.toString();
    final marker = message.contains('NEEDS_USER_VERIFICATION');
    if (!marker &&
        RegExp(
          r'\b(?:401|404|410|429|451|timeout|timed out|annullata)\b|accesso negato|connessione non riuscita|failed host lookup|NOT_LOGGED_IN|LOGIN_FAILED',
          caseSensitive: false,
        ).hasMatch(message)) {
      return message;
    }
    if (manualRetry && (blocked || marker)) {
      return 'Il sito non ha confermato la verifica. Riprova più tardi.';
    }
    // Il segnale generico della fonte può indicare la home, ma il controllo
    // ricevuto dal client riguarda l'API dichiarata. Un captcha esplicito
    // del forum ha invece il proprio indirizzo e non va sostituito.
    final page = declaredApiPage(Uri.tryParse(blockedPage ?? ''), api, base);
    if (blocked && page != null) {
      return 'NEEDS_USER_VERIFICATION $page Cloudflare: verifica richiesta dal sito.';
    }
    if (!blocked || marker || base == null || !base.startsWith('https://')) {
      return message;
    }
    final uri = Uri.tryParse(base);
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return message;
    }
    if (blockedHost != null &&
        blockedHost != uri.host &&
        blockedHost != Uri.tryParse(api ?? '')?.host) {
      return message;
    }
    return 'NEEDS_USER_VERIFICATION ${uri.origin}/ Cloudflare: il sito richiede un controllo.';
  }
}

class MClient {
  MClient();

  // La 0.9.97 usava il client sullo stesso isolate che avviava Rust.
  // Il ponte Dart ha stato locale a ogni isolate: il solo avvio in main
  // non prepara né i worker delle fonti né quelli della diagnosi.
  static Future<void>? _sourceNetwork;

  static Future<void> prepareSourceNetwork() =>
      _sourceNetwork ??= _prepareSourceNetwork();

  static Future<void> _prepareSourceNetwork() async {
    if (RustLib.instance.initialized) return;
    try {
      await RustLib.init();
    } catch (error) {
      // Alcune piattaforme di test non includono la libreria. Mantenere
      // esplicito il client usato, senza ripetere richieste HTTP rifiutate.
      recordDiagnosis(
        kind: 'http',
        message:
            'Client nativo non disponibile (${error.runtimeType}). Uso il client Dart.',
      );
    }
  }

  static final defaultClient = IOClient(HttpClient());
  static final Map<rhttp.ClientSettings, Client> rhttpPool = {};
  static Client httpClient({
    Map<String, dynamic>? reqcopyWith,
    rhttp.ClientSettings? settings,
    bool dedicated = false,
  }) {
    if (!(reqcopyWith?["useDartHttpClient"] ?? false) &&
        RustLib.instance.initialized) {
      try {
        settings ??= rhttp.ClientSettings(
          throwOnStatusCode: false,
          proxySettings: reqcopyWith?["noProxy"] ?? false
              ? const rhttp.ProxySettings.noProxy()
              : null,
          timeout: reqcopyWith?["timeout"] != null
              ? Duration(seconds: reqcopyWith?["timeout"])
              : null,
          timeoutSettings: TimeoutSettings(
            connectTimeout: reqcopyWith?["connectTimeout"] != null
                ? Duration(seconds: reqcopyWith?["connectTimeout"])
                : null,
          ),
          tlsSettings: rhttp.TlsSettings(
            verifyCertificates: reqcopyWith?["verifyCertificates"] ?? false,
          ),
          // rhttp follows redirects itself and ignores Request.followRedirects.
          // XenForo login needs the 303, Location, and Set-Cookie of the POST.
          redirectSettings: redirectSettingsFor(reqcopyWith),
        );
        final redirect = redirectSettingsFor(reqcopyWith);
        if (redirect != null && settings.redirectSettings != redirect) {
          settings = settings.copyWith(redirectSettings: redirect);
        }
        // A cancelled request closes its own client. The shared pool must
        // stay open for every other request.
        if (dedicated) {
          return rhttp.RhttpCompatibleClient.createSync(settings: settings);
        }
        return rhttpPool.putIfAbsent(settings, () {
          return rhttp.RhttpCompatibleClient.createSync(settings: settings);
        });
      } catch (error) {
        if (dedicated) {
          recordDiagnosis(
            kind: 'http',
            message:
                'Creazione del client nativo non riuscita (${error.runtimeType}). Uso il client Dart.',
          );
        }
      }
    }
    if (dedicated) return IOClient(HttpClient());
    return defaultClient;
  }

  static InterceptedClient init({
    MSource? source,
    Map<String, dynamic>? reqcopyWith,
    rhttp.ClientSettings? settings,
    bool showCloudFlareError = true,
    bool useDefaultUserAgent = false,
    bool dedicated = false,
  }) {
    final appSettings = settingsRepository.currentOrNull;
    final useDoH = appSettings?.doHEnabled ?? false;
    final doHProviderId = appSettings?.doHProviderId;

    DnsSettings? dnsSettings;

    if (useDoH && doHProviderId != null) {
      // Use DoH resolver with the selected provider — either a preset or, when
      // the custom sentinel id is set, one built from the user's saved URL.
      final provider = doHProviderId == DoHProviders.customId
          ? (DohCustomStore.url.trim().isNotEmpty
                ? DoHProviders.custom(DohCustomStore.url.trim())
                : null)
          : DoHProviders.byId[doHProviderId];
      if (provider != null) {
        dnsSettings = DnsSettings.dynamic(
          resolver: (host) => DoHResolver.resolve(host, provider: provider),
        );
      }
    } else if (customDns != null && customDns!.trim().isNotEmpty) {
      // Fallback to custom static DNS
      dnsSettings = DnsSettings.dynamic(resolver: (host) async => [customDns!]);
    }

    // Apply DNS settings if configured
    final clientSettings = dnsSettings != null
        ? settings?.copyWith(dnsSettings: dnsSettings) ??
              ClientSettings(dnsSettings: dnsSettings)
        : settings;

    final sourceName = source?.name;
    final transport = httpClient(
      settings: clientSettings,
      reqcopyWith: reqcopyWith,
      dedicated: dedicated,
    );
    return InterceptedClient.build(
      client: transport,
      retryPolicy: ResolveCloudFlareChallenge(
        showCloudFlareError,
        sourceBaseUrl: source?.baseUrl,
      ),
      interceptors: [
        MCookieManager(
          reqcopyWith,
          useDefaultUserAgent: useDefaultUserAgent,
          sourceId: source?.id,
          sourceBaseUrl: source?.baseUrl,
        ),
        LoggerInterceptor(
          showCloudFlareError,
          sourceName: sourceName,
          nativeTransport: transport is rhttp.RhttpCompatibleClient,
        ),
      ],
    );
  }

  // Cookies and Cloudflare clearance are shared across a site and its
  // subdomains (`www.iwara.tv` and `api.iwara.tv`). A plain `contains` check
  // also treated unrelated hosts as a match.
  static bool _hostsMatch(String a, String b) => hostsShareClearance(a, b);

  static Future<void> ensureCookieJar() async {
    try {
      await cookieJar.reloadFromDisk();
      if (cookieJar.hasSnapshot || cookieJar.memory.isNotEmpty) {
        cookieJar.dropExpired();
        return;
      }
      final legacy = settingsRepository.currentOrNull?.cookiesList ?? [];
      for (final entry in legacy) {
        final host = entry.host;
        final cookie = entry.cookie;
        if (host == null || cookie == null || cookie.isEmpty) continue;
        cookieJar.importLegacy(host, cookie);
      }
    } catch (_) {}
  }

  static Future<void> persistCookieJar() async {
    try {
      cookieJar.dropExpired();
      await cookieJar.save();
      final flattened = cookieJar.flattenedByHost();
      await settingsRepository.updateLocalState((s) {
        s.cookiesList = [
          for (final entry in flattened.entries)
            MCookie()
              ..host = entry.key
              ..cookie = entry.value,
        ];
      });
    } catch (_) {}
  }

  static Map<String, String> getCookiesPref(
    String url, {
    List<MCookie>? cookiesList,
  }) {
    final uri = Uri.parse(url);
    if (cookiesList == null) {
      cookieJar.dropExpired();
      final fromJar = cookieJar.cookieHeader(uri);
      if (fromJar.isNotEmpty) {
        return {HttpHeaders.cookieHeader: fromJar};
      }
      if (cookieJar.hasSnapshot) return {};
    }
    cookiesList ??= settingsRepository.currentOrNull?.cookiesList ?? [];
    if (cookiesList.isEmpty) return {};
    final host = uri.host;
    final matching = cookiesList.where(
      (element) =>
          element.host != null &&
          element.cookie != null &&
          element.cookie!.isNotEmpty &&
          _hostsMatch(host, element.host!),
    );
    if (matching.isEmpty) return {};
    final cookieMap = <String, String>{};
    for (final entry in matching) {
      for (final pair in entry.cookie!.split(';')) {
        final trimmed = pair.trim();
        if (trimmed.isEmpty) continue;
        final parts = trimmed.split('=');
        if (parts.length >= 2) {
          final key = parts[0].trim();
          final val = parts.sublist(1).join('=').trim();
          cookieMap[key] = val;
        }
      }
    }
    if (cookieMap.isEmpty) return {};
    final combined = cookieMap.entries
        .map((e) => '${e.key}=${e.value}')
        .join('; ');
    return {HttpHeaders.cookieHeader: combined};
  }

  static Future<void> setCookie(
    String url,
    String ua,
    flutter_inappwebview.InAppWebViewController? webViewController, {
    String? cookie,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' && uri.scheme != 'http' ||
        uri.host.isEmpty) {
      return;
    }
    final values = <String>[];
    if (cookie != null && cookie.isNotEmpty) {
      values.addAll(splitSetCookieHeader(cookie));
    } else if (!Platform.isLinux) {
      final cookies =
          await flutter_inappwebview.CookieManager.instance(
            webViewEnvironment: webViewEnvironment,
          ).getCookies(
            url: flutter_inappwebview.WebUri(url),
            webViewController: webViewController,
          );
      for (final c in cookies) {
        final domain = c.domain ?? '';
        final expiry = c.expiresDate;
        if (domain.isNotEmpty &&
            !domainMatches(
              uri.host,
              domain.replaceFirst(RegExp(r'^\.'), ''),
              hostOnly: !domain.startsWith('.'),
            )) {
          continue;
        }
        // Non allargare al dominio principale i cookie riservati all'host.
        values.add(
          [
            '${c.name}=${c.value}',
            'Path=${c.path ?? '/'}',
            if (domain.startsWith('.')) 'Domain=$domain',
            if (expiry != null && expiry > 0)
              'Expires=${HttpDate.format(DateTime.fromMillisecondsSinceEpoch(expiry, isUtc: true))}',
            if (c.isSecure == true) 'Secure',
            if (c.isHttpOnly == true) 'HttpOnly',
          ].join('; '),
        );
      }
    }
    if (values.isEmpty) return;
    await ensureCookieJar();
    final before = cookieJar.revision;
    cookieJar.mergeNameValues(uri, values);
    cookieJar.rememberBrowser(uri, normalizeUserAgent(ua));
    if (before != cookieJar.revision) await persistCookieJar();
  }

  static List<MCookie> removeCookiesForHost(
    List<MCookie> allCookies,
    String host,
  ) {
    return allCookies
        .where((cookie) => !_hostsMatch(host, cookie.host!))
        .toList();
  }

  static Future<void> deleteAllCookies(String url) async {
    await ensureCookieJar();
    cookieJar.clearHost(Uri.parse(url).host);
    await persistCookieJar();
  }

  /// Disconnette solo il sito scelto, senza svuotare tutto il browser.
  static Future<void> clearBrowserLogin(String url) async {
    final site = Uri.parse(url);
    if (site.scheme != 'https' || site.host.isEmpty) {
      throw ArgumentError('Origine di accesso non valida');
    }
    try {
      if (!Platform.isLinux) {
        final manager = flutter_inappwebview.CookieManager.instance(
          webViewEnvironment: webViewEnvironment,
        );
        final target = flutter_inappwebview.WebUri(url);
        // iOS richiede i valori esatti del dominio e del percorso. Evita
        // anche le corrispondenze per solo suffisso restituite dal sistema.
        bool applies(flutter_inappwebview.Cookie cookie) {
          final domain = cookie.domain ?? '';
          if (domain.isEmpty) return Platform.isAndroid;
          final name = domain.replaceFirst(RegExp(r'^\.'), '');
          return registrableDomain(name) == registrableDomain(site.host) &&
              domainMatches(site.host, name, hostOnly: !domain.startsWith('.'));
        }

        final cookies = await manager.getCookies(url: target);
        final scopes = {
          for (final cookie in cookies.where(applies))
            (cookie.domain, cookie.path ?? '/'),
        };
        for (final (domain, path) in scopes) {
          await manager.deleteCookies(url: target, domain: domain, path: path);
        }
        if ((await manager.getCookies(url: target)).any(applies)) {
          throw StateError('Il sito ha ancora una sessione nel browser.');
        }
      }
    } finally {
      await ensureCookieJar();
      cookieJar.clearBrowserSession(site.host);
      await persistCookieJar();
    }
  }

  static Future<void> captureResponseCookies(BaseResponse response) async {
    final uri = response.request?.url;
    if (uri == null) return;
    final header = setCookieHeader(response.headers);
    if (header == null || header.trim().isEmpty) return;
    await ensureCookieJar();
    final before = cookieJar.revision;
    cookieJar.mergeSetCookie(uri, header);
    if (before != cookieJar.revision) await persistCookieJar();
  }
}

class MCookieManager extends InterceptorContract {
  MCookieManager(
    this.reqcopyWith, {
    this.useDefaultUserAgent = false,
    this.sourceId,
    this.sourceBaseUrl,
  });

  Map<String, dynamic>? reqcopyWith;
  final bool useDefaultUserAgent;
  final int? sourceId;
  final String? sourceBaseUrl;

  @override
  Future<BaseRequest> interceptRequest({required BaseRequest request}) async {
    await MClient.ensureCookieJar();
    final settings = settingsRepository.currentOrNull;
    final cookie = MClient.getCookiesPref(request.url.toString());
    // Prefer the User-Agent saved with the clearance. Settings written on the
    // main isolate are not always visible to a worker before the retry.
    final solvedUa = cookieJar.browserAgent(request.url);
    applyStoredRequestHeaders(
      request,
      cookieHeaders: cookie,
      userAgent: solvedUa,
      fallbackUserAgent: useDefaultUserAgent
          ? sourceDefaultUserAgent(settings?.userAgent, isIOS: Platform.isIOS)
          : settings?.userAgent ?? defaultUserAgent,
      useDefaultUserAgent: useDefaultUserAgent,
    );
    final id = sourceId;
    if (id != null) {
      final session =
          await (SourceBrowserCheck.current?.readSession(id) ??
              sourceLoginStore.readSession(id));
      if (session != null &&
          loginSessionAllowedForHost(
            request.url.host,
            sourceBaseUrl: session.sourceBaseUrl ?? sourceBaseUrl,
            allowedLoginDomains: session.allowedLoginDomains,
          )) {
        applyLoginSession(request, session);
      }
    }
    try {
      if (reqcopyWith != null) {
        if (reqcopyWith!["followRedirects"] != null) {
          request.followRedirects = reqcopyWith!["followRedirects"];
        }
        if (reqcopyWith!["maxRedirects"] != null) {
          request.maxRedirects = reqcopyWith!["maxRedirects"];
        }
        if (reqcopyWith!["contentLength"] != null) {
          request.contentLength = reqcopyWith!["contentLength"];
        }
        if (reqcopyWith!["persistentConnection"] != null) {
          request.persistentConnection = reqcopyWith!["persistentConnection"];
        }
      }
    } catch (_) {}
    return request;
  }

  @override
  Future<BaseResponse> interceptResponse({
    required BaseResponse response,
  }) async {
    await MClient.captureResponseCookies(response);
    return response;
  }
}

/// Linux WebViews can persist `navigator.userAgent` as a JSON string, including
/// the outer quotes. Normalize both newly captured and already saved values so
/// they cannot keep producing rejected requests after an app update.
@visibleForTesting
String normalizeUserAgent(String userAgent) {
  final value = userAgent.trim();
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is String) return decoded.trim();
    } catch (_) {}
  }
  return value;
}

/// Applies the configured browser identity as a fallback. Extensions that need
/// a source-specific user agent keep their explicit header.
@visibleForTesting
void applyDefaultUserAgent(BaseRequest request, String? userAgent) {
  if (hasUserAgentHeader(request.headers) || userAgent == null) return;

  final normalized = normalizeUserAgent(userAgent);
  if (normalized.isNotEmpty) {
    request.headers[HttpHeaders.userAgentHeader] = normalized;
  }
}

@visibleForTesting
bool hasUserAgentHeader(Map<String, String> headers) =>
    headers.keys.any((key) => key.toLowerCase() == HttpHeaders.userAgentHeader);

// Il valore predefinito descrive una WebView Android e su iOS non va usato.
// Non mandare nulla, come faceva la 145, non è un'alternativa: diversi siti
// rispondono 403 a chi non si dichiara, anche quando la fonte è corretta.
// Non modificare le scelte esplicite dell'utente o della fonte.
String sourceDefaultUserAgent(String? setting, {required bool isIOS}) {
  final value = normalizeUserAgent(setting ?? defaultUserAgent);
  if (isIOS && value == defaultUserAgent) return defaultIosUserAgent;
  return value;
}

@visibleForTesting
void applyStoredRequestHeaders(
  BaseRequest request, {
  required Map<String, String> cookieHeaders,
  required String? userAgent,
  String? fallbackUserAgent,
  required bool useDefaultUserAgent,
}) {
  if (cookieHeaders.isNotEmpty) {
    final stored = cookieHeaders[HttpHeaders.cookieHeader];
    final existing = request.headers[HttpHeaders.cookieHeader];
    if (existing == null) {
      request.headers.addAll(cookieHeaders);
    } else if (stored != null) {
      // A source that sends its own cookie header must still receive the
      // clearance cookie a browser solve saved, or every request to that host
      // pays for another solve that the site has already answered.
      final sent = existing
          .split(';')
          .map((pair) => pair.split('=').first.trim())
          .toSet();
      final extra = stored
          .split(';')
          .map((pair) => pair.trim())
          .where(
            (pair) =>
                pair.isNotEmpty && !sent.contains(pair.split('=').first.trim()),
          );
      if (extra.isNotEmpty) {
        request.headers[HttpHeaders.cookieHeader] =
            '$existing; ${extra.join('; ')}';
      }
    }
  }
  // Il valore predefinito non identifica il browser che ha effettuato
  // la verifica: non deve sostituire quello esplicito dell'estensione.
  final browser = normalizeUserAgent(userAgent ?? '');
  if (cookieHeaders.isNotEmpty || useDefaultUserAgent) {
    applyDefaultUserAgent(
      request,
      browser.isEmpty ? fallbackUserAgent : browser,
    );
  }
  if (browser.isEmpty || cookieHeaders.isEmpty) return;

  // Solo se la richiesta usa effettivamente il dato della stessa origine.
  // Non basta una sottostringa o un valore fornito dalla fonte stessa.
  String? verificationPair(String? header) {
    for (final part in (header ?? '').split(';')) {
      final pair = part.trim();
      const prefix = 'cf_clearance=';
      if (pair.startsWith(prefix) && pair.length > prefix.length) return pair;
    }
    return null;
  }

  final saved = verificationPair(cookieHeaders[HttpHeaders.cookieHeader]);
  if (saved != null &&
      saved == verificationPair(request.headers[HttpHeaders.cookieHeader])) {
    request.headers[HttpHeaders.userAgentHeader] = browser;
  }
}

/// Redirect policy for the rhttp client. `followRedirects: false` must disable
/// redirects in the native client; setting the flag only on [BaseRequest] is
/// ignored by rhttp.
rhttp.RedirectSettings? redirectSettingsFor(Map<String, dynamic>? reqcopyWith) {
  if (reqcopyWith == null) return null;
  if (reqcopyWith['followRedirects'] == false) {
    return const rhttp.RedirectSettings.noRedirects();
  }
  final maxRedirects = reqcopyWith['maxRedirects'];
  if (maxRedirects is num) {
    return rhttp.RedirectSettings.limited(maxRedirects.toInt());
  }
  return null;
}

/// Adds a saved login session without dropping headers the source already set.
@visibleForTesting
void applyLoginSession(BaseRequest request, SourceLoginSession session) {
  session.headers.forEach((key, value) {
    final exists = request.headers.keys.any(
      (header) => header.toLowerCase() == key.toLowerCase(),
    );
    if (!exists && value.isNotEmpty) request.headers[key] = value;
  });
  final cookie = session.cookies.trim();
  if (cookie.isEmpty) return;
  final existing = request.headers[HttpHeaders.cookieHeader];
  if (existing == null || existing.isEmpty) {
    request.headers[HttpHeaders.cookieHeader] = cookie;
    return;
  }
  final sent = existing
      .split(';')
      .map((pair) => pair.split('=').first.trim())
      .toSet();
  final extra = cookie
      .split(';')
      .map((pair) => pair.trim())
      .where(
        (pair) =>
            pair.isNotEmpty && !sent.contains(pair.split('=').first.trim()),
      );
  if (extra.isNotEmpty) {
    request.headers[HttpHeaders.cookieHeader] =
        '$existing; ${extra.join('; ')}';
  }
}

const _redactedHeaders = {
  'authorization',
  'proxy-authorization',
  'cookie',
  'set-cookie',
  'x-api-key',
  'simkl-api-key',
  'trakt-api-key',
};

/// Logs end up in a file users share on bug reports, so tracker bearer
/// tokens and site session cookies must never be written there.
@visibleForTesting
Map<String, String> redactHeaders(Map<String, String> headers) => {
  for (final MapEntry(:key, :value) in headers.entries)
    key: _redactedHeaders.contains(key.toLowerCase()) ? '<redacted>' : value,
};

final _redactedHeaderInText = RegExp(
  '\\b(${_redactedHeaders.map(RegExp.escape).join('|')}): [^,}]*',
  caseSensitive: false,
);

/// [redactHeaders] for a line that already holds a printed header map, such
/// as the worker isolate's request logs, which reach the main isolate as text.
String redactHeadersInText(String text) =>
    text.replaceAllMapped(_redactedHeaderInText, (m) => '${m[1]}: <redacted>');

class LoggerInterceptor extends InterceptorContract {
  LoggerInterceptor(
    this.showCloudFlareError, {
    this.sourceName,
    this.nativeTransport,
  });
  final bool? nativeTransport;
  bool showCloudFlareError;
  final String? sourceName;
  @override
  Future<BaseRequest> interceptRequest({required BaseRequest request}) async {
    final head = "----- Request -----\n${request.toString()}\nheaders: ";

    if (kDebugMode || useLogger) {
      // The console keeps the real headers for debugging; only the log file,
      // which gets shared, has them redacted.
      // ignore: avoid_print
      print("$head${redactHeaders(request.headers)}");
      Logger.add(LoggerLevel.info, "$head${redactHeaders(request.headers)}");
    }

    return request;
  }

  @override
  Future<BaseResponse> interceptResponse({
    required BaseResponse response,
  }) async {
    recordDiagnosis(
      kind: 'http',
      sourceName: sourceName,
      message:
          '${response.request?.method ?? ''} ${response.request?.url ?? ''} -> ${response.statusCode}'
          '${nativeTransport == null
              ? ''
              : nativeTransport!
              ? ' [rhttp]'
              : ' [Dart]'}',
    );
    if (showCloudFlareError) {
      final cloudflare = isCloudflare(response);
      final content =
          "----- Response -----\n${response.request?.method}: ${response.request?.url}, statusCode: ${response.statusCode} ${cloudflare ? "Verifica Cloudflare richiesta" : ""}";

      if (kDebugMode || useLogger) {
        // ignore: avoid_print
        print(content);
        Logger.add(LoggerLevel.info, content);
      }
      final check = SourceBrowserCheck.current;
      if (!cloudflare) {
        check?.receivedResponse(response.request?.url, response.statusCode);
      }
      if (cloudflare) {
        if (check != null) {
          check.blocked = true;
          check.blockedHost = response.request?.url.host;
          check.blockedPage = null;
          check.note(
            'Cloudflare: verifica ancora richiesta (HTTP ${response.statusCode}).',
          );
        }
        final scope = Zone.current[_cloudflareAlertScopeKey];
        if (scope is CloudflareAlertScope) {
          scope._record(response);
        } else {
          try {
            if (check == null) {
              _showCloudflareAlert(response, sourceName: sourceName);
            }
          } catch (_) {}
        }
      }
    }

    return response;
  }
}

final _cloudflareAlertScopeKey = Object();

/// Defers a final Cloudflare alert until a higher-level operation knows
/// whether that challenged request actually prevented a usable result.
class CloudflareAlertScope {
  CloudflareAlertScope({void Function(BaseResponse)? onShow})
    : _onShow = onShow ?? _showCloudflareAlert;

  final void Function(BaseResponse) _onShow;
  BaseResponse? _pendingResponse;

  Future<T> run<T>(
    Future<T> Function() operation, {
    required bool Function(T result) hasUsableResult,
  }) async {
    _pendingResponse = null;
    try {
      final result = await runZoned(
        operation,
        zoneValues: {_cloudflareAlertScopeKey: this},
      );
      _complete(hasUsableResult: hasUsableResult(result));
      return result;
    } catch (_) {
      _complete(hasUsableResult: false);
      rethrow;
    }
  }

  void _record(BaseResponse response) {
    _pendingResponse = response;
  }

  void _complete({required bool hasUsableResult}) {
    if (hasUsableResult) {
      _pendingResponse = null;
      return;
    }
    final response = _pendingResponse;
    _pendingResponse = null;
    if (response != null) _onShow(response);
  }
}

void _showCloudflareAlert(BaseResponse response, {String? sourceName}) {
  // The in-app resolver is disabled on Linux, and cookies cannot be read back
  // from a webview there either, so the offer to solve it manually in one is
  // an offer nobody on Linux can take. A proxy is the only thing that gets
  // past this, so say that instead.
  var proxyUrl = '';
  try {
    proxyUrl = CfProxyStore.url.trim();
  } catch (_) {}
  final noResolverAvailable = Platform.isLinux && proxyUrl.isEmpty;
  final subject = _cloudflareSubject(response, sourceName);
  try {
    botToast(
      noResolverAvailable
          ? "$subject: verifica Cloudflare non disponibile su questo dispositivo."
          : "$subject: completa la verifica Cloudflare (HTTP ${response.statusCode}).",
      // The button opens the webview resolver, which does nothing on Linux.
      hasCloudFlare: !noResolverAvailable,
      url: response.request?.url.toString(),
      maxLines: noResolverAvailable ? 6 : 2,
    );
  } catch (_) {
    // The toast is optional. A missing overlay must not hide the challenge.
  }
}

/// The source's name when the caller knows it, else the challenged host, so
/// the message never describes a challenge without saying which site raised it.
String _cloudflareSubject(BaseResponse response, String? sourceName) {
  final name = sourceName?.trim() ?? '';
  if (name.isNotEmpty) return name;
  final host = response.request?.url.host ?? '';
  return host.isNotEmpty ? host : 'Questa fonte';
}

final _challengeTitle = RegExp(
  r'<title\b[^>]*>\s*(?:Just a moment|Un attimo|Checking your browser)[.…\s]*</title\s*>',
  caseSensitive: false,
);

// Evita di decodificare un intero catalogo o un file binario per
// controllare un documento di verifica. Un JSON non è un documento HTML.
String _responseStart(BaseResponse response) {
  if (response is! http.Response) return '';
  final bytes = response.bodyBytes;
  final length = min(bytes.length, 32768);
  var start =
      length >= 3 && bytes[0] == 0xef && bytes[1] == 0xbb && bytes[2] == 0xbf
      ? 3
      : 0;
  while (start < length && bytes[start] <= 32) {
    start++;
  }
  if (start == length) return '';
  if (bytes[start] != 60) return String.fromCharCode(bytes[start]);
  return utf8.decode(
    Uint8List.sublistView(bytes, start, length),
    allowMalformed: true,
  );
}

// null: nessuna indicazione; false: il server indica un altro esito.
// Riconosciamo il valore anche con intestazioni ripetute, ma non le
// copiamo nel bridge JavaScript.
bool? challengeHeader(BaseResponse response) {
  bool? result;
  for (final entry in response.headers.entries) {
    if (entry.key.trim().toLowerCase() != 'cf-mitigated') continue;
    result = false;
    final values = entry.value.toLowerCase().split(',').map((v) => v.trim());
    if (values.contains('challenge')) return true;
  }
  return result;
}

/// Come in 0.9.97, solo il segnale del server avvia la verifica. Non
/// confondere un documento JSON o un limite di richieste con la pagina HTML.
bool isCloudflare(BaseResponse response) {
  final code = response.statusCode;
  if (code == 429 || code == 401 || code == 451) return false;
  if (challengeHeader(response) != true) return false;
  final body = _responseStart(response);
  return !body.startsWith('{') && !body.startsWith('[');
}

/// Indizi per la sola diagnosi, non un motivo per interrompere la risposta,
/// aprire una pagina di verifica o ripetere la richiesta.
bool looksLikeInterstitial(BaseResponse response) {
  final code = response.statusCode;
  if (code != 200 && code != 403 && code != 503) return false;
  if (challengeHeader(response) != null) return false;
  final body = _responseStart(response);
  if (!body.startsWith('<')) return false;
  final head = body
      .split(RegExp(r'</head\s*>|<body\b', caseSensitive: false))
      .first;
  if (_challengeTitle.hasMatch(head) &&
      (body.contains('_cf_chl_opt') ||
          body.contains('cf-browser-verification') ||
          body.contains('challenge-platform/') ||
          code == 403 ||
          code == 503)) {
    return true;
  }
  return isDdosGuardChallenge(response);
}

/// DDoS-Guard challenge pages use their own server header and interstitial.
bool isDdosGuardChallenge(BaseResponse response) {
  if (response.statusCode != 403 && response.statusCode != 503) return false;
  final server = response.headers.entries
      .where((entry) => entry.key.trim().toLowerCase() == 'server')
      .map((entry) => entry.value.toLowerCase())
      .join(' ');
  if (!server.contains('ddos-guard')) return false;
  final body = _responseStart(response).toLowerCase();
  return RegExp(
    r'<(?:title|html)\b[^>]*>\s*ddos-?guard\s*</|/check\.ddos-guard\.net/',
  ).hasMatch(body);
}

class ResolveCloudFlareChallenge extends RetryPolicy {
  bool showCloudFlareError;
  final String? sourceBaseUrl;
  final String? sourceApiUrl;
  ResolveCloudFlareChallenge(
    this.showCloudFlareError, {
    this.sourceBaseUrl,
    this.sourceApiUrl,
  });

  /// One clearance attempt and one retry. A second challenge after a cleared
  /// retry means the clearance did not take, and a second full browser load
  /// only delays the message the reader needs.
  @override
  int get maxRetryAttempts => 1;
  @override
  Future<bool> shouldAttemptRetryOnResponse(BaseResponse response) async {
    if (!showCloudFlareError) return false;
    if (!isCloudflare(response)) return false;
    final check = SourceBrowserCheck.current;
    check?.begin();
    final method = response.request?.method;
    if (check?.manualRetry == true || (method != 'GET' && method != 'HEAD')) {
      return false;
    }
    final challenged = response.request?.url.toString();
    if (challenged == null || challenged.isEmpty) return false;
    final uri = Uri.tryParse(challenged);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        check?.firstAttempt(uri) == false) {
      return false;
    }
    final page = declaredApiPage(uri, sourceApiUrl, sourceBaseUrl);
    final url =
        page ?? cloudflareSolveUrl(challenged, sourceBaseUrl: sourceBaseUrl);
    // Su iPhone la verifica usa il browser nativo.
    final requestUa = Platform.isIOS ? '' : _requestUserAgent(response.request);

    // Prefer an external Cloudflare-bypass proxy (FlareSolverr / Byparr) when
    // one is configured. It also works on Linux, where the in-app webview
    // resolver below is disabled.
    final proxyUrl = CfProxyStore.url.trim();
    if (proxyUrl.isNotEmpty) {
      cloudflareSolvesInFlight++;
      try {
        return await solveWithCfProxy(proxyUrl, url);
      } finally {
        cloudflareSolvesInFlight--;
      }
    }

    // Fall back to the bundled webview resolver (not available on Linux).
    if (Platform.isLinux) return false;
    if (cfPort <= 0) return false;
    check?.note('Cloudflare: controllo del sito nel browser dell’app.');
    cloudflareSolvesInFlight++;
    try {
      return await http
          .post(
            Uri.parse('http://127.0.0.1:$cfPort/resolve_cf'),
            headers: {HttpHeaders.contentTypeHeader: 'application/json'},
            body: jsonEncode({
              'url': url,
              if (requestUa.isNotEmpty) 'userAgent': requestUa,
            }),
          )
          .timeout(const Duration(seconds: 19))
          .then((res) {
            if (res.statusCode == 200) {
              final data = jsonDecode(res.body) as Map<String, dynamic>;
              final valid = data['result'] == true;
              check?.note(
                valid
                    ? 'Cloudflare: pagina disponibile, un solo nuovo tentativo.'
                    : data['stale'] == true
                    ? 'Cloudflare: dati del browser invariati, verifica non confermata.'
                    : 'Cloudflare: controllo non completato nel tempo disponibile.',
              );
              return valid;
            }
            return false;
          });
    } catch (e, stackTrace) {
      recordError(e, stack: stackTrace, source: 'm_client');
      return false;
    } finally {
      cloudflareSolvesInFlight--;
    }
  }
}

/// User-Agent the challenged request actually sent, so the hidden solver can
/// bind `cf_clearance` to the same identity the extension will retry with.
String _requestUserAgent(BaseRequest? request) {
  if (request == null) return '';
  for (final entry in request.headers.entries) {
    if (entry.key.toLowerCase() == HttpHeaders.userAgentHeader) {
      return normalizeUserAgent(entry.value);
    }
  }
  return '';
}

/// How many Cloudflare solves are running on this isolate. A short extension
/// timeout must not abort the request while the hidden solver is working.
int cloudflareSolvesInFlight = 0;

/// Solves a Cloudflare challenge for [targetUrl] through a FlareSolverr- /
/// Byparr-compatible proxy at [proxyUrl] (e.g. `http://localhost:8191/v1`).
///
/// On success it stores the returned `cf_clearance` cookies + user-agent via
/// [MClient.setCookie] (exactly like the webview resolver does), so the retried
/// request carries them, and returns `true` to trigger the retry.
Future<bool> solveWithCfProxy(String proxyUrl, String targetUrl) async {
  try {
    final res = await http
        .post(
          Uri.parse(proxyUrl),
          headers: {HttpHeaders.contentTypeHeader: 'application/json'},
          body: jsonEncode({
            'cmd': 'request.get',
            'url': targetUrl,
            'maxTimeout': 60000,
          }),
        )
        .timeout(const Duration(seconds: 70));
    if (res.statusCode != 200) return false;

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (data['status'] != 'ok') return false;

    final solution = data['solution'] as Map<String, dynamic>?;
    if (solution == null) return false;

    final cookieList = (solution['cookies'] as List?) ?? [];
    final cookie = cookieList
        .whereType<Map>()
        .map((c) => "${c['name']}=${c['value']}")
        .join('; ');
    if (cookie.isEmpty) return false;

    final ua = (solution['userAgent'] as String?) ?? '';
    await MClient.setCookie(targetUrl, ua, null, cookie: cookie);
    return true;
  } catch (e) {
    if (kDebugMode) {
      debugPrint('CF proxy solve failed: $e');
    }
    return false;
  }
}

int cfPort = 0;

/// Secret the extension server presents to drive WebViews over
/// [RemoteWebViewHost.path]; regenerated every time the server starts.
String webviewBridgeToken = '';
HttpServer? _cfServer;

String _newWebviewBridgeToken() {
  final random = Random.secure();
  return List.generate(
    32,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

/// Cloudflare Resolution Webview Server
Future<void> webviewServer() async {
  try {
    _cfServer = await HttpServer.bind(InternetAddress.loopbackIPv4, cfPort);
    cfPort = _cfServer!.port;
    webviewBridgeToken = _newWebviewBridgeToken();
    _cfServer!.listen(
      (HttpRequest request) {
        if (request.uri.path == RemoteWebViewHost.path) {
          unawaited(
            RemoteWebViewHost.accept(request, token: webviewBridgeToken),
          );
        } else if (request.method == 'POST' &&
            request.uri.path == '/resolve_cf') {
          _handleResolveCf(request);
        } else if (request.method == 'POST' &&
            request.uri.path == '/evaluateJavascriptViaWebview') {
          _evaluateJavascriptViaWebview(request);
        } else {
          request.response
            ..statusCode = HttpStatus.notFound
            ..write('Not Found')
            ..close();
        }
      },
      onError: (e, st) {
        if (kDebugMode) {
          debugPrint("CF server listener error: $e\n$st");
        }
      },
      cancelOnError: false,
    );
  } catch (e, st) {
    if (kDebugMode) {
      debugPrint(
        "Couldn't start Cloudflare Resolution Webview Server: $e\n$st",
      );
    }
    botToast(
      localizedMessage(
        (l10n) => l10n.cloudflare_resolution_webview_server_start_failed,
      ),
    );
  }
}

Future<void> stopwebviewServer() async {
  final server = _cfServer;
  if (server == null) return;
  try {
    await server.close(force: true);
  } finally {
    _cfServer = null;
    cfPort = 0;
    webviewBridgeToken = '';
  }
}

// Non dichiarare il successo solo perché il browser conservava un dato
// della visita precedente. Non si risolvono qui i controlli interattivi.
bool completedBrowserCheck({
  required bool changed,
  required String? title,
  required bool sameOrigin,
  int? mainFrameStatus,
  String? mimeType,
  bool challenge = false,
}) {
  if (challenge || !sameOrigin) return false;
  if (mainFrameStatus == null) {
    if (!changed) return false;
  } else if (mainFrameStatus < 200 || mainFrameStatus >= 300) {
    return false;
  }
  final type = mimeType?.split(';').first.trim().toLowerCase() ?? '';
  if (mainFrameStatus == 200 &&
      (type == 'application/json' || type.endsWith('+json'))) {
    // WKWebView può non avere un titolo quando mostra dati API. Non è
    // un'autorizzazione: sarà la nuova richiesta a validare i dati.
    return true;
  }
  return title != null &&
      !RegExp(
        'Just a moment|Un attimo|Attention Required|Verifica richiesta|Checking your browser',
        caseSensitive: false,
      ).hasMatch(title);
}

// Una sola pagina del sito per le verifiche contemporanee. Si condivide
// soltanto l'esito temporaneo, non il contenuto né i dati del browser.
class PendingBrowserChecks<T> {
  final _inFlight = <String, Future<T>>{};

  Future<T> run(String key, Future<T> Function() open) => _inFlight.putIfAbsent(
    key,
    () => Future<T>.sync(open).whenComplete(() {
      _inFlight.remove(key);
    }),
  );
}

final _browserPages = PendingBrowserChecks<({bool ready, bool stale})>();

Future<void> _handleResolveCf(HttpRequest request) async {
  try {
    final body = await utf8.decoder.bind(request).join();
    final data = jsonDecode(body) as Map<String, dynamic>;
    final url = Uri.tryParse(data['url'] as String? ?? '');
    final requestedUa = normalizeUserAgent(
      (data['userAgent'] as String?) ?? '',
    );
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      return;
    }
    final result = await _browserPages.run(
      url.origin,
      () => _readBrowserPage(url.toString(), requestedUa),
    );
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode({'result': result.ready, 'stale': result.stale}));
  } catch (_) {
    request.response
      ..statusCode = HttpStatus.badRequest
      ..write(jsonEncode({'error': 'Verifica del sito non disponibile'}));
  } finally {
    await request.response.close();
  }
}

Future<({bool ready, bool stale})> _readBrowserPage(
  String url,
  String requestedUa,
) async {
  flutter_inappwebview.HeadlessInAppWebView? headlessWebView;
  final done = Completer<bool>();
  bool stale = false;
  int? status;
  String? mimeType;
  bool stillChecking = false;
  try {
    final webUri = flutter_inappwebview.WebUri(url);

    // Confronto soltanto locale. Nessun valore del browser va al registro.
    Future<String?> currentValue(
      flutter_inappwebview.InAppWebViewController? controller,
    ) async {
      final cookies = await flutter_inappwebview.CookieManager.instance(
        webViewEnvironment: webViewEnvironment,
      ).getCookies(url: webUri, webViewController: controller);
      for (final item in cookies) {
        if (item.name == 'cf_clearance') return item.value?.toString();
      }
      return null;
    }

    final before = await currentValue(null);
    var load = 0;
    headlessWebView = flutter_inappwebview.HeadlessInAppWebView(
      webViewEnvironment: webViewEnvironment,
      initialSettings: flutter_inappwebview.InAppWebViewSettings(
        userAgent: requestedUa.isEmpty ? null : requestedUa,
        useOnNavigationResponse: true,
      ),
      initialUrlRequest: flutter_inappwebview.URLRequest(url: webUri),
      onLoadStart: (controller, current) async {
        load++;
        status = null;
        mimeType = null;
        stillChecking = false;
      },
      onNavigationResponse: (controller, navigation) async {
        if (navigation.isForMainFrame) {
          final response = navigation.response;
          final uri = response?.url;
          if (uri != null &&
              uri.scheme == 'https' &&
              uri.origin == webUri.origin) {
            status = response?.statusCode;
            mimeType = response?.mimeType;
            stillChecking =
                response?.headers?.entries.any(
                  (entry) =>
                      entry.key.toLowerCase() == 'cf-mitigated' &&
                      entry.value.toLowerCase().contains('challenge'),
                ) ??
                false;
          }
        }
        return flutter_inappwebview.NavigationResponseAction.ALLOW;
      },
      onLoadStop: (controller, current) async {
        final generation = load;
        if (done.isCompleted || current == null) return;
        try {
          final value = await currentValue(controller);
          final title = await controller.getTitle();
          stale = value != null && value == before;
          if (generation != load ||
              done.isCompleted ||
              !completedBrowserCheck(
                changed: value != null && value.isNotEmpty && value != before,
                title: title,
                sameOrigin:
                    current.scheme == 'https' &&
                    current.origin == webUri.origin,
                mainFrameStatus: status,
                mimeType: mimeType,
                challenge: stillChecking,
              )) {
            return;
          }
          final ua = await controller.evaluateJavascript(
            source: 'navigator.userAgent',
          );
          if (done.isCompleted || load != generation) return;
          await MClient.setCookie(
            current.toString(),
            ua is String ? ua : '',
            controller,
          );
          if (!done.isCompleted && generation == load) done.complete(true);
        } catch (_) {
          if (!done.isCompleted) done.complete(false);
        }
      },
    );
    await headlessWebView.run().timeout(const Duration(seconds: 3));
    final confirmed = await done.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => false,
    );
    // Solo la nuova risposta HTTP della fonte potrà confermare l'accesso.
    return (ready: confirmed, stale: stale);
  } finally {
    if (!done.isCompleted) done.complete(false);
    await headlessWebView?.dispose();
  }
}

Future<void> _evaluateJavascriptViaWebview(HttpRequest request) async {
  try {
    final body = await utf8.decoder.bind(request).join();
    final data = jsonDecode(body) as Map<String, dynamic>;
    final url = data['url'] as String;
    final headers =
        (data['headers'] as Map<String, dynamic>?)?.map(
          (key, value) => MapEntry(key, value.toString()),
        ) ??
        {};
    final scripts =
        (data['scripts'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    final time = data['time'] as int? ?? 30;
    final waitForSelector = data['waitForSelector'] as String?;

    int t = 0;
    bool timeOut = false;
    bool isOk = false;
    String response = "";
    flutter_inappwebview.HeadlessInAppWebView? headlessWebView;
    try {
      headlessWebView = flutter_inappwebview.HeadlessInAppWebView(
        webViewEnvironment: webViewEnvironment,
        onWebViewCreated: (controller) {
          controller.addJavaScriptHandler(
            handlerName: 'setResponse',
            callback: (args) {
              response = args[0] as String;
              isOk = true;
            },
          );
        },
        initialUrlRequest: flutter_inappwebview.URLRequest(
          url: flutter_inappwebview.WebUri(url),
          headers: headers,
        ),
        onLoadStop: (controller, url) async {
          if (waitForSelector != null && waitForSelector.isNotEmpty) {
            final deadline = DateTime.now().add(Duration(seconds: time));
            while (DateTime.now().isBefore(deadline)) {
              final found = await controller.platform.evaluateJavascript(
                source:
                    'document.querySelector(${jsonEncode(waitForSelector)}) != null',
              );
              if (found == true || found == 'true') break;
              await Future.delayed(const Duration(milliseconds: 200));
            }
          }
          for (var script in scripts) {
            await controller.platform.evaluateJavascript(source: script);
          }
        },
      );

      await headlessWebView.run();

      await Future.doWhile(() async {
        timeOut = time == t;
        if (timeOut || isOk) {
          return false;
        }
        await Future.delayed(const Duration(seconds: 1));
        t++;
        return true;
      });
    } finally {
      try {
        await headlessWebView?.dispose();
      } catch (_) {}
    }
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode({'result': response}))
      ..close();
  } catch (_) {
    request.response
      ..statusCode = HttpStatus.badRequest
      ..write(jsonEncode({'error': 'Invalid JSON'}))
      ..close();
  }
}
