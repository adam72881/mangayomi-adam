import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/model/m_source.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/cloudflare_challenge.dart';
import 'package:mangayomi/services/http_retry_policy.dart';
import 'package:mangayomi/services/js_bridge_error.dart';
import 'package:http/http.dart' as http;

// Anche le chiamate senza requestId appartengono al runtime che le ha
// avviate. La cancellazione interrompe pure le attese fra due tentativi.
class ExtensionHttpLifetime {
  final _stop = Completer<void>();
  final _clients = <void Function()>{};
  static final _key = Object();
  static ExtensionHttpLifetime? get current =>
      Zone.current[_key] as ExtensionHttpLifetime?;
  bool get cancelled => _stop.isCompleted;

  /// Lega un client a questo motore: si chiude con lui e non con gli altri
  /// motori aperti nello stesso isolate.
  void own(void Function() close) {
    _clients.add(close);
    registerExtensionHttpClient(close);
  }

  void release(void Function() close) {
    _clients.remove(close);
    _extensionHttpClients.remove(close);
  }

  void cancel() {
    if (!cancelled) _stop.complete();
    _extensionHttpClients.remove(cancel);
    for (final close in _clients.toList()) {
      release(close);
      try {
        close();
      } catch (_) {}
    }
  }

  void check() {
    if (cancelled) throw http.ClientException('Richiesta annullata');
  }

  Future<T> run<T>(Future<T> Function() action) async {
    check();
    return runZoned(action, zoneValues: {_key: this});
  }

  static Future<void> pause(Duration delay) async {
    final batch = current;
    if (batch == null) return Future<void>.delayed(delay);
    batch.check();
    final done = Completer<void>();
    final timer = Timer(delay, done.complete);
    try {
      await Future.any([done.future, batch._stop.future]);
      batch.check();
    } finally {
      timer.cancel();
    }
  }
}

final _inflightHttp = <String, void Function()>{};
final _cancelledHttp = <String>{};
final _extensionHttpClients = <void Function()>{};

/// Remembers a client owned by the current extension call so cancel can close
/// it even when the extension did not pass a request id.
void registerExtensionHttpClient(void Function() close) {
  _extensionHttpClients.add(close);
}

/// Closes the underlying client for one extension request.
void cancelExtensionHttp(String requestId) {
  if (requestId.isEmpty) return;
  _cancelledHttp.add(requestId);
  final close = _inflightHttp.remove(requestId);
  close?.call();
}

/// True after [cancelExtensionHttp] for this id. A cancelled call is not retried.
bool extensionHttpCancelled(String? requestId) {
  return ExtensionHttpLifetime.current?.cancelled == true ||
      (requestId != null &&
          requestId.isNotEmpty &&
          _cancelledHttp.contains(requestId));
}

/// Closes every in-flight extension HTTP client on this isolate.
void cancelAllExtensionHttp() {
  final pending = Map<String, void Function()>.of(_inflightHttp);
  _inflightHttp.clear();
  for (final entry in pending.entries) {
    _cancelledHttp.add(entry.key);
    try {
      entry.value();
    } catch (_) {}
  }
  // La chiusura di un motore toglie dall'elenco anche i suoi client.
  while (_extensionHttpClients.isNotEmpty) {
    final close = _extensionHttpClients.first;
    _extensionHttpClients.remove(close);
    try {
      close();
    } catch (_) {}
  }
}

// Un singolo salto per richiesta nativa. Il bridge applica le opzioni
// originali dell'estensione, compresi il limite di salti e l'annullamento.
// Rhttp non legge Request.followRedirects: va configurato già alla creazione.
Map<String, dynamic> sourceTransportOptions(Map<String, dynamic>? options) => {
  ...?options,
  'followRedirects': false,
  'verifyCertificates': true,
};

class JsHttpClient {
  late JavascriptRuntime runtime;
  final MSource? source;
  JsHttpClient(this.runtime, {this.source});

  final _lifetime = ExtensionHttpLifetime();

  /// Annulla soltanto le richieste di questo motore. Una riserva eliminata
  /// dalla cache non deve interrompere l'estensione che si sta aprendo.
  void dispose() => _lifetime.cancel();

  void init() {
    final lifetime = _lifetime;
    final browserCheck = SourceBrowserCheck.current;
    registerExtensionHttpClient(lifetime.cancel);
    Future<dynamic> bridge(Future<dynamic> Function() run) => _bridgeHttp(() {
      if (browserCheck != null) {
        return browserCheck.run(() => lifetime.run(run));
      }
      return lifetime.run(run);
    });
    // MClient.init reads the settings row and builds a new interceptor stack;
    // doing that per request added measurable overhead to every source call.
    // Reuse one client per distinct request options for this runtime's life.
    final clientCache = <String, InterceptedClient>{};
    InterceptedClient client(dynamic reqcopyWith) {
      final map = reqcopyWith is Map ? reqcopyWith.toMapStringDynamic : null;
      return clientCache.putIfAbsent(
        jsonEncode(map ?? const <String, dynamic>{}),
        // Linux source catalogue requests otherwise carry no browser identity.
        // Keep other platforms unchanged and preserve any explicit source UA.
        () {
          final created = MClient.init(
            source: source,
            reqcopyWith: sourceTransportOptions(map),
            // MCookieManager distingue il browser effettivo dalla stringa
            // predefinita, che su iOS non deve simulare Android.
            useDefaultUserAgent: true,
            // A cancelled call closes its own client. The shared pool must
            // stay open for the next source call.
            // La verifica avviene una volta, dopo la lettura del corpo.
            showCloudFlareError: false,
            dedicated: true,
          );
          lifetime.own(created.close);
          return created;
        },
      );
    }

    runtime.onMessage('http_head', (dynamic args) async {
      return bridge(() async {
        final list = _argList(args);
        return await _toHttpResponse(client(list[1]), "HEAD", list, source);
      });
    });
    runtime.onMessage('http_get', (dynamic args) async {
      return bridge(() async {
        final list = _argList(args);
        return await _toHttpResponse(client(list[1]), "GET", list, source);
      });
    });
    runtime.onMessage('http_post', (dynamic args) async {
      return bridge(() async {
        final list = _argList(args);
        return await _toHttpResponse(client(list[1]), "POST", list, source);
      });
    });
    runtime.onMessage('http_put', (dynamic args) async {
      return bridge(() async {
        final list = _argList(args);
        return await _toHttpResponse(client(list[1]), "PUT", list, source);
      });
    });
    runtime.onMessage('http_delete', (dynamic args) async {
      return bridge(() async {
        final list = _argList(args);
        return await _toHttpResponse(client(list[1]), "DELETE", list, source);
      });
    });
    runtime.onMessage('http_patch', (dynamic args) async {
      return bridge(() async {
        final list = _argList(args);
        return await _toHttpResponse(client(list[1]), "PATCH", list, source);
      });
    });
    runtime.onMessage('http_cancel', (dynamic args) {
      final id = args is List && args.isNotEmpty ? '${args[0]}' : '$args';
      cancelExtensionHttp(id);
      return null;
    });
    runtime.onMessage('http_get_bytes', (dynamic args) async {
      return bridge(() => _httpGetBytes(args, client, source));
    });
    installClientApi(runtime);
  }

  // La diagnosi usa lo stesso contratto JS, con un trasporto di sola lettura.
  static void installClientApi(JavascriptRuntime runtime) {
    runtime.evaluate('''
function __httpBridgeError(error) {
    var message = "HTTP request failed";
    var statusCode = null;
    var response = null;
    if (error && typeof error === "object") {
        message = error.message || String(error);
        if (error.statusCode != null) statusCode = error.statusCode;
        else if (error.status != null) statusCode = error.status;
        response = error.response || null;
    } else if (typeof error === "string") {
        message = error;
    } else if (error != null) {
        message = String(error);
    }
    var err = new Error(message);
    if (statusCode != null) {
        err.statusCode = statusCode;
        err.status = statusCode;
        err.response = response || { statusCode: statusCode, status: statusCode };
    } else if (response) {
        err.response = response;
    }
    return err;
}
class Client {
    constructor(reqcopyWith) {
        this.reqcopyWith = reqcopyWith;
    }
    async head(url, headers, timeoutMs, options) {
        headers = headers;
        try {
            const result = await sendMessage(
                "http_head",
                JSON.stringify([null, this.reqcopyWith, url, headers, timeoutMs || 30000, options || null])
            );
            return JSON.parse(result);
        } catch (error) {
            throw __httpBridgeError(error);
        }
    }
    async get(url, headers, timeoutMs, options) {
        headers = headers;
        try {
            const result = await sendMessage(
                "http_get",
                JSON.stringify([null, this.reqcopyWith, url, headers, timeoutMs || 30000, options || null])
            );
            return JSON.parse(result);
        } catch (error) {
            throw __httpBridgeError(error);
        }
    }
    cancel(requestId) {
        sendMessage("http_cancel", JSON.stringify([requestId]));
    }
    async post(url, headers, body, timeoutMs, options) {
        headers = headers;
        try {
            const result = await sendMessage(
                "http_post",
                JSON.stringify([null, this.reqcopyWith, url, headers, body, timeoutMs || 30000, options || null])
            );
            return JSON.parse(result);
        } catch (error) {
            throw __httpBridgeError(error);
        }
    }
    async put(url, headers, body, timeoutMs, options) {
        headers = headers;
        try {
            const result = await sendMessage(
                "http_put",
                JSON.stringify([null, this.reqcopyWith, url, headers, body, timeoutMs || 30000, options || null])
            );
            return JSON.parse(result);
        } catch (error) {
            throw __httpBridgeError(error);
        }
    }
    async delete(url, headers, body, timeoutMs, options) {
        headers = headers;
        try {
            const result = await sendMessage(
                "http_delete",
                JSON.stringify([null, this.reqcopyWith, url, headers, body, timeoutMs || 30000, options || null])
            );
            return JSON.parse(result);
        } catch (error) {
            throw __httpBridgeError(error);
        }
    }
    async patch(url, headers, body, timeoutMs, options) {
        headers = headers;
        try {
            const result = await sendMessage(
                "http_patch",
                JSON.stringify([null, this.reqcopyWith, url, headers, body, timeoutMs || 30000, options || null])
            );
            return JSON.parse(result);
        } catch (error) {
            throw __httpBridgeError(error);
        }
    }
    async postJson(url, headers, body, timeoutMs) {
        headers = Object.assign({"Content-Type": "application/json"}, headers || {});
        const payload = typeof body === "string" ? body : JSON.stringify(body);
        return this.post(url, headers, payload, timeoutMs);
    }
    async postForm(url, headers, body, timeoutMs) {
        headers = Object.assign({"Content-Type": "application/x-www-form-urlencoded"}, headers || {});
        const payload = typeof body === "string" ? body : new URLSearchParams(body).toString();
        return this.post(url, headers, payload, timeoutMs);
    }
    async postRaw(url, headers, body, timeoutMs) {
        return this.post(url, headers || {}, body, timeoutMs);
    }
    async getBytes(url, headers, timeoutMs) {
        try {
            const result = await sendMessage(
                "http_get_bytes",
                JSON.stringify([null, this.reqcopyWith, url, headers || {}, timeoutMs || 30000])
            );
            return JSON.parse(result);
        } catch (error) {
            throw __httpBridgeError(error);
        }
    }
}
''');
  }
}

Future<dynamic> _bridgeHttp(Future<dynamic> Function() run) async {
  try {
    return await run();
  } catch (error) {
    // A Map becomes a JavaScript object. A thrown String becomes a JavaScript
    // string, which is why extensions could not read status or message.
    throw jsBridgeErrorMap(error);
  }
}

Future<String> _httpGetBytes(
  dynamic args,
  InterceptedClient Function(dynamic reqcopyWith) client,
  MSource? source,
) async {
  final call = parseHttpBridgeCall('GET', _argList(args));
  final url = call.url;
  final host = Uri.tryParse(url)?.host ?? '';
  await _enterHost(host);
  try {
    final argsList = _argList(args);
    final httpClient = client(argsList[1]);
    final headers = call.headers;
    final timeout = call.timeout;
    final reqcopyWith = argsList.length > 1 && argsList[1] is Map
        ? (argsList[1] as Map).toMapStringDynamic
        : null;
    var response = await _sendCancellable(
      source: source,
      method: 'GET',
      url: url,
      headers: headers,
      body: null,
      timeout: timeout,
      requestId: call.requestId,
      fallback: httpClient,
      reqcopyWith: reqcopyWith,
    );
    if (response.statusCode == 429 &&
        call.retry == true &&
        SourceBrowserCheck.current?.manualRetry != true &&
        !extensionHttpCancelled(call.requestId)) {
      await _waitRetryAfter(response.headers['retry-after']);
      response = await _sendCancellable(
        source: source,
        method: 'GET',
        url: url,
        headers: headers,
        body: null,
        timeout: timeout,
        requestId: call.requestId,
        fallback: httpClient,
        reqcopyWith: reqcopyWith,
      );
    }
    return jsonEncode({
      'statusCode': response.statusCode,
      'headers': response.headers,
      'bodyBytes': base64Encode(response.bodyBytes),
    });
  } finally {
    _leaveHost(host);
  }
}

final _hostSlots = <String, int>{};
const _hostLimit = 4;

final _hostLastRequest = <String, DateTime>{};

/// Minimum gap between requests to one host. The first request is not delayed.
const defaultHostGap = Duration(milliseconds: 200);

Future<void> _enterHost(String host) async {
  while ((_hostSlots[host] ?? 0) >= _hostLimit) {
    await ExtensionHttpLifetime.pause(const Duration(milliseconds: 40));
  }
  ExtensionHttpLifetime.current?.check();
  _hostSlots[host] = (_hostSlots[host] ?? 0) + 1;
  try {
    final last = _hostLastRequest[host];
    final now = DateTime.now();
    final start = last == null || last.add(defaultHostGap).isBefore(now)
        ? now
        : last.add(defaultHostGap);
    _hostLastRequest[host] = start;
    if (start.isAfter(now)) {
      await ExtensionHttpLifetime.pause(start.difference(now));
    }
  } catch (_) {
    _leaveHost(host);
    rethrow;
  }
}

void _leaveHost(String host) {
  final next = (_hostSlots[host] ?? 1) - 1;
  if (next <= 0) {
    _hostSlots.remove(host);
  } else {
    _hostSlots[host] = next;
  }
}

List _argList(dynamic args) {
  if (args is List) return args;
  throw ArgumentError('HTTP bridge expected a list of arguments');
}

/// One decoded Client call.
///
/// GET, HEAD and get_bytes put the timeout at index 4. POST, PUT, PATCH and
/// DELETE put the body at index 4 and the timeout at index 5. A 0.9.7 call
/// stops after the headers, or after the body, and has no timeout slot.
class HttpBridgeCall {
  const HttpBridgeCall({
    required this.url,
    required this.headers,
    required this.body,
    required this.timeout,
    required this.retry,
    required this.requestId,
  });

  final String url;
  final Map<String, String>? headers;
  final Object? body;
  final Duration timeout;
  final bool? retry;
  final String? requestId;
}

HttpBridgeCall parseHttpBridgeCall(String method, List args) {
  final url = args.length > 2 ? '${args[2] ?? ''}' : '';
  final headers = args.length > 3 && args[3] is Map
      ? (args[3] as Map).toMapStringString
      : null;
  final hasBody = method != 'GET' && method != 'HEAD';
  Object? body;
  var timeoutIndex = hasBody ? 5 : 4;
  if (hasBody && args.length > 4) {
    final slot = args[4];
    // A timeout that landed in the body slot is not a body. A map stays a
    // body: 0.9.7 and current POST calls send form and JSON objects there.
    if (slot is num) {
      timeoutIndex = 4;
    } else {
      body = _bodyOf(slot);
    }
  }
  final timeoutSlot = args.length > timeoutIndex ? args[timeoutIndex] : null;
  final optionsSlot = args.length > timeoutIndex + 1
      ? args[timeoutIndex + 1]
      : null;
  final timeoutOptions = readHttpCallOptions(
    timeoutSlot is Map ? timeoutSlot : null,
  );
  final trailing = readHttpCallOptions(optionsSlot);
  final timeoutMs =
      _timeoutMsOf(timeoutSlot) ??
      trailing.timeoutMs ??
      timeoutOptions.timeoutMs ??
      30000;
  final clamped = timeoutMs < 1000
      ? 1000
      : (timeoutMs > 120000 ? 120000 : timeoutMs);
  return HttpBridgeCall(
    url: url,
    headers: headers,
    body: body,
    timeout: Duration(milliseconds: clamped),
    retry: trailing.retry ?? timeoutOptions.retry,
    requestId: trailing.requestId ?? timeoutOptions.requestId,
  );
}

int? _timeoutMsOf(Object? raw) {
  if (raw is num) return raw.toInt();
  if (raw is Map) return readHttpCallOptions(raw).timeoutMs;
  return null;
}

Object? _bodyOf(Object? slot) {
  if (slot == null) return null;
  if (slot is String) return slot;
  if (slot is List) {
    return slot.map((item) => item is num ? item.toInt() : item).toList();
  }
  if (slot is Map) return slot.toMapStringDynamic;
  return slot.toString();
}

Future<void> _waitRetryAfter(String? header) async {
  final wait = int.tryParse(header ?? '') ?? 1;
  await ExtensionHttpLifetime.pause(Duration(seconds: wait.clamp(1, 30)));
}

Future<String> _toHttpResponse(
  Client client,
  String method,
  List args,
  MSource? source,
) async {
  final url = parseHttpBridgeCall(method, args).url;
  final host = Uri.tryParse(url)?.host ?? '';
  await _enterHost(host);
  try {
    return await _sendHttp(client, method, args, source);
  } finally {
    _leaveHost(host);
  }
}

Future<http.Response> _sendCancellable({
  required MSource? source,
  required String method,
  required String url,
  required Map<String, String>? headers,
  required Object? body,
  required Duration timeout,
  required String? requestId,
  required Client fallback,
  Map<String, dynamic>? reqcopyWith,
}) async {
  ExtensionHttpLifetime.current?.check();
  final prepared = prepareHttpBody(body, headers);
  final payload = prepared.body;
  final sentHeaders = prepared.headers;
  Future<http.Response> sendWith(Client client) {
    return followRedirectsCapturingCookies(
      client: client,
      method: method,
      url: url,
      headers: sentHeaders,
      body: payload,
      timeout: timeout,
      followRedirects: reqcopyWith?['followRedirects'] != false,
      maxRedirects: (reqcopyWith?['maxRedirects'] as num?)?.toInt() ?? 5,
      apiUrl: source?.apiUrl,
      baseUrl: source?.baseUrl,
      browserReview: ResolveCloudFlareChallenge(
        true,
        sourceBaseUrl: source?.baseUrl,
        sourceApiUrl: source?.apiUrl,
      ).shouldAttemptRetryOnResponse,
    );
  }

  if (requestId == null || requestId.isEmpty) {
    return sendWith(fallback);
  }
  if (extensionHttpCancelled(requestId)) {
    throw http.ClientException('Request cancelled', Uri.tryParse(url));
  }
  // Same stack as a normal call: rhttp or the Dart client, DoH, cookies,
  // and the Cloudflare retry policy. The client is not the shared pool, so
  // closing it cancels only this request.
  final client = MClient.init(
    source: source,
    reqcopyWith: sourceTransportOptions(reqcopyWith),
    useDefaultUserAgent: true,
    showCloudFlareError: false,
    dedicated: true,
  );
  final owner = ExtensionHttpLifetime.current;
  if (owner == null) {
    registerExtensionHttpClient(client.close);
  } else {
    owner.own(client.close);
  }
  _inflightHttp[requestId] = client.close;
  try {
    return await sendWith(client);
  } finally {
    _inflightHttp.remove(requestId);
    owner?.release(client.close);
    _extensionHttpClients.remove(client.close);
    client.close();
  }
}

String? _contentType(Map<String, String>? headers) {
  return headers?[HttpHeaders.contentTypeHeader] ??
      headers?['Content-Type'] ??
      headers?['content-type'];
}

bool _isFormBody(Map<String, String>? headers) {
  return _contentType(headers)?.contains('application/x-www-form-urlencoded') ??
      false;
}

/// Body and headers ready for the HTTP client.
///
/// A string-only map with no content type stays a form body, which is what
/// `package:http` sent for older extensions. Any other map is JSON. When the
/// caller set no content type, JSON gets `application/json`.
({Object? body, Map<String, String>? headers}) prepareHttpBody(
  Object? body,
  Map<String, String>? headers,
) {
  final nextHeaders = Map<String, String>.from(headers ?? const {});
  if (body is List) {
    return (
      body: <int>[
        for (final item in body)
          if (item is num) item.toInt(),
      ],
      headers: nextHeaders,
    );
  }
  if (body is! Map) return (body: body, headers: nextHeaders);

  final stringValues = body.values.every((value) => value is String);
  final form =
      _isFormBody(nextHeaders) ||
      (_contentType(nextHeaders) == null && stringValues);
  if (form) {
    _setContentType(nextHeaders, 'application/x-www-form-urlencoded');
    return (
      body: body.entries
          .map(
            (entry) =>
                '${Uri.encodeQueryComponent('${entry.key}')}='
                '${Uri.encodeQueryComponent('${entry.value}')}',
          )
          .join('&'),
      headers: nextHeaders,
    );
  }
  if (_contentType(nextHeaders) == null) {
    _setContentType(nextHeaders, 'application/json');
  }
  return (body: json.encode(body), headers: nextHeaders);
}

void _setContentType(Map<String, String> headers, String value) {
  headers[HttpHeaders.contentTypeHeader] = value;
}

/// Kept for callers that only need the encoded body.
Object? encodeHttpBody(Object? body, Map<String, String>? headers) {
  return prepareHttpBody(body, headers).body;
}

bool _isRedirectStatus(int status) =>
    status == 301 ||
    status == 302 ||
    status == 303 ||
    status == 307 ||
    status == 308;

/// Follows redirects one hop at a time so Set-Cookie on a 302 is stored
/// before the next request. The cookie interceptor records each hop.
/// Waits for [send], but if a Cloudflare solve is in progress the caller's
/// short timeout is extended until that solve and the retry can finish.
Future<http.StreamedResponse> sendAllowingCloudflareSolve(
  Future<http.StreamedResponse> send,
  Duration timeout,
) async {
  try {
    return await send.timeout(timeout);
  } on TimeoutException {
    if (cloudflareSolvesInFlight <= 0) rethrow;
    return await send.timeout(const Duration(seconds: 20));
  }
}

Future<http.Response> followRedirectsCapturingCookies({
  required Client client,
  required String method,
  required String url,
  required Map<String, String>? headers,
  required Object? body,
  required Duration timeout,
  required bool followRedirects,
  required int maxRedirects,
  String? apiUrl,
  String? baseUrl,
  Future<bool> Function(http.Response)? browserReview,
}) async {
  var reviewed = false;
  var currentMethod = method;
  var currentUrl = url;
  var currentBody = body;
  var hopHeaders = headers;
  http.Response? response;
  for (var hop = 0; hop <= maxRedirects; hop++) {
    ExtensionHttpLifetime.current?.check();
    final uri = Uri.parse(currentUrl);
    // http_interceptor 2.0 ripete send() come richiesta non in streaming:
    // prova poi a convertire Response in StreamedResponse. Per il bridge JS
    // leggiamo ogni risposta una volta, anche per i controlli HTML con 200.
    Future<http.Response> readOnce() async {
      ExtensionHttpLifetime.current?.check();
      final request = http.Request(currentMethod, uri)
        ..followRedirects = false
        ..headers.addAll(hopHeaders ?? const {});
      final payload = currentBody;
      if (payload != null &&
          currentMethod != 'GET' &&
          currentMethod != 'HEAD') {
        if (payload is String) {
          request.body = payload;
        } else if (payload is List<int>) {
          request.bodyBytes = payload;
        } else {
          request.body = payload.toString();
        }
      }
      final streamed = await sendAllowingCloudflareSolve(
        client.send(request),
        timeout,
      );
      return http.Response.fromStream(streamed).timeout(timeout);
    }

    response = await readOnce();
    final check = SourceBrowserCheck.current;
    var challenged = isCloudflare(response);
    if (challenged &&
        !reviewed &&
        check?.manualRetry != true &&
        (method == 'GET' || method == 'HEAD') &&
        browserReview != null) {
      reviewed = true;
      if (await browserReview(response)) {
        response = await readOnce();
        challenged = isCloudflare(response);
        check?.note(
          'Controllo su ${uri.host}: risposta HTTP ${response.statusCode}.',
        );
      }
    } else if (check?.manualRetry == true) {
      check?.note(
        'Dopo la verifica su ${uri.host}: HTTP ${response.statusCode}.',
      );
    }
    if (challenged) {
      if (check != null) {
        check.begin();
        check.blocked = true;
        check.blockedHost = uri.host;
        check.blockedPage = declaredApiPage(uri, apiUrl, baseUrl);
        check.note(
          'Cloudflare: ${uri.host} richiede un controllo (HTTP ${response.statusCode}).',
        );
      }
      // Come per una normale risposta HTTP, il client JS riceve lo stato
      // invece di un'eccezione. Non esporre il documento di verifica, gli
      // altri header o i dati della richiesta all'estensione.
      return http.Response(
        '',
        response.statusCode,
        headers: const {'cf-mitigated': 'challenge'},
      );
    }
    check?.receivedResponse(uri, response.statusCode);
    if (!followRedirects || !_isRedirectStatus(response.statusCode)) {
      return response;
    }
    final location = response.headers['location'];
    if (location == null || location.trim().isEmpty) return response;
    final target = uri.resolve(location);
    if (!const {'http', 'https'}.contains(target.scheme) ||
        target.userInfo.isNotEmpty ||
        (uri.scheme == 'https' && target.scheme != 'https')) {
      return response;
    }
    if (response.statusCode == 303 ||
        ((response.statusCode == 301 || response.statusCode == 302) &&
            currentMethod != 'GET' &&
            currentMethod != 'HEAD')) {
      currentMethod = 'GET';
      currentBody = null;
    }
    if (target.origin != uri.origin) {
      // Non inoltrare moduli o credenziali ad altre origini. L'intercettore
      // applicherà soltanto la sessione valida per la nuova destinazione.
      if (currentMethod != 'GET' && currentMethod != 'HEAD') return response;
      hopHeaders = {
        for (final entry in (hopHeaders ?? const <String, String>{}).entries)
          if (const {
            'accept',
            'accept-language',
            'range',
            'user-agent',
          }.contains(entry.key.toLowerCase()))
            entry.key: entry.value,
      };
    }
    currentUrl = target.toString();
  }
  return response!;
}

Future<String> _sendHttp(
  Client client,
  String method,
  List args,
  MSource? source,
) async {
  final call = parseHttpBridgeCall(method, args);
  final url = call.url;
  final headers = call.headers;
  final body = call.body;
  final timeout = call.timeout;
  final allowRetry =
      SourceBrowserCheck.current?.manualRetry != true &&
      httpMethodMayRetry(method, retry: call.retry);

  final reqcopyWith = args.length > 1 && args[1] is Map
      ? (args[1] as Map).toMapStringDynamic
      : null;

  Future<http.Response> sendOnce() async {
    return _sendCancellable(
      source: source,
      method: method,
      url: url,
      headers: headers,
      body: body,
      timeout: timeout,
      requestId: call.requestId,
      fallback: client,
      reqcopyWith: reqcopyWith,
    );
  }

  http.Response? response;
  Object? lastError;
  final attempts = allowRetry ? 3 : 1;
  for (var attempt = 1; attempt <= attempts; attempt++) {
    try {
      response = await sendOnce();
      lastError = null;
    } catch (error) {
      lastError = error;
      response = null;
    }
    // Come in 0.9.97, una risposta HTTP è già un risultato. Ripetere
    // 429 e 5xx solo su richiesta della fonte, mai un controllo del browser.
    // Senza risposta si applica ancora la politica degli errori di rete.
    final status = response?.statusCode ?? 0;
    final retryable =
        allowRetry &&
        !extensionHttpCancelled(call.requestId) &&
        (response == null
            ? lastError is! CloudflareChallengeException
            : call.retry == true &&
                  (status == 429 || status >= 500) &&
                  !isCloudflare(response));
    if (!retryable || attempt == attempts) break;
    if (status == 429) {
      await _waitRetryAfter(response?.headers['retry-after']);
    } else {
      await ExtensionHttpLifetime.pause(Duration(milliseconds: 200 * attempt));
    }
  }
  if (response == null) {
    throw lastError ?? StateError('HTTP request failed');
  }
  return jsonEncode(response.toJson());
}
