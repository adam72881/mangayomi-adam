import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/http/cloudflare_challenge.dart';
import 'package:mangayomi/services/http/cookie_domain.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/isolate_cancel.dart';
import 'package:mangayomi/services/js_bridge_error.dart';
import 'package:mangayomi/services/missing_cover_fetcher.dart';
import 'package:mangayomi/services/source_call_timeout.dart';

void main() {
  group('BUG 1 auto-cover and isolate pool', () {
    test('source-call timeout matches the documented HTTP maximum', () {
      expect(sourceCallTimeout, const Duration(seconds: 120));
      expect(sourceCallHostTimeout.inSeconds, greaterThan(55));
      expect(
        sourceCallHostTimeout.inSeconds,
        greaterThan(sourceCallTimeout.inSeconds),
      );
    });

    test(
      'background cover fills stay at two and never jump the user queue',
      () async {
        final scheduler = IsolatePoolScheduler(poolSize: 4, backgroundLimit: 2);
        await scheduler.acquire(IsolateCallPriority.background);
        await scheduler.acquire(IsolateCallPriority.background);
        await scheduler.acquire(IsolateCallPriority.user);
        await scheduler.acquire(IsolateCallPriority.user);
        expect(scheduler.backgroundBusy, 2);
        expect(scheduler.busy, 4);

        var userStarted = false;
        var backgroundStarted = false;
        final user = scheduler.acquire(IsolateCallPriority.user).then((_) {
          userStarted = true;
        });
        final blockedBackground = scheduler
            .acquire(IsolateCallPriority.background)
            .then((_) {
              backgroundStarted = true;
            });
        await Future<void>.delayed(Duration.zero);
        expect(userStarted, isFalse);
        expect(backgroundStarted, isFalse);

        scheduler.release(IsolateCallPriority.background);
        await user;
        expect(userStarted, isTrue);
        expect(backgroundStarted, isFalse);
        expect(scheduler.userWaiting, 0);

        scheduler.release(IsolateCallPriority.user);
        scheduler.release(IsolateCallPriority.user);
        scheduler.release(IsolateCallPriority.background);
        await blockedBackground;
        expect(backgroundStarted, isTrue);
        scheduler.release(IsolateCallPriority.background);
      },
    );

    test(
      'cancelling a waiting call frees the waiter without a restart',
      () async {
        final scheduler = IsolatePoolScheduler(poolSize: 1, backgroundLimit: 1);
        await scheduler.acquire(IsolateCallPriority.user);
        final token = IsolateCancelToken();
        final waiting = scheduler.acquire(
          IsolateCallPriority.user,
          cancelToken: token,
        );
        token.cancel();
        await expectLater(waiting, throwsA(isA<IsolateCallCancelled>()));
        expect(scheduler.userWaiting, 0);
        scheduler.release(IsolateCallPriority.user);
        await scheduler.acquire(IsolateCallPriority.user);
        scheduler.release(IsolateCallPriority.user);
      },
    );

    test(
      'missing covers cache hits and misses and stop after cancel',
      () async {
        var loads = 0;
        final started = Completer<void>();
        final release = Completer<void>();
        final fetcher = MissingCoverFetcher(
          maxConcurrent: 2,
          loadCover: (source, link, token) async {
            loads++;
            if (!started.isCompleted) started.complete();
            await release.future;
            if (token.isCancelled) return null;
            if (link == '/empty') return '';
            return 'https://cdn.example$link.jpg';
          },
        );
        final source = Source()
          ..id = 9
          ..name = 'Gofile';
        final seen = <String>[];

        fetcher.coverFor(
          source,
          MManga(name: 'A', link: '/a'),
          onCover: (_, url) => seen.add(url),
        );
        fetcher.coverFor(
          source,
          MManga(name: 'B', link: '/b'),
          onCover: (_, url) => seen.add(url),
        );
        fetcher.coverFor(
          source,
          MManga(name: 'C', link: '/c'),
          onCover: (_, url) => seen.add(url),
        );
        await started.future;
        expect(loads, 2);

        fetcher.cancelPending();
        release.complete();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(seen, isEmpty);

        final missFetcher = MissingCoverFetcher(
          loadCover: (source, link, token) async {
            loads++;
            return '';
          },
        );
        loads = 0;
        missFetcher.coverFor(
          source,
          MManga(name: 'Empty', link: '/empty'),
          onCover: (_, _) {},
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(loads, 1);
        expect(missFetcher.missed(source, '/empty'), isTrue);
        missFetcher.coverFor(
          source,
          MManga(name: 'Empty', link: '/empty'),
          onCover: (_, _) {},
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(loads, 1);
      },
    );
  });

  group('BUG 2 JS bridge errors', () {
    test('Cloudflare failures become objects with message and status', () {
      final error = CloudflareChallengeException(
        'LiveCamRips did not pass the Cloudflare browser check (HTTP 403).',
        statusCode: 403,
        url: 'https://livecamrips.example/popular',
      );
      final mapped = jsBridgeErrorMap(error);
      expect(mapped['message'], contains('Cloudflare'));
      expect(mapped['statusCode'], 403);
      expect(mapped['status'], 403);
      expect(mapped['response'], {'statusCode': 403, 'status': 403});
      expect(mapped, isNot(isA<String>()));
    });

    test('a bare Dart string is never the bridge payload', () {
      final mapped = jsBridgeErrorMap(
        'LiveCamRips did not pass the Cloudflare browser check (HTTP 403).',
      );
      expect(mapped['message'], contains('HTTP 403'));
      expect(mapped['statusCode'], 403);
    });

    test(
      '145: il client riceve lo stato 403 e il solo segnale pubblico',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((request) async {
          request.response.statusCode = 403;
          request.response.headers.set('cf-mitigated', 'challenge');
          request.response.headers.set('X-Dato-Privato', 'solo-nel-test');
          request.response.write('<html>challenge</html>');
          await request.response.close();
        });
        final url = 'http://${server.address.address}:${server.port}/popular';
        final runtime = getJavascriptRuntime();
        addTearDown(runtime.dispose);
        JsHttpClient(runtime).init();
        final evaluated = await runtime.evaluateAsync('''
        (async () => {
          const client = new Client({"useDartHttpClient": true});
          const result = await client.get("$url?dato=riservato", {});
          return JSON.stringify(result);
        })()
      ''');
        final result = await runtime.handlePromise(evaluated);
        expect(result.isError, isFalse, reason: result.stringResult);
        final payload = jsonDecode(result.stringResult) as Map<String, dynamic>;
        expect(payload['statusCode'], 403);
        expect(payload['headers'], {'cf-mitigated': 'challenge'});
        expect(payload['body'], isEmpty);
        expect(payload['request']['headers'], isNull);
        expect(payload['request']['url'], isNull);
        expect(result.stringResult, isNot(contains('solo-nel-test')));
        expect(result.stringResult, isNot(contains('riservato')));
      },
    );
  });

  group('BUG 3 Cloudflare unlock sharing', () {
    test('detects cf-mitigated challenge headers used by XChina', () {
      final response = http.Response(
        '<html>challenge</html>',
        403,
        headers: {'cf-mitigated': 'challenge'},
        request: http.Request(
          'GET',
          Uri.parse('https://xchina.co/video-category/cn?sort=read'),
        ),
      );
      expect(isCloudflare(response), isTrue);
    });

    test('detects a DDoS-Guard interstitial', () {
      final response = http.Response(
        '<html>ddos-guard</html>',
        403,
        headers: {'server': 'ddos-guard'},
      );
      expect(isCloudflare(response), isFalse);
      expect(looksLikeInterstitial(response), isTrue);
    });

    test('solves Iwara API challenges on the site origin', () {
      expect(
        cloudflareSolveUrl(
          'https://api.iwara.tv/videos?sort=trending&rating=all&page=0&limit=32',
          sourceBaseUrl: 'https://www.iwara.tv',
        ),
        'https://www.iwara.tv/',
      );
      expect(
        cloudflareSolveUrl('https://api.iwara.tv/search?query=a'),
        'https://www.iwara.tv/',
      );
      expect(
        cloudflareSolveUrl('https://xchina.co/videos/new'),
        'https://xchina.co/videos/new',
      );
    });

    test('shares clearance cookies across Iwara subdomains', () {
      expect(hostsShareClearance('api.iwara.tv', 'www.iwara.tv'), isTrue);
      expect(hostsShareClearance('api.iwara.tv', 'iwara.tv'), isTrue);
      expect(registrableDomain('api.iwara.tv'), 'iwara.tv');
      expect(hostsShareClearance('api.iwara.tv', 'xchina.co'), isFalse);

      final cookies = MClient.getCookiesPref(
        'https://api.iwara.tv/videos',
        cookiesList: [
          MCookie()
            ..host = 'iwara.tv'
            ..cookie = 'cf_clearance=token',
        ],
      );
      expect(cookies['cookie'], contains('cf_clearance=token'));
    });

    test('145: la notifica lascia intatta la risposta nativa', () async {
      final interceptor = LoggerInterceptor(true, sourceName: 'XChina');
      final response = http.Response(
        '<html>challenge</html>',
        403,
        headers: {'cf-mitigated': 'challenge'},
        request: http.Request('GET', Uri.parse('https://xchina.co/videos/new')),
      );
      expect(
        await interceptor.interceptResponse(response: response),
        same(response),
      );
    });
  });
}
