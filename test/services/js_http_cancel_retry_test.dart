// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/main.dart' as app;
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
  test('cancelling an in-flight JS HTTP call lets the next call succeed', () async {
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
  });
}
