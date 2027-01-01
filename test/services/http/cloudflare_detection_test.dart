import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/user_verification.dart';

void main() {
  test(
    '144: al rientro dalla verifica attende il browser della stessa origine',
    () async {
      final pagina = Uri.https('fonte.test', '/catalogo');
      final browser = VerificationBrowser(pagina);
      var letture = 0;
      final risposta = Completer<String>();
      Future<String> leggi() {
        letture++;
        return risposta.future;
      }

      for (final destinazione in [
        'https://altro.test/',
        'https://fonte.test:444/',
        'http://fonte.test/',
        'https://utente@fonte.test/',
        'about:blank',
      ]) {
        browser.pageLoaded(Uri.parse(destinazione), leggi);
      }
      expect(letture, 0);
      browser.pageLoaded(pagina, leggi);
      browser.pageLoaded(pagina, leggi);
      final rientro = browser.finish();
      risposta.complete('Browser locale');
      expect(await rientro, 'Browser locale');
      expect(letture, 1);
      expect(await VerificationBrowser(pagina).finish(), isEmpty);
    },
  );

  test(
    '144: nessuna identità inventata quando la pagina è già chiusa',
    () async {
      final pagina = Uri.https('fonte.test');
      final browser = VerificationBrowser(pagina);
      browser.pageLoaded(pagina, () async => throw StateError('Pagina chiusa'));
      expect(await browser.finish(), isEmpty);
      browser.pageLoaded(pagina, () async => 'errato\r\nCampo: no');
      expect(await browser.finish(), isEmpty);
      browser.pageLoaded(pagina, () async => 'Browser');
      expect(await browser.finish(), 'Browser');
    },
  );

  test('141: una risposta JSON su iPhone può non avere il titolo', () {
    bool check(
      String mime, {
      int code = 200,
      bool same = true,
      bool blocked = false,
    }) => completedBrowserCheck(
      changed: false,
      title: null,
      sameOrigin: same,
      mimeType: mime,
      mainFrameStatus: code,
      challenge: blocked,
    );
    expect(check('application/json; charset=utf-8'), isTrue);
    expect(check('application/vnd.api+json'), isTrue);
    expect(check('text/html'), isFalse);
    expect(check('application/json', same: false), isFalse);
    expect(check('application/json', blocked: true), isFalse);
    expect(check('application/json', code: 403), isFalse);
  });

  test('141: testi, errori JSON, script e titoli di contenuti non aprono una verifica', () {
    const signal = {'cf-mitigated': 'challenge'};
    const title = '<title>Just a moment...</title>';
    for (final status in [200, 403, 503]) {
      expect(
        isCloudflare(
          http.Response(
            '  {"results": ["$title _cf_chl_opt"]}',
            status,
            headers: signal,
          ),
        ),
        isFalse,
      );
      expect(
        isCloudflare(
          http.Response(
            '<html><title>Just a moment - Film</title></html>',
            status,
          ),
        ),
        isFalse,
      );
      expect(
        isCloudflare(
          http.Response('<html><body>$title _cf_chl_opt</body></html>', status),
        ),
        isFalse,
      );
      expect(
        isCloudflare(
          http.Response(
            'Sito non disponibile',
            status,
            headers: {'server': 'ddos-guard'},
          ),
        ),
        isFalse,
      );
    }
    for (final status in [401, 429, 451]) {
      expect(
        isCloudflare(http.Response(title, status, headers: signal)),
        isFalse,
      );
    }
    final document = http.Response(
      '<head>$title</head><body>_cf_chl_opt</body>',
      200,
    );
    expect(isCloudflare(document), isFalse);
    expect(looksLikeInterstitial(document), isTrue);
  });

  test(
    '141: lo stato non sopravvive a una risposta normale della stessa origine',
    () {
      const origin = 'https://esempio.test';
      final first = SourceBrowserCheck('Prova')
        ..blocked = true
        ..blockedHost = 'esempio.test';
      first.receivedResponse(Uri.parse('https://altro.test/'), 200);
      expect(first.blocked, isTrue);
      first.receivedResponse(Uri.parse('$origin/api'), 200);
      expect(
        first.failure('Risposta non valida', origin),
        'Risposta non valida',
      );
      first.blocked = true;
      first.blockedHost = 'esempio.test';
      first.receivedResponse(Uri.parse('$origin/api'), 403);
      expect(first.failure('HTTP 403', origin), 'HTTP 403');
      final second = SourceBrowserCheck('Prova', manualRetry: true)
        ..blocked = true;
      expect(second.failure('HTTP 429', origin), 'HTTP 429');
      expect(second.failure('timeout', origin), 'timeout');
      expect(
        second.failure('NEEDS_USER_VERIFICATION $origin', origin),
        contains('non ha confermato'),
      );
    },
  );

  test('140: su iOS solo un documento valido della stessa origine consente di riprovare', () {
    bool ready(int? status, {bool blocked = false, String title = 'Pagina'}) =>
        completedBrowserCheck(
          changed: false,
          title: title,
          sameOrigin: true,
          mainFrameStatus: status,
          challenge: blocked,
        );
    expect(ready(null), isFalse);
    expect(ready(403), isFalse);
    expect(ready(200, blocked: true), isFalse);
    expect(ready(200, title: 'Just a moment...'), isFalse);
    expect(ready(200), isTrue);
  });

  test(
    '140: un solo controllo per origine, anche dopo un errore si può riprovare',
    () async {
      final pending = PendingBrowserChecks<bool>();
      var opened = 0;
      Future<bool> start() async {
        opened++;
        return true;
      }

      final one = pending.run('https://sito.test', start);
      final two = pending.run('https://sito.test', start);
      await Future.wait([
        one,
        two,
        pending.run('https://api.sito.test', start),
      ]);
      expect(opened, 2);
      await expectLater(
        pending.run('https://sito.test', () => throw Exception('errore')),
        throwsException,
      );
      await pending.run('https://sito.test', start);
      expect(opened, 3);
    },
  );

  test('140: il controllo riguarda la vera origine dichiarata senza trasmettere la ricerca', () {
    const api = 'https://api.esempio.test';
    const home = 'https://www.esempio.test';
    final page = declaredApiPage(Uri.parse('$api/videos?q=privato'), api, home);
    expect(page, '$api/videos');
    expect(declaredApiPage(Uri.parse('$api/video/12345'), api, home), '$api/');
    expect(
      declaredApiPage(Uri.parse('$api.altra.test/videos'), api, home),
      isNull,
    );
    expect(declaredApiPage(Uri.parse('$api:1234/videos'), api, home), isNull);
    expect(
      declaredApiPage(Uri.parse('http://api.esempio.test/'), api, home),
      isNull,
    );
    final check = SourceBrowserCheck('Prova')
      ..blocked = true
      ..blockedPage = page;
    final message = check.failure(
      'NEEDS_USER_VERIFICATION $home/',
      home,
      api: api,
    );
    expect(trustedVerificationUrl(message, home, api), page);
    expect(message, isNot(contains('privato')));
    final second = SourceBrowserCheck('Prova', manualRetry: true)
      ..blocked = true
      ..blockedPage = page;
    expect(
      needsUserVerification(second.failure(message, home, api: api)),
      isFalse,
    );
  });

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
        expect(
          await LoggerInterceptor(true).interceptResponse(response: response),
          same(response),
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

    test('145: gli indizi HTML restano riservati alla diagnosi', () {
      final response = http.Response(
        '<html><head><title>Just a moment...</title></head>'
        '<script>window._cf_chl_opt = {};</script></html>',
        403,
        headers: {'server': 'cloudflare'},
      );

      expect(isCloudflare(response), isFalse);
      expect(looksLikeInterstitial(response), isTrue);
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
