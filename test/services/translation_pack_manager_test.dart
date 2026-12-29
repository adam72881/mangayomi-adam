import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/translation/translation_engine.dart';
import 'package:mangayomi/services/translation/translation_pack_manager.dart';
import 'package:mangayomi/services/translation/translation_pack_sizes.dart';
import 'package:mangayomi/services/translation/translation_prefs_store.dart';

class _FakeEngine implements TranslationEngine {
  final downloaded = <String>{};
  final downloads = <String>[];

  @override
  Future<String> identifyLanguage(String text) async =>
      text.contains('hello') ? 'en' : 'und';

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      downloaded.contains(bcpCode);

  @override
  Future<void> downloadModel(String bcpCode) async {
    downloads.add(bcpCode);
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

void main() {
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
