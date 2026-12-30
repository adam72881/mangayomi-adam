import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/eval/javascript/js_polyfills.dart';
import 'package:mangayomi/services/source_error_message.dart';

void main() {
  late HttpServer server;
  late String url;
  late String received;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    url = 'http://${server.address.address}:${server.port}/';
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      received = '${request.method} $body'.trim();
      request.response.write('ok');
      await request.response.close();
    });
  });

  Future<String> bridge(String name, List<Object?> args) async {
    final runtime = getJavascriptRuntime();
    JsHttpClient(runtime).init();
    final evaluated = await runtime.evaluateAsync('''
      (async () => {
        const result = await sendMessage(
          ${jsonEncode(name)},
          JSON.stringify(${jsonEncode(args)})
        );
        const parsed = JSON.parse(result);
        return String(parsed.statusCode);
      })()
    ''');
    final result = await runtime.handlePromise(evaluated);
    expect(result.isError, isFalse, reason: result.stringResult);
    return result.stringResult;
  }

  List<Object?> call(List<Object?> tail) => [
    null,
    {'useDartHttpClient': true},
    url,
    <String, String>{},
    ...tail,
  ];

  test(
    'GET without a timeout uses the default and does not read a body',
    () async {
      expect(await bridge('http_get', call(const [])), '200');
      expect(received, 'GET');
    },
  );

  test(
    'GET with an integer timeout does not cast the timeout as a body',
    () async {
      expect(await bridge('http_get', call([5000])), '200');
      expect(received, 'GET');
    },
  );

  test('GET with a timeout object reads timeoutMs', () async {
    expect(
      await bridge(
        'http_get',
        call([
          {'timeoutMs': 5000},
        ]),
      ),
      '200',
    );
    expect(received, 'GET');
  });

  test(
    'HEAD without a timeout and with an integer timeout both succeed',
    () async {
      expect(await bridge('http_head', call(const [])), '200');
      expect(received, 'HEAD');
      expect(await bridge('http_head', call([8000])), '200');
      expect(received, 'HEAD');
    },
  );

  test('POST keeps a string, map, or list body at index 4', () async {
    expect(await bridge('http_post', call(['hello'])), '200');
    expect(received, 'POST hello');

    expect(
      await bridge(
        'http_post',
        call([
          {'action': 'favorite'},
        ]),
      ),
      '200',
    );
    expect(received, 'POST action=favorite');

    expect(
      await bridge('http_post', [
        null,
        {'useDartHttpClient': true},
        url,
        {'Content-Type': 'application/x-www-form-urlencoded'},
        {'action': 'favorite'},
      ]),
      '200',
    );
    expect(received, 'POST action=favorite');

    expect(
      await bridge(
        'http_post',
        call([
          [104, 105],
        ]),
      ),
      '200',
    );
    expect(received, 'POST hi');
  });

  test(
    'POST accepts a timeout after the body, and a timeout with no body',
    () async {
      expect(await bridge('http_post', call(['hello', 4000])), '200');
      expect(received, 'POST hello');

      expect(
        await bridge(
          'http_post',
          call([
            'hello',
            {'timeoutMs': 4000},
          ]),
        ),
        '200',
      );
      expect(received, 'POST hello');

      expect(await bridge('http_post', call([4000])), '200');
      expect(received, 'POST');
    },
  );

  test(
    'get_bytes accepts an omitted timeout, an integer, and an object',
    () async {
      Future<void> bytes(List<Object?> tail) async {
        final runtime = getJavascriptRuntime();
        JsHttpClient(runtime).init();
        final evaluated = await runtime.evaluateAsync('''
        (async () => {
          const result = await sendMessage(
            "http_get_bytes",
            JSON.stringify(${jsonEncode(call(tail))})
          );
          const parsed = JSON.parse(result);
          return String(parsed.statusCode);
        })()
      ''');
        final result = await runtime.handlePromise(evaluated);
        expect(result.isError, isFalse, reason: result.stringResult);
        expect(result.stringResult, '200');
      }

      await bytes(const []);
      await bytes([5000]);
      await bytes([
        {'timeoutMs': 5000},
      ]);
      expect(received, 'GET');
    },
  );

  test(
    'a Dart cast error is reported as an app error, not a connection error',
    () {
      final described = describeSourceError(
        "type 'int' is not a subtype of type 'Map<dynamic, dynamic>?' in type cast",
        sourceName: 'Stripchat',
      );
      expect(described.reason, contains('errore interno'));
      expect(described.reason, isNot(contains('connessione non riuscita')));
      expect(described.reason, isNot(contains('connessione')));
    },
  );

  test(
    'abort cancels a slow GET and the retry loop does not send it again',
    () async {
      var hits = 0;
      final received = Completer<void>();
      final slow = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => slow.close(force: true));
      slow.listen((request) async {
        hits++;
        if (!received.isCompleted) received.complete();
        await Future<void>.delayed(const Duration(seconds: 2));
        try {
          request.response.write('late');
          await request.response.close();
        } catch (_) {}
      });
      final slowUrl = 'http://${slow.address.address}:${slow.port}/slow';
      final runtime = getJavascriptRuntime();
      JsHttpClient(runtime).init();
      installJsPolyfills(runtime);
      addTearDown(() {
        disposeJsPolyfills(runtime);
        runtime.dispose();
      });
      final evaluated = await runtime.evaluateAsync('''
      (async () => {
        const controller = new AbortController();
        globalThis.abortSlowFetch = () => controller.abort();
        const pending = fetch(${jsonEncode(slowUrl)}, {
          signal: controller.signal,
          timeout: 8000
        });
        try {
          await pending;
          return "completed";
        } catch (error) {
          return error.name || String(error);
        }
      })()
    ''');
      await received.future.timeout(const Duration(seconds: 5));
      runtime.evaluate('abortSlowFetch()');
      final result = await runtime.handlePromise(evaluated);
      expect(result.stringResult, 'AbortError');
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(hits, 1);
      if (evaluated.rawResult is JSRef) (evaluated.rawResult as JSRef).free();
      if (result.rawResult is JSRef) (result.rawResult as JSRef).free();
    },
  );

  test('parser keeps GET timeout separate from a POST body', () {
    final get = parseHttpBridgeCall('GET', [
      null,
      {},
      'https://example.test/',
      {},
      5000,
    ]);
    expect(get.body, isNull);
    expect(get.timeout, const Duration(milliseconds: 5000));

    final post = parseHttpBridgeCall('POST', [
      null,
      {},
      'https://example.test/',
      {},
      'hello',
      4000,
    ]);
    expect(post.body, 'hello');
    expect(post.timeout, const Duration(milliseconds: 4000));

    final legacy = parseHttpBridgeCall('POST', [
      null,
      {},
      'https://example.test/',
      {},
      {'q': 'a'},
    ]);
    expect(legacy.body, {'q': 'a'});
    expect(legacy.timeout, const Duration(seconds: 30));
  });
}
