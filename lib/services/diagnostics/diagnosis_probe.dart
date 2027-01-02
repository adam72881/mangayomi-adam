import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/eval/javascript/js_api_self_test.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_checks.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart'
    show parseJsErrorLocation;
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/user_verification.dart';

/// Prova il motore e il DOM con le stesse API che usa la diagnosi. Nessun
/// indirizzo o risultato fittizio viene attribuito a una fonte installata.
Map<String, bool> diagnosticApis() {
  final service = JsExtensionService.forDiagnosis(
    Source(
      sourceCode: 'class DefaultExtension extends MProvider { get supportsLatest() { return true; } }',
    ),
    (_) {},
  );
  try {
    service.supportsLatest;
    final api = jsonDecode(
      service.runtime.evaluate(jsApiSelfTestScript).stringResult,
    ) as Map;
    final results = <String, bool>{
      for (final name in jsApiSelfTestNames)
        name: api[name] != null && api[name] != 'missing',
    };
    final dom = service.runtime.evaluate('''
      (new Document('<p>test</p>')).selectFirst('p').text === 'test';
    ''');
    final client = service.runtime.evaluate('''
      typeof (new Client()).get === 'function' && mangayomi.has('http');
    ''');
    results['Document'] = !dom.isError && dom.stringResult == 'true';
    results['Client'] = !client.isError && client.stringResult == 'true';
    return results;
  } finally {
    service.dispose();
  }
}

CheckPart checkJsEngine() {
  final watch = Stopwatch()..start();
  try {
    final api = diagnosticApis();
    return CheckPart(
      CheckStep.device,
      api.containsValue(false) ? CheckState.runtime : CheckState.ok,
      count: api.values.where((ok) => ok).length,
      ms: watch.elapsedMilliseconds,
    );
  } catch (_) {
    return CheckPart(
      CheckStep.device,
      CheckState.runtime,
      ms: watch.elapsedMilliseconds,
    );
  }
}

final _privatePath = RegExp(
  r'(?:^|/)(?:login|logout|register|captcha|auth|token|password|account|session|verify|delete|subscribe|download|vote|report)(?:[./_-]|$)|\.(?:png|gif|jpg|jpeg|webp|avif|m3u8|mpd|m4s|ts|mp4|mov|zip|torrent)$',
  caseSensitive: false,
);
final _sensitiveParam = RegExp(
  r'token|passw|secret|auth|session|sign|cookie|key|email|credential|login|challenge',
  caseSensitive: false,
);

bool _permitted(Uri uri, ProbeSource site) =>
    uri.scheme == 'https' &&
    uri.port == 443 &&
    uri.userInfo.isEmpty &&
    site.hosts.contains(uri.host) &&
    uri.toString().length <= 2048 &&
    !_privatePath.hasMatch(uri.pathSegments.join('/')) &&
    !uri.queryParameters.keys.any(_sensitiveParam.hasMatch);

// Solo queste operazioni di consultazione documentate dalle estensioni
// usano POST. Nessun salvataggio, accesso, ricerca privata o riproduzione.
bool _readOnlyPost(Uri uri, Object? body) {
  if (body is! String || body.length > 250 || uri.hasQuery) return false;
  if (uri.host == 'api.pandalive.co.kr') {
    if (uri.path == '/v1/live') {
      return RegExp(
        r'^orderBy=(?:user|hot|new)&onlyNewBj=[YN]&onlyRealTimeYN=[YN]&limit=100&offset=\d{1,4}$',
      ).hasMatch(body);
    }
    return uri.path == '/v1/member/bj' &&
        RegExp(r'^userId=[A-Za-z0-9_.-]{1,80}$').hasMatch(body);
  }
  if (uri.host == 'korz.one' && uri.path == '/api/post/feed.php') {
    final data = jsonDecode(body);
    return data is Map &&
        data.length == 4 &&
        const {5, 6}.contains(data['type']) &&
        data['page'] == 1 &&
        data['limit'] == 12 &&
        data['media_filter'] == 2;
  }
  return false;
}

CheckState _scriptFailure(Object error) {
  final message = error.toString().toLowerCase();
  if (RegExp(r'verifica dell.età|verifica età|age verification|age restriction')
      .hasMatch(message)) {
    return CheckState.age;
  }
  if (needsUserVerification(error) ||
      message.contains('verifica nel browser') ||
      message.contains('verifica cloudflare')) {
    return CheckState.sourceCheck;
  }
  if (RegExp(
    r'not_logged_in|not logged in|\baccedi\b|\blogin\b|accesso richiesto',
  ).hasMatch(message)) {
    return CheckState.login;
  }
  if (error is TimeoutException || message.contains('timeout')) {
    return CheckState.timeout;
  }
  if (error is FormatException || message.contains('json.parse')) {
    return CheckState.invalid;
  }
  return CheckState.script;
}

/// Una copia effimera per sorgente. I filtri e le preferenze qui non sono
/// quelli dell'utente e non vengono mai salvati nel database del telefono.
class SourceProbe {
  SourceProbe(this.id, this.network) : site = probeSources[id]!;
  final int id;
  final ProbeSource site;
  final DiagnosticHttp network;
  final _watch = Stopwatch()..start();
  final _parts = <CheckPart>[];
  Future<void> _queue = Future.value();
  CheckState? _stop;
  int _calls = 0;
  int _excluded = 0;
  int? _lastStart;
  static const maxCalls = 6;
  int _requestLimit = maxCalls;

  void cancel() {
    _stop = CheckState.skipped;
    network.close();
  }

  void _install(JavascriptRuntime js) {
    js.evaluate(r'''
      class SharedPreferences {
        constructor() { this.values = new Map(); }
        get(key) { return undefined; }
        getString(key, fallback) { return this.values.has(key) ? this.values.get(key) : fallback; }
        setString(key, value) { this.values.set(key, value); }
      }
    ''');
    for (final method in [
      'get',
      'head',
      'post',
      'put',
      'delete',
      'patch',
      'get_bytes',
    ]) {
      js.onMessage('http_$method', (dynamic args) async {
        // Serializza anche le richieste avviate con Promise.all dalla fonte.
        final next = _queue.then((_) => _request(method.toUpperCase(), args));
        _queue = next.then<void>((_) {}, onError: (Object _) {});
        return next;
      });
    }
    js.onMessage('http_cancel', (_) => null);
  }

  String _exclude() {
    _excluded++;
    return jsonEncode({
      'statusCode': 0,
      'headers': {},
      'body': '',
      'reasonPhrase': 'Operazione esclusa dalla diagnosi',
    });
  }

  Future<String> _request(String method, dynamic args) async {
    if (_stop != null ||
        network.closed ||
        args is! List ||
        !const {'GET', 'HEAD', 'POST'}.contains(method)) {
      return _exclude();
    }
    final call = parseHttpBridgeCall(method, args);
    final address = Uri.tryParse(call.url);
    if (address == null ||
        !_permitted(address, site) ||
        (method == 'POST' && !_readOnlyPost(address, call.body))) {
      return _exclude();
    }
    Uri uri = address;
    final options = args.length > 1 && args[1] is Map
        ? args[1] as Map
        : const {};
    // Non inoltrare mai autenticazione, cookie, dati dell'utente o header
    // di sessione. Niente client di login o di risoluzione WebView.
    final headers = <String, String>{};
    for (final entry in (call.headers ?? const <String, String>{}).entries) {
      final key = entry.key.toLowerCase();
      final value = entry.value;
      if (value.length > 512 || value.contains(RegExp(r'[\r\n]'))) continue;
      if (const {
        'accept',
        'accept-language',
        'user-agent',
        'content-type',
      }.contains(key)) {
        headers[key] = value;
      } else if (key == 'x-requested-with' && value == 'XMLHttpRequest') {
        // Senza questo indicatore pubblico il catalogo BongaCams restituisce
        // JSON null con HTTP 200. Non accettare altri valori o dati di sessione.
        headers[key] = value;
      } else if (key == 'referer' || key == 'origin') {
        final origin = Uri.tryParse(value);
        if (origin != null &&
            _permitted(origin, site) &&
            !origin.hasQuery &&
            !origin.hasFragment) {
          headers[key] = value;
        }
      }
    }
    headers.putIfAbsent('user-agent', _defaultAgent);
    for (int redirects = 0; ; redirects++) {
      if (_calls >= _requestLimit) {
        _stop = CheckState.budget;
        return _exclude();
      }
      if (_lastStart != null) {
        final delay =
            defaultHostGap.inMilliseconds -
            (_watch.elapsedMilliseconds - _lastStart!);
        if (delay > 0) {
          await Future<void>.delayed(Duration(milliseconds: delay));
        }
      }
      if (_stop != null || network.closed) return _exclude();
      _calls++;
      _lastStart = _watch.elapsedMilliseconds;
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (method == 'POST') request.body = call.body as String;
      final reply = await network.read(
        request,
        dartOnly: options['useDartHttpClient'] == true,
      );
      if (network.closed) return _exclude();
      final evidence = network.facts.last;
      if (evidence.state.stopsRequests) _stop = evidence.state;
      if (reply == null) {
        _stop = evidence.state;
        return _exclude();
      }
      // Alcuni cataloghi (es. i forum) seguono da JS la Location anziché
      // delegare al client. Ammettere solo destinazioni locali e pubbliche.
      final safeHeaders = {...reply.headers}..remove('location');
      if (reply.isRedirect) {
        final location = reply.headers['location'];
        final destination = location == null ? null : Uri.tryParse(location);
        final next = destination == null ? null : uri.resolveUri(destination);
        if (next == null ||
            next.scheme != 'https' ||
            !next.hasAuthority ||
            next.userInfo.isNotEmpty ||
            next.host.isEmpty ||
            next.origin != uri.origin) {
          _stop ??= CheckState.redirect;
        } else if (RegExp(r'^/login(?:/|$)').hasMatch(next.path)) {
          _stop = CheckState.login;
        } else if (_permitted(next, site) &&
            next != uri &&
            method == 'GET' &&
            redirects < 2) {
          if (options['followRedirects'] == false) {
            safeHeaders['location'] = location!;
          } else {
            uri = next;
            continue;
          }
        } else {
          _stop ??= CheckState.redirect;
        }
      }
      final payload = reply.toJson();
      payload['headers'] = safeHeaders;
      return jsonEncode(payload);
    }
  }

  Future<CheckState> _part(
    CheckStep step,
    Future<int?> Function() run, {
    bool Function()? partialList,
  }) async {
    final start = _watch.elapsedMilliseconds;
    final first = network.facts.length;
    final before = _excluded;
    // Stripchat usa due letture per Popolari e fino a sei per i consigli.
    // Il margine vale solo per Recenti: nessun altro sito, fase o tentativo.
    _requestLimit = site.slug == 'stripchat' && step == CheckStep.latest
        ? maxCalls + 2
        : maxCalls;
    var state = CheckState.ok;
    int? count;
    int? line;
    try {
      count = await run().timeout(const Duration(seconds: 12));
      if (count == 0 && step != CheckStep.filters) {
        state = partialList?.call() == true
            ? CheckState.partialEmpty
            : CheckState.empty;
      }
    } catch (error) {
      state = _scriptFailure(error);
      line = parseJsErrorLocation(error.toString()).line;
      if (error is TimeoutException) {
        _stop = CheckState.timeout;
        network.close();
      }
    }
    final events = network.facts.skip(first).toList();
    final excluded = _excluded - before;
    final issue = events
        .where(
          (e) => e.state != CheckState.ok && e.state != CheckState.redirect,
        )
        .firstOrNull;
    if (_stop != null) {
      state = _stop!;
    } else if (state == CheckState.sourceCheck ||
        state == CheckState.login ||
        state == CheckState.age) {
      // Anche con HTTP 200 la fonte può riconoscere una pagina di accesso.
      _stop = state;
    } else if (state != CheckState.ok && issue != null) {
      state = issue.state;
    } else if (excluded > 0 && state != CheckState.ok) {
      state = CheckState.restricted;
    } else if (events.isEmpty &&
        (step == CheckStep.popular || step == CheckStep.latest) &&
        state == CheckState.ok) {
      state = CheckState.skipped;
    }
    _parts.add(
      CheckPart(
        step,
        state,
        count: count,
        line: line,
        ms: _watch.elapsedMilliseconds - start,
        requests: events,
        excluded: excluded,
        liveCardOnly:
            step == CheckStep.detail &&
            site.slug == 'stripchat' &&
            state == CheckState.ok,
      ),
    );
    return state;
  }

  /// Per le fonti segnalate, una risposta della pagina iniziale e quella
  /// di Popolari sono misure distinte. Nessun dato o cookie passa da una
  /// all'altra. Non simula Chrome e non tenta di superare una verifica.
  ///
  /// Questi siti rifiutano con 403 una richiesta priva di user agent, anche
  /// quando l'estensione funziona. La pagina va quindi letta con quello che
  /// la fonte dichiara e invia davvero, altrimenti il rapporto segnalerebbe
  /// un blocco inesistente e salterebbe tutte le fasi successive.
  Future<void> _checkHome(String userAgent) async {
    final uri = Uri.https(site.hosts.first, '/');
    _lastStart = _watch.elapsedMilliseconds;
    _calls++;
    final request = http.Request('GET', uri)
      ..headers['Accept'] = 'text/html'
      ..headers['User-Agent'] = userAgent;
    await network.read(request);
    if (network.closed) return;
    final evidence = network.facts.last;
    _parts.add(
      CheckPart(
        CheckStep.home,
        evidence.state,
        ms: evidence.ms,
        requests: [evidence],
      ),
    );
    if (evidence.state.stopsRequests) _stop = evidence.state;
  }

  /// Come nelle letture vere, una fonte che non si dichiara usa l'identità
  /// predefinita dell'app. Senza, molti siti rispondono 403 e il rapporto
  /// indicherebbe un blocco che l'estensione non incontra.
  static String _defaultAgent() =>
      sourceDefaultUserAgent(null, isIOS: Platform.isIOS);

  /// Lo user agent pubblico della fonte, mai altre sue intestazioni.
  static String? _declaredAgent(JsExtensionService runtime) {
    try {
      for (final entry in runtime.getHeaders().entries) {
        final value = entry.value.trim();
        if (entry.key.toLowerCase() == 'user-agent' &&
            value.isNotEmpty &&
            value.length <= 512 &&
            !value.contains(RegExp(r'[\r\n]'))) {
          return value;
        }
      }
    } catch (_) {
      // Una fonte può non dichiarare intestazioni comuni.
    }
    return null;
  }

  Future<List<CheckPart>> check(
    Source source, {
    bool compareHome = false,
  }) async {
    final runtime = JsExtensionService.forDiagnosis(source, _install);
    try {
      bool latest = false;
      try {
        latest = runtime.supportsLatest;
      } catch (error) {
        return [
          CheckPart(
            CheckStep.source,
            CheckState.script,
            line: parseJsErrorLocation(error.toString()).line,
          ),
        ];
      }
      if (compareHome &&
          const {'livecamrips', 'iwara', 'xchina'}.contains(site.slug)) {
        await _checkHome(_declaredAgent(runtime) ?? _defaultAgent());
        if (_stop != null || network.closed) {
          for (final phase in [
            CheckStep.popular,
            CheckStep.detail,
            if (latest) CheckStep.latest,
            CheckStep.filters,
          ]) {
            _parts.add(CheckPart(phase, CheckState.skipped));
          }
          return _parts;
        }
      }
      if (site.slug == 'linkuniversale') {
        _parts.add(const CheckPart(CheckStep.popular, CheckState.manual));
      } else {
        String? firstLink;
        final popular = await _part(CheckStep.popular, () async {
          final result = await runtime.getPopular(1);
          final links = result.list.where(
            (item) =>
                (item.link ?? '').trim().isNotEmpty &&
                (item.name ?? '').trim().isNotEmpty,
          );
          if (result.list.isNotEmpty && links.isEmpty) {
            throw const FormatException();
          }
          firstLink = links.firstOrNull?.link;
          return links.length;
        });
        if (popular == CheckState.ok &&
            firstLink != null &&
            _stop == null &&
            _calls < maxCalls) {
          var incomplete = false;
          await _part(CheckStep.detail, () async {
            final detail = await runtime.getDetail(firstLink!);
            // Il titolo può essere ereditato dall'elenco, e le fonti a
            // pagine non sono tenute a restituire qui tutti gli episodi.
            // Come nella scheda: la pagina inclusa sostituisce l'elenco
            // classico. Non contare due volte le righe né chiamare il player.
            final page = detail.episodePage;
            // Una sonda senza lettore non può dichiarare vuote le pagine
            // non lette. Non seguire cursori né fare ulteriori richieste.
            if (page != null) {
              final done = page.pagesDone;
              final total = page.pagesTotal;
              incomplete =
                  page.hasNextPage ||
                  page.partial ||
                  (done != null && total != null && done >= 0 && done < total);
            }
            final rows =
                (page?.episodes ?? detail.chapters)
                    ?.where((item) => (item.url ?? '').trim().isNotEmpty)
                    .length ??
                0;
            final metadata = [
              detail.name,
              detail.description,
              detail.imageUrl,
              detail.author,
            ].any((s) => (s ?? '').trim().isNotEmpty);
            if (rows == 0 && !metadata && page == null) {
              throw const FormatException();
            }
            // Una scheda di soli metadati non dichiara il numero di episodi.
            // Una pagina esplicita e vuota, invece, va segnalata come tale.
            return page != null || rows > 0 ? rows : null;
          }, partialList: () => incomplete);
        } else {
          _parts.add(const CheckPart(CheckStep.detail, CheckState.skipped));
        }
        if (latest &&
            _stop == null &&
            _calls < maxCalls &&
            site.slug != 'gofile') {
          await _part(CheckStep.latest, () async {
            final result = await runtime.getLatestUpdates(1);
            return result.list
                .where((item) => (item.link ?? '').trim().isNotEmpty)
                .length;
          });
        } else if (latest) {
          // Gofile Recenti interroga più indici e i collegamenti dell'utente.
          _parts.add(const CheckPart(CheckStep.latest, CheckState.skipped));
        }
      }
      // I filtri locali funzionano anche dopo l'ultima lettura consentita.
      // Il limite HTTP resta applicato a ogni eventuale richiesta del filtro.
      if (_stop == null) {
        await _part(
          CheckStep.filters,
          () async => (await runtime.getFilterListAsync()).filters.length,
        );
      } else {
        _parts.add(const CheckPart(CheckStep.filters, CheckState.skipped));
      }
      return _parts;
    } finally {
      network.close();
      runtime.dispose();
    }
  }
}

/// Il limite esterno copre anche una funzione JavaScript che non restituisce
/// mai una Promise. Questo isolate non apre Isar e non tocca i lettori attivi.
Future<void> _probeWorker((SendPort, Source) input) async {
  final (out, source) = input;
  final control = ReceivePort();
  final probe = SourceProbe(source.id!, DiagnosticHttp());
  control.listen((_) => probe.cancel());
  out.send(control.sendPort);
  try {
    // Stessa inizializzazione delle estensioni, senza login o cookie.
    await MClient.prepareSourceNetwork();
    out.send(await probe.check(source, compareHome: true));
  } catch (_) {
    out.send(const [CheckPart(CheckStep.source, CheckState.runtime)]);
  } finally {
    control.close();
  }
}

class ProbeWorker {
  SendPort? _cancel;
  final _stopped = Completer<void>();
  void cancel() {
    if (_stopped.isCompleted) return;
    _stopped.complete();
    _cancel?.send(true);
  }

  Future<List<CheckPart>> run(Source source) async {
    const failure = [CheckPart(CheckStep.source, CheckState.runtime)];
    final port = ReceivePort();
    final result = Completer<List<CheckPart>>();
    Isolate? isolate;
    port.listen((message) {
      if (message is SendPort) {
        _cancel = message;
        if (_stopped.isCompleted) message.send(true);
      } else if (!result.isCompleted) {
        result.complete(message is List<CheckPart> ? message : failure);
      }
    });
    try {
      isolate = await Isolate.spawn(
        _probeWorker,
        (port.sendPort, source),
        onExit: port.sendPort,
        onError: port.sendPort,
      );
      return await Future.any([
        result.future,
        _stopped.future.then(
          (_) => const [CheckPart(CheckStep.source, CheckState.skipped)],
        ),
      ]).timeout(
        const Duration(seconds: 24),
        onTimeout: () => const [
          CheckPart(CheckStep.source, CheckState.timeout),
        ],
      );
    } finally {
      if (!result.isCompleted) {
        _cancel?.send(true);
        await result.future.timeout(
          const Duration(milliseconds: 350),
          onTimeout: () => failure,
        );
      }
      isolate?.kill(priority: Isolate.immediate);
      port.close();
    }
  }
}
