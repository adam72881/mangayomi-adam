import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/webview/webview.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/listing_page_cache.dart';
import 'package:mangayomi/services/source_login.dart';
import 'package:mangayomi/services/source_login_store.dart';
import 'package:mangayomi/services/user_verification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

// Evita più avvisi contemporanei per lo stesso controllo.
final _pendingChecks = <String, Future<bool>>{};

Future<bool> promptUserVerification(
  Source source,
  Object error, {
  bool fromLoginButton = false,
}) async {
  final url = trustedVerificationUrl(error, source.baseUrl, source.apiUrl);
  if (url == null) return false;
  final directLogin = fromLoginButton && url == browserLoginUrl(source);
  final target = error.toString().toLowerCase().contains('cloudflare')
      ? Uri.parse(url).origin
      : url;
  final key = '${source.id}|$target';
  return _pendingChecks.putIfAbsent(
    key,
    () => _showCheck(source, url, directLogin).whenComplete(() {
      _pendingChecks.remove(key);
    }),
  );
}

Future<bool> _showCheck(Source source, String url, bool directLogin) async {
  final context = navigatorKey.currentContext;
  if (context == null || !context.mounted) return false;
  if (!directLogin) {
    final accepted = await showShioriConfirm(
      context,
      title: 'Verifica richiesta dal sito',
      message: 'Completa il controllo sul sito e chiudi la pagina. Riproverò una sola volta.',
      confirmLabel: 'Apri',
    );
    if (!accepted || !context.mounted) return false;
  }
  // Non dipendere dal cambio di cronologia della WebView: la verifica
  // può terminare restando sulla stessa pagina.
  final browser = directLogin ? null : VerificationBrowser(Uri.parse(url));
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MangaWebView(
        url: url,
        verificationBrowser: browser,
        title: directLogin
            ? 'Accedi a SocialMediaGirls'
            : 'Verifica richiesta dal sito',
      ),
    ),
  );
  final id = source.id;
  if (id == null) return true;
  try {
    // La verifica del sito non equivale a un nuovo login.
    final userAgent = await browser?.finish() ?? '';
    await MClient.setCookie(url, userAgent, null);
    final previous = await sourceLoginStore.readSession(id);
    if (!directLogin &&
        previous != null &&
        Uri.tryParse(previous.sourceBaseUrl ?? source.baseUrl ?? '')?.host ==
            Uri.parse(url).host) {
      final cookies = await CookieManager.instance(
        webViewEnvironment: webViewEnvironment,
      ).getCookies(url: WebUri(url));
      // Non trasformare i cookie tecnici del browser in dati dell’account.
      final names = previous.cookies
          .split(';')
          .map((p) => p.split('=').first.trim())
          .toSet();
      final updates = cookies
          .where((c) => names.contains(c.name))
          .map((c) => '${c.name}=${c.value}')
          .join('; ');
      if (verificationCookiesChanged(previous.cookies, updates)) {
        await sourceLoginStore.saveSession(
          id,
          SourceLoginSession(
            cookies: mergeCookieHeaders(previous.cookies, updates),
            headers: previous.headers,
            allowedLoginDomains: previous.allowedLoginDomains,
            sourceBaseUrl: previous.sourceBaseUrl ?? source.baseUrl,
          ),
        );
      }
    }
  } catch (_) {
    recordDiagnosis(
      kind: 'verifica',
      sourceName: source.name,
      message: 'Impossibile aggiornare i dati locali del sito. Controllo la risposta del server.',
    );
  }
  // Notificare un login alla schermata avvierebbe una seconda ricerca.
  listingPageCache.clearSource(id);
  getIsolateService.clearSourceCaches(id);
  return true;
}

String mergeCookieHeaders(String previous, String incoming) {
  final values = <String, String>{};
  void add(String header) {
    for (final part in header.split(';')) {
      final trimmed = part.trim();
      final split = trimmed.indexOf('=');
      if (split <= 0) continue;
      values[trimmed.substring(0, split).trim()] = trimmed
          .substring(split + 1)
          .trim();
    }
  }

  add(previous);
  add(incoming);
  return values.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');
}

/// Confronto per il salvataggio locale, non per decidere l'esito della verifica.
bool verificationCookiesChanged(String previous, String incoming) {
  if (incoming.trim().isEmpty) return false;
  Map<String, String> parse(String header) {
    final values = <String, String>{};
    for (final part in header.split(';')) {
      final trimmed = part.trim();
      final split = trimmed.indexOf('=');
      if (split <= 0) continue;
      values[trimmed.substring(0, split).trim()] = trimmed
          .substring(split + 1)
          .trim();
    }
    return values;
  }

  final before = parse(previous);
  final after = parse(incoming);
  if (after.isEmpty) return false;
  for (final entry in after.entries) {
    if (before[entry.key] != entry.value) return true;
  }
  return false;
}
