// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/services/http/m_client.dart';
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
}

void main() {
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
