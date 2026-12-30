import 'dart:async';

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:mangayomi/modules/manga/detail/forum/translation_download.dart';
import 'package:mangayomi/modules/more/settings/translation/translation_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/translation/translation_engine.dart';
import 'package:mangayomi/services/translation/translation_pack_manager.dart';
import 'package:mangayomi/services/translation/translation_pack_sizes.dart';
import 'package:mangayomi/services/translation/translation_prefs_store.dart';

class _FakeEngine implements TranslationEngine {
  final downloaded = <String>{};
  final downloads = <String>[];
  Completer<void>? gate;
  bool failOnce = false;

  @override
  Future<String> identifyLanguage(String text) async =>
      text.contains('hello') ? 'en' : 'und';

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      downloaded.contains(bcpCode);

  @override
  Future<void> downloadModel(String bcpCode) async {
    downloads.add(bcpCode);
    if (gate != null) await gate!.future;
    if (failOnce) {
      failOnce = false;
      throw StateError('Trasferimento interrotto');
    }
    downloaded.add(bcpCode);
  }

  @override
  Future<void> deleteModel(String bcpCode) async {
    downloaded.remove(bcpCode);
  }

  @override
  Future<String> translate({
    required String text,
    required String source,
    required String target,
  }) async => '[$target] $text';
}

class _Prefs extends TranslationPrefsStore {
  @override
  Future<void> load() async {}
}

Widget _app(Widget child) => MaterialApp(
  theme: buildShioriTheme(
    brightness: Brightness.light,
    colors: FlexColor.schemesList[2].light,
    tintSurfaces: false,
    blendLevel: 10,
    density: ShioriDensity.phone,
  ),
  home: child,
);

void main() {
  test(
    'Due richieste alla stessa lingua e riavvio: un solo download',
    () async {
      final engine = _FakeEngine()..gate = Completer<void>();
      engine.downloaded.add('en');
      final manager = TranslationPackManager(engine: engine);
      final downloads = List.generate(
        2,
        (_) => manager.ensurePacks(source: 'en', target: 'it'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(manager.isDownloading('it'), true);
      expect(engine.downloads, ['it']);
      engine.gate!.complete();
      await Future.wait(downloads);
      expect(manager.activeDownloads, isEmpty);
      final restarted = TranslationPackManager(engine: engine);
      expect(await restarted.missingPacks(['en', 'it']), isEmpty);
      await restarted.ensurePacks(source: 'en', target: 'it');
      expect(engine.downloads, ['it']);
    },
  );

  testWidgets(
    'Chiudi non interrompe il download e non chiude la schermata sottostante',
    (tester) async {
      final engine = _FakeEngine()..gate = Completer<void>();
      final manager = TranslationPackManager(engine: engine, prefs: _Prefs());
      await tester.pumpWidget(_app(TranslationScreen(manager: manager)));
      await tester.pumpAndSettle();
      expect(find.text('Scarica una lingua'), findsOneWidget);
      final context = tester.element(find.byType(TranslationScreen));
      final waiting = downloadTranslationPacks(context, [
        'it',
      ], manager: manager);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(
        find.textContaining('Pacchetti completati: 0 di 1'),
        findsOneWidget,
      );
      await tester.tap(find.text('Chiudi'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(await waiting, isFalse);
      engine.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Traduzione'), findsOneWidget);
      expect(find.text('Download completato: Italiano.'), findsOneWidget);
      expect(find.text('Nessun pacchetto scaricato'), findsNothing);
      expect(engine.downloads, ['it']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Errore visibile, nuovo tentativo e riuso senza seconda conferma',
    (tester) async {
      final engine = _FakeEngine()..failOnce = true;
      engine.downloaded.add('en');
      final manager = TranslationPackManager(engine: engine, prefs: _Prefs());
      await tester.pumpWidget(_app(const Scaffold(body: Text('Pagina'))));
      final context = tester.element(find.text('Pagina'));
      final waiting = downloadTranslationPacks(context, [
        'it',
      ], manager: manager);
      await tester.pumpAndSettle();
      expect(find.text('Download non riuscito'), findsOneWidget);
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(await waiting, isTrue);
      expect(
        await ensureTranslationPacks(
          context,
          source: 'en',
          target: 'it',
          manager: manager,
        ),
        isTrue,
      );
      expect(engine.downloads, ['it', 'it']);
      expect(find.text('Scarica i pacchetti lingua'), findsNothing);
    },
  );
  test('downloads missing packs, lists sizes, and deletes them', () async {
    final engine = _FakeEngine();
    final prefsFile = File(
      '${Directory.systemTemp.path}/translation_prefs_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    final prefs = TranslationPrefsStore(file: prefsFile);
    await prefs.load();
    expect(prefs.targetLanguage, 'it');

    final manager = TranslationPackManager(engine: engine, prefs: prefs);
    final progress = <double>[];
    await manager.ensurePacks(
      source: 'en',
      target: 'it',
      onProgress: (value, _) => progress.add(value),
    );
    expect(engine.downloads, ['en', 'it']);
    expect(progress.last, 1);

    final packs = await manager.downloadedPacks();
    expect(packs.map((p) => p.code), containsAll(['en', 'it']));
    expect(packs.first.bytes, translationPackBytes('en'));
    expect(formatPackSize(packs.first.bytes), contains('MB'));

    final translated = await manager.translateText('hello world');
    expect(translated, '[it] hello world');

    await manager.deletePack('en');
    expect(await manager.isReady('en'), isFalse);
    if (await prefsFile.exists()) await prefsFile.delete();
  });
}
