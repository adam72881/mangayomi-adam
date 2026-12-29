import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/model/m_source.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:http/http.dart' as http;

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
      return await _toHttpResponse(client(args[1]), "HEAD", args);
    });
    runtime.onMessage('http_get', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "GET", args);
    });
    runtime.onMessage('http_post', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "POST", args);
    });
    runtime.onMessage('http_put', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "PUT", args);
    });
    runtime.onMessage('http_delete', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "DELETE", args);
    });
    runtime.onMessage('http_patch', (dynamic args) async {
      return await _toHttpResponse(client(args[1]), "PATCH", args);
    });
    runtime.onMessage('http_get_bytes', (dynamic args) async {
      final url = args[2] as String;
      final host = Uri.tryParse(url)?.host ?? '';
      await _enterHost(host);
      try {
        final httpClient = client(args[1]);
        final headers = (args[3] as Map?)?.toMapStringString;
        final timeout = _timeoutOf(args, 4);
        var response = await httpClient
            .get(Uri.parse(url), headers: headers)
            .timeout(timeout);
        if (response.statusCode == 429) {
          await _waitRetryAfter(response.headers['retry-after']);
          response = await httpClient
              .get(Uri.parse(url), headers: headers)
              .timeout(timeout);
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
    async get(url, headers, timeoutMs) {
        headers = headers;
        const result = await sendMessage(
            "http_get",
            JSON.stringify([null, this.reqcopyWith, url, headers, timeoutMs || 30000])
        );
        return JSON.parse(result);
    }
    async post(url, headers, body, timeoutMs) {
        headers = headers;
        const result = await sendMessage(
            "http_post",
            JSON.stringify([null, this.reqcopyWith, url, headers, body, timeoutMs || 30000])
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
  final ms = (args[index] as num?)?.toInt() ?? 30000;
  final clamped = ms < 1000 ? 1000 : (ms > 120000 ? 120000 : ms);
  return Duration(milliseconds: clamped);
}

Future<void> _waitRetryAfter(String? header) async {
  final wait = int.tryParse(header ?? '') ?? 1;
  await Future<void>.delayed(Duration(seconds: wait.clamp(1, 30)));
}

Future<String> _toHttpResponse(Client client, String method, List args) async {
  final url = args[2] as String;
  final host = Uri.tryParse(url)?.host ?? '';
  await _enterHost(host);
  try {
    return await _sendHttp(client, method, args);
  } finally {
    _leaveHost(host);
  }
}

bool _isJsonBody(Map<String, String>? headers) {
  final type = headers?[HttpHeaders.contentTypeHeader] ??
      headers?['Content-Type'] ??
      headers?['content-type'];
  return type?.contains('application/json') ?? false;
}

Future<String> _sendHttp(Client client, String method, List args) async {
  final url = args[2] as String;
  final headers = (args[3] as Map?)?.toMapStringString;
  final body = args.length >= 5
      ? args[4] is List
            ? args[4] as List
            : args[4] is String
            ? args[4] as String
            : (args[4] as Map?)?.toMapStringDynamic
      : null;

  final timeout = method == 'GET' || method == 'HEAD'
      ? _timeoutOf(args, 4)
      : _timeoutOf(args, 5);

  Future<http.Response> sendOnce() async {
    if (_isJsonBody(headers) && method != 'GET' && method != 'HEAD') {
      // A Request body can be sent only once, so each attempt builds a new one.
      final request = http.Request(method, Uri.parse(url));
      request.headers.addAll(headers ?? {});
      // A source that already serialized the body must not be encoded again.
      request.body = body is String ? body : json.encode(body);
      final streamed = await client
          .send(request)
          .timeout(timeout);
      return http.Response.fromStream(streamed);
    }
    final future = switch (method) {
      "HEAD" => client.head(Uri.parse(url), headers: headers),
      "GET" => client.get(Uri.parse(url), headers: headers),
      "POST" => client.post(Uri.parse(url), headers: headers, body: body),
      "PUT" => client.put(Uri.parse(url), headers: headers, body: body),
      "DELETE" => client.delete(Uri.parse(url), headers: headers, body: body),
      _ => client.patch(Uri.parse(url), headers: headers, body: body),
    };
    return future.timeout(timeout);
  }

  http.Response? response;
  Object? lastError;
  for (var attempt = 1; attempt <= 3; attempt++) {
    try {
      response = await sendOnce();
      lastError = null;
    } catch (error) {
      lastError = error;
      response = null;
    }
    // A successful first response is returned immediately. Retries happen
    // only after a timeout, a 429, or a 5xx.
    final status = response?.statusCode ?? 0;
    final retryable = lastError != null || status == 429 || status >= 500;
    if (!retryable || attempt == 3) break;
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
