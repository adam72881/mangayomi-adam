import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/user_verification.dart';

void main() {
  test(
    '139: un vecchio dato del browser o una pagina intermedia non bastano',
    () {
      expect(
        completedBrowserCheck(
          changed: false,
          title: 'Pagina',
          sameOrigin: true,
        ),
        isFalse,
      );
      expect(
        completedBrowserCheck(
          changed: true,
          title: 'Just a moment...',
          sameOrigin: true,
        ),
        isFalse,
      );
      expect(
        completedBrowserCheck(
          changed: true,
          title: 'Pagina',
          sameOrigin: false,
        ),
        isFalse,
      );
      expect(
        completedBrowserCheck(changed: true, title: 'Pagina', sameOrigin: true),
        isTrue,
      );
      expect(
        isCloudflare(
          http.Response(
            'controllo',
            200,
            headers: {'cf-mitigated': 'challenge'},
          ),
        ),
        isTrue,
      );
      expect(isCloudflare(http.Response('{"results":[]}', 200)), isFalse);
    },
  );

  test(
    '139: un solo nuovo tentativo dopo la chiusura, anche a sessione invariata',
    () async {
      var tries = 0;
      var dialogs = 0;
      Future<int> denied() async {
        tries++;
        throw Exception(
          'NEEDS_USER_VERIFICATION https://forum.example/captcha',
        );
      }

      await expectLater(
        afterUserVerification<int>(
          initial: denied,
          prompt: (error) async {
            dialogs++;
            expect(
              trustedVerificationUrl(error, 'https://forum.example', null),
              'https://forum.example/captcha',
            );
            return true;
          },
          retry: denied,
        ),
        throwsException,
      );
      expect(tries, 2);
      expect(dialogs, 1);
      await expectLater(
        afterUserVerification<int>(
          initial: denied,
          prompt: (_) async => false,
          retry: denied,
        ),
        throwsException,
      );
      expect(tries, 3);
      expect(
        trustedVerificationUrl(
          'NEEDS_USER_VERIFICATION https://forum.example.evil.test/',
          'https://forum.example',
          null,
        ),
        isNull,
      );
    },
  );

  test(
    '139: l’errore del client arriva alla fonte corretta, senza query',
    () async {
      final first = SourceBrowserCheck('A');
      final second = SourceBrowserCheck('B');
      await first.run(() async {
        final request = http.Request(
          'GET',
          Uri.parse('https://example.test/search?q=privato'),
        );
        final response = http.StreamedResponse(
          const Stream.empty(),
          403,
          headers: {'cf-mitigated': 'challenge'},
          request: request,
        );
        await expectLater(
          LoggerInterceptor(true).interceptResponse(response: response),
          throwsException,
        );
      });
      expect(
        first.failure('HTTP 403', 'https://example.test/'),
        contains('NEEDS_USER_VERIFICATION https://example.test/'),
      );
      expect(second.failure('HTTP 403', 'https://example.test/'), 'HTTP 403');
      expect(first.failure('HTTP 403', 'https://altra.test/'), 'HTTP 403');
      expect(
        first.failure('privato', 'https://example.test/'),
        isNot(contains('privato')),
      );
      expect(SourceBrowserCheck.current, isNull);
    },
  );

  group('isCloudflare', () {
    test('does not mistake an ordinary proxied 403 for a challenge', () {
      final response = http.Response(
        'Forbidden',
        403,
        headers: {'server': 'cloudflare'},
      );

      expect(isCloudflare(response), isFalse);
    });

    test('does not mistake an ordinary proxied 503 for a challenge', () {
      final response = http.Response(
        'Temporarily unavailable',
        503,
        headers: {'server': 'cloudflare-nginx'},
      );

      expect(isCloudflare(response), isFalse);
    });

    test('recognizes the official challenge response header', () {
      final response = http.Response(
        '<html>challenge</html>',
        403,
        headers: {'cf-mitigated': 'challenge', 'content-type': 'text/html'},
      );

      expect(isCloudflare(response), isTrue);
    });

    test('normalizes challenge header casing and whitespace', () {
      final response = http.Response(
        '<html>challenge</html>',
        503,
        headers: {'Cf-Mitigated': ' Challenge '},
      );

      expect(isCloudflare(response), isTrue);
    });

    test('does not require a Server header when challenge is explicit', () {
      final response = http.Response(
        '<html>challenge</html>',
        403,
        headers: {'cf-mitigated': 'challenge'},
      );

      expect(isCloudflare(response), isTrue);
    });

    test('rejects non-challenge cf-mitigated values', () {
      final response = http.Response(
        'Forbidden',
        403,
        headers: {'cf-mitigated': 'block'},
      );

      expect(isCloudflare(response), isFalse);
    });

    test('accepts a folded repeated challenge header', () {
      final response = http.Response(
        '<html>challenge</html>',
        403,
        headers: {'cf-mitigated': 'challenge, challenge'},
      );

      expect(isCloudflare(response), isTrue);
    });

    test('recognizes the interstitial by its body when the header is gone', () {
      final response = http.Response(
        '<html><head><title>Just a moment...</title></head>'
        '<script>window._cf_chl_opt = {};</script></html>',
        403,
        headers: {'server': 'cloudflare'},
      );

      expect(isCloudflare(response), isTrue);
    });

    test('does not treat an ordinary block page as a challenge', () {
      final response = http.Response(
        '<html><head><title>Attention Required! | Cloudflare</title></head>'
        '<body>Sorry, you have been blocked</body></html>',
        403,
        headers: {'server': 'cloudflare', 'cf-ray': '1234'},
      );

      expect(isCloudflare(response), isFalse);
    });

    test(
      'does not treat a 200 page carrying a challenge script as a challenge',
      () {
        final response = http.Response(
          '<html><script src="/cdn-cgi/challenge-platform/scripts/jsd/main.js">'
          '</script><body>content</body></html>',
          200,
          headers: {'server': 'cloudflare'},
        );

        expect(isCloudflare(response), isFalse);
      },
    );
  });

  group('CloudflareAlertScope', () {
    http.Response challengeResponse([
      String url = 'https://blocked.example/video',
    ]) => http.Response(
      '<html>challenge</html>',
      403,
      headers: {'cf-mitigated': 'challenge'},
      request: http.Request('GET', Uri.parse(url)),
    );

    test(
      'discards a challenged fallback when the operation succeeds',
      () async {
        final shown = <http.BaseResponse>[];
        final scope = CloudflareAlertScope(onShow: shown.add);

        final result = await scope.run<bool>(() async {
          await Future<void>.delayed(Duration.zero);
          await LoggerInterceptor(true)
              .interceptResponse(response: challengeResponse());
          return true;
        }, hasUsableResult: (result) => result);

        expect(result, isTrue);
        expect(shown, isEmpty);
      },
    );

    test('shows the final challenge when no usable result exists', () async {
      final shown = <http.BaseResponse>[];
      final scope = CloudflareAlertScope(onShow: shown.add);

      final result = await scope.run<bool>(() async {
        await LoggerInterceptor(true).interceptResponse(
          response: challengeResponse('https://first-blocked.example/video'),
        );
        await Future<void>.delayed(Duration.zero);
        await LoggerInterceptor(true)
            .interceptResponse(response: challengeResponse());
        return false;
      }, hasUsableResult: (result) => result);

      expect(result, isFalse);
      expect(shown, hasLength(1));
      expect(shown.single.request?.url.host, 'blocked.example');
    });

    test('shows the final challenge when the operation throws', () async {
      final shown = <http.BaseResponse>[];
      final scope = CloudflareAlertScope(onShow: shown.add);

      await expectLater(
        scope.run<void>(() async {
          await Future<void>.delayed(Duration.zero);
          await LoggerInterceptor(true)
              .interceptResponse(response: challengeResponse());
          throw StateError('No playable videos');
        }, hasUsableResult: (_) => false),
        throwsStateError,
      );

      expect(shown, hasLength(1));
      expect(shown.single.request?.url.host, 'blocked.example');
    });

    test('keeps concurrent video lookups isolated', () async {
      final usableShown = <http.BaseResponse>[];
      final failedShown = <http.BaseResponse>[];
      final usableScope = CloudflareAlertScope(onShow: usableShown.add);
      final failedScope = CloudflareAlertScope(onShow: failedShown.add);

      final results = await Future.wait([
        usableScope.run<bool>(() async {
          await Future<void>.delayed(Duration.zero);
          await LoggerInterceptor(true)
              .interceptResponse(response: challengeResponse());
          return true;
        }, hasUsableResult: (result) => result),
        failedScope.run<bool>(() async {
          await LoggerInterceptor(true)
              .interceptResponse(response: challengeResponse());
          await Future<void>.delayed(Duration.zero);
          return false;
        }, hasUsableResult: (result) => result),
      ]);

      expect(results, [true, false]);
      expect(usableShown, isEmpty);
      expect(failedShown, hasLength(1));
    });
  });
}
