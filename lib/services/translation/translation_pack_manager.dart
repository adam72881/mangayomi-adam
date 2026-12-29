import 'package:mangayomi/services/translation/translation_engine.dart';
import 'package:mangayomi/services/translation/translation_pack_sizes.dart';
import 'package:mangayomi/services/translation/translation_prefs_store.dart';

class TranslationPack {
  const TranslationPack({
    required this.code,
    required this.name,
    required this.bytes,
    required this.downloaded,
  });

  final String code;
  final String name;
  final int bytes;
  final bool downloaded;
}

/// Downloads, lists, and deletes on-device language packs.
class TranslationPackManager {
  TranslationPackManager({required this.engine, TranslationPrefsStore? prefs})
    : prefs = prefs ?? translationPrefsStore;

  final TranslationEngine engine;
  final TranslationPrefsStore prefs;

  Future<List<TranslationPack>> downloadedPacks() async {
    final packs = <TranslationPack>[];
    for (final language in translationLanguages) {
      final downloaded = await engine.isModelDownloaded(language.$1);
      if (!downloaded) continue;
      packs.add(
        TranslationPack(
          code: language.$1,
          name: language.$2,
          bytes: translationPackBytes(language.$1),
          downloaded: true,
        ),
      );
    }
    return packs;
  }

  Future<bool> isReady(String code) => engine.isModelDownloaded(code);

  /// Ensures [source] and [target] packs are on the device.
  ///
  /// [onProgress] receives 0..1. ML Kit does not report byte progress, so
  /// the value steps as each pack finishes.
  Future<void> ensurePacks({
    required String source,
    required String target,
    void Function(double progress, String code)? onProgress,
  }) async {
    final needed = <String>{
      if (source.isNotEmpty && source != 'und') source,
      target,
    }.toList();
    for (var i = 0; i < needed.length; i++) {
      final code = needed[i];
      onProgress?.call(i / needed.length, code);
      if (!await engine.isModelDownloaded(code)) {
        await engine.downloadModel(code);
      }
      onProgress?.call((i + 1) / needed.length, code);
    }
  }

  Future<void> deletePack(String code) => engine.deleteModel(code);

  Future<String> translateText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return text;
    await prefs.load();
    final target = prefs.targetLanguage;
    var source = await engine.identifyLanguage(trimmed);
    if (source.isEmpty || source == 'und') source = 'en';
    if (source == target) return text;
    await ensurePacks(source: source, target: target);
    return engine.translate(text: trimmed, source: source, target: target);
  }
}
