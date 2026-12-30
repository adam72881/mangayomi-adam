import 'package:flutter/foundation.dart';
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

/// Stato condiviso tra le impostazioni e la discussione. La fonte di verità
/// resta ML Kit: non salviamo su disco un secondo elenco di lingue.
class TranslationPackManager extends ChangeNotifier {
  TranslationPackManager({required this.engine, TranslationPrefsStore? prefs})
    : prefs = prefs ?? translationPrefsStore;

  final TranslationEngine engine;
  final TranslationPrefsStore prefs;
  final _inFlight = <String, Future<void>>{};
  bool isDownloading(String code) => _inFlight.containsKey(code);
  Iterable<String> get activeDownloads => _inFlight.keys;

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

  Future<List<String>> missingPacks(Iterable<String> codes) async {
    final missing = <String>[];
    for (final code in codes.toSet()) {
      if (code.isNotEmpty && code != 'und' && !await isReady(code)) {
        missing.add(code);
      }
    }
    return missing;
  }

  Future<void> _download(String code) {
    final current = _inFlight[code];
    if (current != null) return current;
    final task = _install(code).whenComplete(() {
      _inFlight.remove(code);
      notifyListeners();
    });
    _inFlight[code] = task;
    notifyListeners();
    return task;
  }

  Future<void> _install(String code) async {
    if (await isReady(code)) return;
    await engine.downloadModel(code);
    if (!await isReady(code)) {
      throw StateError('Il pacchetto non risulta installato.');
    }
  }

  /// ML Kit notifica il completamento, non la quantità di byte trasferiti.
  Future<void> installPacks(
    List<String> languages, {
    void Function(int completed, String current)? onProgress,
  }) async {
    final codes = languages.toSet().toList();
    for (var i = 0; i < codes.length; i++) {
      onProgress?.call(i, codes[i]);
      await _download(codes[i]);
      onProgress?.call(i + 1, codes[i]);
    }
  }

  Future<void> ensurePacks({
    required String source,
    required String target,
    void Function(double progress, String code)? onProgress,
  }) async {
    final missing = await missingPacks([source, target]);
    if (missing.isEmpty) {
      onProgress?.call(1, target);
      return;
    }
    await installPacks(
      missing,
      onProgress: (done, code) {
        onProgress?.call(done / missing.length, code);
      },
    );
  }

  Future<void> deletePack(String code) async {
    if (isDownloading(code)) throw StateError('Download ancora in corso.');
    await engine.deleteModel(code);
    notifyListeners();
  }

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
