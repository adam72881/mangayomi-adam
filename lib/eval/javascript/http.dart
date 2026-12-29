import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/model/m_source.dart';
import 'package:http/io_client.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http_retry_policy.dart';
import 'package:http/http.dart' as http;

final _inflightHttp = <String, HttpClient>{};

/// Closes the underlying client for one extension request.
void cancelExtensionHttp(String requestId) {
  final client = _inflightHttp.remove(requestId);
  client?.close(force: true);
}

class JsHttpClient {
  late JavascriptRuntime runtime;
  final MSource? source;
  JsHttpClient(this.runtime, {this.source});

  void init() {
    // MClient.init reads the settings row and builds a new interceptor stack;
    // doing that per request added measurable overhead to every source call.
    // Reuse one client per distinct request options for this runtime's life.
    final clientCache = <String, InterceptedClient>{};
    InterceptedClient client(dynamic reqcopyWith) {
      final map = (reqcopyWith as Map?)?.toMapStringDynamic;
      return clientCache.putIfAbsent(
        jsonEncode(map ?? const <String, dynamic>{}),
        // Linux source catalogue requests otherwise carry no browser identity.
        // Keep other platforms unchanged and preserve any explicit source UA.
        () => MClient.init(
          source: source,
          reqcopyWith: map,
          useDefaultUserAgent: Platform.isLinux,
        ),
      );
    }

    runtime.onMessage('http_head', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "HEAD", args, source);
    });
    runtime.onMessage('http_get', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "GET", args, source);
    });
    runtime.onMessage('http_post', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "POST", args, source);
    });
    runtime.onMessage('http_put', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "PUT", args, source);
    });
    runtime.onMessage('http_delete', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "DELETE", args, source);
    });
    runtime.onMessage('http_patch', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "PATCH", args, source);
    });
    runtime.onMessage('http_cancel', (dynamic args) {
      final id = args is List && args.isNotEmpty ? '${args[0]}' : '$args';
      cancelExtensionHttp(id);
      return null;
    });
    runtime.onMessage('http_get_bytes', (dynamic args) async {
      final url = args[2] as String;
      final host = Uri.tryParse(url)?.host ?? '';
      await _enterHost(host);
      try {
        final httpClient = client(args[1]);
        final headers = (args[3] as Map?)?.toMapStringString;
        final options = _optionsOf(args, 4);
        final timeout = _timeoutOf(args, 4);
        var response = await _sendCancellable(
          source: source,
          method: 'GET',
          url: url,
          headers: headers,
          body: null,
          timeout: timeout,
          requestId: options.requestId,
          fallback: httpClient,
        );
        if (response.statusCode == 429 &&
            httpMethodMayRetry('GET', retry: options.retry)) {
          await _waitRetryAfter(response.headers['retry-after']);
          response = await _sendCancellable(
            source: source,
            method: 'GET',
            url: url,
            headers: headers,
            body: null,
            timeout: timeout,
            requestId: options.requestId,
            fallback: httpClient,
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
    });
    runtime.evaluate('''
class Client {
    constructor(reqcopyWith) {
        this.reqcopyWith = reqcopyWith;
    }
    async head(url, headers, timeoutMs) {
        headers = headers;
        const result = await sendMessage(
            "http_head",
            JSON.stringify([null, this.reqcopyWith, url, headers, timeoutMs || 30000])
        );
        return JSON.parse(result);
    }
    async get(url, headers, timeoutMs, options) {
        headers = headers;
        const result = await sendMessage(
            "http_get",
            JSON.stringify([null, this.reqcopyWith, url, headers, timeoutMs || 30000, options || null])
        );
        return JSON.parse(result);
    }
    cancel(requestId) {
        sendMessage("http_cancel", JSON.stringify([requestId]));
    }
    async post(url, headers, body, timeoutMs, options) {
        headers = headers;
        const result = await sendMessage(
            "http_post",
            JSON.stringify([null, this.reqcopyWith, url, headers, body, timeoutMs || 30000, options || null])
        );
        return JSON.parse(result);
    }
    async put(url, headers, body, timeoutMs) {
        headers = headers;
        const result = await sendMessage(
            "http_put",
            JSON.stringify([null, this.reqcopyWith, url, headers, body, timeoutMs || 30000])
        );
        return JSON.parse(result);
    }
    async delete(url, headers, body, timeoutMs) {
        headers = headers;
        const result = await sendMessage(
            "http_delete",
            JSON.stringify([null, this.reqcopyWith, url, headers, body, timeoutMs || 30000])
        );
        return JSON.parse(result);
    }
    async patch(url, headers, body, timeoutMs) {
        headers = headers;
        const result = await sendMessage(
            "http_patch",
            JSON.stringify([null, this.reqcopyWith, url, headers, body, timeoutMs || 30000])
        );
        return JSON.parse(result);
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
        const result = await sendMessage(
            "http_get_bytes",
            JSON.stringify([null, this.reqcopyWith, url, headers || {}, timeoutMs || 30000])
        );
        return JSON.parse(result);
    }
}
''');
  }
}

final _hostSlots = <String, int>{};
const _hostLimit = 4;

final _hostLastRequest = <String, DateTime>{};

/// Minimum gap between requests to one host. The first request is not delayed.
const defaultHostGap = Duration(milliseconds: 200);

Future<void> _enterHost(String host) async {
  while ((_hostSlots[host] ?? 0) >= _hostLimit) {
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
  _hostSlots[host] = (_hostSlots[host] ?? 0) + 1;
  final last = _hostLastRequest[host];
  if (last != null) {
    final wait = defaultHostGap - DateTime.now().difference(last);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }
  _hostLastRequest[host] = DateTime.now();
}

void _leaveHost(String host) {
  final next = (_hostSlots[host] ?? 1) - 1;
  if (next <= 0) {
    _hostSlots.remove(host);
  } else {
    _hostSlots[host] = next;
  }
}

Duration _timeoutOf(List args, int index) {
  if (args.length <= index) return const Duration(seconds: 30);
  final raw = args[index];
  final fromOptions = readHttpCallOptions(
    args.length > index + 1 ? args[index + 1] : null,
  ).timeoutMs;
  final ms = raw is num ? raw.toInt() : (fromOptions ?? 30000);
  final clamped = ms < 1000 ? 1000 : (ms > 120000 ? 120000 : ms);
  return Duration(milliseconds: clamped);
}

({bool? retry, String? requestId}) _optionsOf(List args, int timeoutIndex) {
  final trailing = args.length > timeoutIndex + 1 ? args[timeoutIndex + 1] : null;
  final parsed = readHttpCallOptions(trailing);
  return (retry: parsed.retry, requestId: parsed.requestId);
}

Future<void> _waitRetryAfter(String? header) async {
  final wait = int.tryParse(header ?? '') ?? 1;
  await Future<void>.delayed(Duration(seconds: wait.clamp(1, 30)));
}

Future<String> _toHttpResponse(
  Client client,
  String method,
  List args,
  MSource? source,
) async {
  final url = args[2] as String;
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
}) async {
  if (requestId == null || requestId.isEmpty) {
    final future = switch (method) {
      'HEAD' => fallback.head(Uri.parse(url), headers: headers),
      'GET' => fallback.get(Uri.parse(url), headers: headers),
      'POST' => fallback.post(Uri.parse(url), headers: headers, body: body),
      'PUT' => fallback.put(Uri.parse(url), headers: headers, body: body),
      'DELETE' => fallback.delete(Uri.parse(url), headers: headers, body: body),
      _ => fallback.patch(Uri.parse(url), headers: headers, body: body),
    };
    return future.timeout(timeout);
  }
  final io = HttpClient();
  _inflightHttp[requestId] = io;
  final client = IOClient(io);
  try {
    final request = http.Request(method, Uri.parse(url));
    if (headers != null) request.headers.addAll(headers);
    if (body is String) {
      request.body = body;
    } else if (body is List<int>) {
      request.bodyBytes = body;
    } else if (body is Map) {
      request.body = json.encode(body);
    }
    final intercepted = await MCookieManager(
      null,
      sourceId: source?.id,
      sourceBaseUrl: source?.baseUrl,
    ).interceptRequest(request: request);
    final streamed = await client.send(intercepted).timeout(timeout);
    return await http.Response.fromStream(streamed);
  } finally {
    _inflightHttp.remove(requestId);
    client.close();
  }
}

bool _isJsonBody(Map<String, String>? headers) {
  final type = headers?[HttpHeaders.contentTypeHeader] ??
      headers?['Content-Type'] ??
      headers?['content-type'];
  return type?.contains('application/json') ?? false;
}

Future<String> _sendHttp(
  Client client,
  String method,
  List args,
  MSource? source,
) async {
  final url = args[2] as String;
  final headers = (args[3] as Map?)?.toMapStringString;
  // GET and HEAD put the timeout at index 4. Only methods with a body use
  // index 4 as the body.
  final hasBody = method != 'GET' && method != 'HEAD';
  final body = hasBody && args.length >= 5
      ? args[4] is List
            ? args[4] as List
            : args[4] is String
            ? args[4] as String
            : (args[4] as Map?)?.toMapStringDynamic
      : null;

  final timeoutIndex = method == 'GET' || method == 'HEAD' ? 4 : 5;
  final timeout = _timeoutOf(args, timeoutIndex);
  final options = _optionsOf(args, timeoutIndex);
  final allowRetry = httpMethodMayRetry(method, retry: options.retry);

  Future<http.Response> sendOnce() async {
    final payload = _isJsonBody(headers) && method != 'GET' && method != 'HEAD'
        ? (body is String ? body : json.encode(body))
        : body;
    return _sendCancellable(
      source: source,
      method: method,
      url: url,
      headers: headers,
      body: payload,
      timeout: timeout,
      requestId: options.requestId,
      fallback: client,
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
    // A successful first response is returned immediately. Retries happen
    // only after a timeout, a 429, or a 5xx, and only when the method allows it.
    final status = response?.statusCode ?? 0;
    final retryable =
        allowRetry && (lastError != null || status == 429 || status >= 500);
    if (!retryable || attempt == attempts) break;
    if (status == 429) {
      await _waitRetryAfter(response?.headers['retry-after']);
    } else {
      await Future<void>.delayed(Duration(milliseconds: 200 * attempt));
    }
  }
  if (response == null) {
    throw lastError ?? StateError('HTTP request failed');
  }
  return jsonEncode(response.toJson());
}
