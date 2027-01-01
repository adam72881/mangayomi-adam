// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:convert';

import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';

import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as io;
import 'package:http/testing.dart';
import 'package:mangayomi/services/http/rhttp/rhttp.dart' as native;
import 'package:mangayomi/src/rust/api/rhttp/client.dart' as bridge;
import 'package:mangayomi/src/rust/frb_generated.dart' show RustLib, RustLibApi;

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/cloudflare_challenge.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getApplicationCachePath() async => path;
}

// Solo la registrazione FFI è simulata; vengono usati il selettore del
// client e la conversione delle opzioni vere, senza rete né sessioni.
class _Handle implements bridge.RequestClient {
  @override
  bool isDisposed = false;

  @override
  void dispose() {
    isDisposed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bridge implements RustLibApi {
  bridge.ClientSettings? last;

  @override
  bridge.RequestClient crateApiRhttpHttpRegisterClientSync({
    required bridge.ClientSettings settings,
  }) {
    last = settings;
    return _Handle();
  }

  @override
  Future<void> crateApiRhttpHttpCancelRunningRequests({
    required bridge.RequestClient client,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<List<bool>> _transportInWorker() async {
  final before = MClient.httpClient(dedicated: true);
  final uninitialized = before is io.IOClient;
  before.close();
  final api = _Bridge();
  RustLib.initMock(api: api);
  final one = MClient.prepareSourceNetwork();
  final two = MClient.prepareSourceNetwork();
  await Future.wait([one, two]);
  final options = {'followRedirects': true, 'maxRedirects': 4};
  final active = MClient.httpClient(
    dedicated: true,
    reqcopyWith: sourceTransportOptions(options),
  );
  final explicitDart = MClient.httpClient(
    dedicated: true,
    reqcopyWith: sourceTransportOptions({'useDartHttpClient': true}),
  );
  final result = [
    uninitialized,
    identical(one, two),
    active is native.RhttpCompatibleClient,
    api.last?.tlsSettings?.verifyCertificates == true,
    api.last?.redirectSettings == const bridge.RedirectSettings.noRedirect(),
    options['followRedirects'] == true,
    explicitDart is io.IOClient,
  ];
  explicitDart.close();
  active.close();
  return result;
}

void main() {
  test('143: ogni worker sceglie il client nativo solo se il ponte locale è pronto', () async {
    final before = RustLib.instance.initialized;
    for (var i = 0; i < 2; i++) {
      final flags = await Isolate.run(_transportInWorker);
      expect(flags, everyElement(isTrue), reason: flags.toString());
    }
    expect(RustLib.instance.initialized, before);
  });

  test('143: una sola richiesta per salto e nessuna credenziale tra origini diverse', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (requests.length == 1) {
        return http.Response('', 302, headers: {'location': '/seconda'});
      }
      if (requests.length == 2) {
        return http.Response(
          '',
          302,
          headers: {'location': 'https://esempio.test/ultima'},
        );
      }
      return http.Response('Negato', 403);
    });
    addTearDown(client.close);
    final result = await followRedirectsCapturingCookies(
      client: client,
      method: 'GET',
      url: 'https://origine.test/prima',
      headers: const {
        'Cookie': 'prova=non-inviare',
        'Authorization': 'esempio',
        'Accept': 'text/html',
      },
      body: null,
      timeout: const Duration(seconds: 3),
      followRedirects: true,
      maxRedirects: 4,
    );
    expect(result.statusCode, 403);
    expect(requests.map((r) => r.url.path), ['/prima', '/seconda', '/ultima']);
    expect(requests.every((r) => !r.followRedirects), isTrue);
    expect(requests[1].headers['Cookie'], 'prova=non-inviare');
    expect(requests.last.headers['Cookie'], isNull);
    expect(requests.last.headers['Authorization'], isNull);
    expect(requests.last.headers['Accept'], 'text/html');
  });

  Future<void> preparaArchivio() async {
    final directory = await Directory.systemTemp.createTemp('js-cancel-');
    addTearDown(() => directory.delete(recursive: true));
    final previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    addTearDown(() => PathProviderPlatform.instance = previousPaths);
    await Isar.initializeIsarCore(download: true);
    final db = await Isar.open(
      [SettingsSchema, SourceSchema],
      directory: directory.path,
      name: 'js_cancel',
    );
    app.isar = db;
    db.writeTxnSync(() => db.settings.putSync(Settings()));
    addTearDown(() => db.close(deleteFromDisk: true));
  }

  test(
    '140: una risposta definitiva per la copertina non raddoppia le richieste',
    () async {
      await preparaArchivio();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var calls = 0;
      server.listen((request) async {
        calls++;
        await request.drain<void>();
        request.response.statusCode = int.parse(request.uri.pathSegments.first);
        await request.response.close();
      });
      for (final status in [403, 404, 410, 429]) {
        final url = 'http://127.0.0.1:${server.port}/$status';
        final provider = CustomExtendedNetworkImageProvider(
          url,
          timeLimit: const Duration(seconds: 4),
          refreshCover: true,
          cache: false,
        );
        expect(await provider.getNetworkImageData(), isNull);
        expect(lastImageStatus[url], status);
      }
      expect(calls, 4);
    },
  );

  test(
    '140: copertina scaduta subito visibile e un solo aggiornamento su disco',
    () async {
      await preparaArchivio();
      final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEklEQVR4nGNUrupgYGBgYgADAA2BASmGH5GHAAAAAElFTkSuQmCC',
      );
      final stale = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAE0lEQVR4nGOcuHUPAwMDEwMYAAAYFwIGQ0JFggAAAABJRU5ErkJggg==',
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final started = Completer<void>();
      final answer = Completer<void>();
      var calls = 0;
      server.listen((request) async {
        calls++;
        await request.drain<void>();
        if (calls > 1) {
          request.response.statusCode = 403;
        } else {
          if (!started.isCompleted) started.complete();
          await answer.future;
          request.response.headers.contentType = ContentType('image', 'png');
          request.response.add(pixel);
        }
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/copertina';
      final provider = CustomExtendedNetworkImageProvider(
        url,
        cacheKey: 'copertina_test',
        cacheMaxAge: const Duration(days: 7),
        timeLimit: const Duration(seconds: 4),
        refreshCover: true,
      );
      final dir = await StorageProvider().createCacheDirectory(null);
      final cache = File('${dir.path}/copertina_test');
      final old = DateTime.now().subtract(const Duration(days: 8));
      await cache.writeAsBytes(stale);
      await cache.setLastModified(old);
      expect(
        await provider.getNetworkImageData().timeout(
          const Duration(seconds: 1),
        ),
        stale,
      );
      await started.future.timeout(const Duration(seconds: 6));
      expect(
        await provider.getNetworkImageData().timeout(
          const Duration(seconds: 1),
        ),
        stale,
      );
      expect(calls, 1);
      answer.complete();
      for (var i = 0; i < 80; i++) {
        if ((await cache.lastModified()).isAfter(
          old.add(const Duration(days: 7)),
        )) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(
        (await cache.lastModified()).isAfter(old.add(const Duration(days: 7))),
        isTrue,
      );
      expect(await cache.readAsBytes(), pixel);
      expect(calls, 1);
      final other = CustomExtendedNetworkImageProvider(
        '$url/assente',
        cacheKey: 'copertina_assente',
        cacheMaxAge: const Duration(days: 7),
        refreshCover: true,
        timeLimit: const Duration(seconds: 4),
      );
      final fallback = File('${dir.path}/copertina_assente');
      await fallback.writeAsBytes(pixel);
      await fallback.setLastModified(old);
      expect(await other.getNetworkImageData(), pixel);
      for (var i = 0; i < 80 && lastImageStatus[other.url] == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(lastImageStatus[other.url], 403);
      expect(await fallback.readAsBytes(), pixel);
      expect(calls, 2);
    },
  );

  test('140: dopo la verifica rilegge una volta lo stesso indirizzo con send in streaming', () async {
    await preparaArchivio();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final calls = <String>[];
    var reviewed = 0;
    server.listen((request) async {
      await request.drain<void>();
      calls.add('${request.method} ${request.uri}');
      if (calls.length == 2) {
        request.response.headers.contentType = ContentType.json;
        request.response.write('[]');
      } else {
        request.response.headers.contentType = ContentType.html;
        request.response.write('<title>Just a moment</title>_cf_chl_opt');
      }
      await request.response.close();
    });
    final client = MClient.init(
      reqcopyWith: {'useDartHttpClient': true},
      showCloudFlareError: false,
      dedicated: true,
    );
    addTearDown(client.close);
    final url = 'http://127.0.0.1:${server.port}/lista?page=2';
    Future<String> read({String method = 'GET', bool manual = false}) =>
        SourceBrowserCheck('Prova', manualRetry: manual).run(() async {
          final response = await followRedirectsCapturingCookies(
            client: client,
            method: method,
            url: url,
            headers: null,
            body: null,
            timeout: const Duration(seconds: 4),
            followRedirects: true,
            maxRedirects: 0,
            browserReview: (response) async {
              reviewed++;
              return true;
            },
          );
          return response.body;
        });
    expect(await read(), '[]');
    expect(calls, ['GET /lista?page=2', 'GET /lista?page=2']);
    expect(reviewed, 1);
    await expectLater(read(), throwsA(isA<CloudflareChallengeException>()));
    expect(calls.length, 4);
    expect(reviewed, 2);
    await expectLater(
      read(manual: true),
      throwsA(isA<CloudflareChallengeException>()),
    );
    await expectLater(
      read(method: 'POST'),
      throwsA(isA<CloudflareChallengeException>()),
    );
    expect(calls.length, 6);
    expect(reviewed, 2);
  });

  test('139: il bridge QuickJS non consegna il controllo HTTP 200 come dati e non lo ripete in ciclo', () async {
    await preparaArchivio();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var richieste = 0;
    server.listen((request) async {
      richieste++;
      if (richieste == 1) {
        request.response.headers.set('cf-mitigated', 'challenge');
        request.response.write('Pagina di verifica');
      } else {
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"lista":[]}');
      }
      await request.response.close();
    });
    final url = 'http://${server.address.address}:${server.port}/prova';
    Future<String> leggi(SourceBrowserCheck check) => check.run(() async {
      final runtime = getJavascriptRuntime();
      try {
        JsHttpClient(runtime).init();
        final risultato = await runtime.evaluateAsync('''
          (async () => {
            try {
              const client = new Client({useDartHttpClient: true});
              const pagina = await client.get("$url", {}, 5000);
              return pagina.body;
            } catch (errore) {
              return String(errore);
            }
          })()
        ''');
        return (await runtime.handlePromise(risultato)).stringResult;
      } finally {
        runtime.markDead();
        cancelAllExtensionHttp();
        runtime.dispose();
      }
    });
    final primo = SourceBrowserCheck('Prova');
    expect(await leggi(primo), contains('Cloudflare'));
    expect(primo.blocked, isTrue);
    expect(richieste, 1);
    final nuovo = SourceBrowserCheck('Prova', manualRetry: true);
    expect(await leggi(nuovo), '{"lista":[]}');
    expect(nuovo.blocked, isFalse);
    expect(richieste, 2);
  });

  test('139: annullare un runtime ferma anche una GET senza requestId in attesa del retry', () async {
    final current = ExtensionHttpLifetime();
    final wait = current.run(() async {
      expect(extensionHttpCancelled(null), isFalse);
      await ExtensionHttpLifetime.pause(const Duration(seconds: 30));
      fail('Un nuovo tentativo non deve partire');
    });
    current.cancel();
    await expectLater(
      wait.timeout(const Duration(seconds: 2)),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'motivo',
          contains('annullata'),
        ),
      ),
    );
    await ExtensionHttpLifetime().run(
      () async => expect(extensionHttpCancelled(null), isFalse),
    );
  });

  test(
    'cancelling an in-flight JS HTTP call lets the next call succeed',
    () async {
      await preparaArchivio();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var hits = 0;
      final firstHit = Completer<void>();
      server.listen((request) async {
        hits++;
        if (hits == 1 && !firstHit.isCompleted) firstHit.complete();
        if (hits == 1) {
          await Future<void>.delayed(const Duration(seconds: 30));
        }
        request.response.write('ok');
        await request.response.close();
      });
      final url = 'http://${server.address.address}:${server.port}/';

      final runtime = getJavascriptRuntime();
      JsHttpClient(runtime).init();
      final hanging = runtime.evaluateAsync('''
      (async () => {
        const client = new Client({"useDartHttpClient": true});
        const res = await client.get("$url", {}, 30000);
        return String(res.statusCode);
      })()
    ''');
      await firstHit.future.timeout(const Duration(seconds: 5));
      runtime.markDead();
      cancelAllExtensionHttp();
      runtime.dispose();
      await hanging.then((_) {}, onError: (_) {});

      final next = getJavascriptRuntime();
      addTearDown(next.dispose);
      JsHttpClient(next).init();
      final evaluated = await next.evaluateAsync('''
      (async () => {
        const client = new Client({"useDartHttpClient": true});
        const res = await client.get("$url", {}, 5000);
        return String(res.statusCode);
      })()
    ''');
      final result = await next.handlePromise(evaluated);
      expect(result.isError, isFalse, reason: result.stringResult);
      expect(result.stringResult, '200');
    },
  );
}
