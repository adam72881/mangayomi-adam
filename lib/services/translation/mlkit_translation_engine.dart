import 'dart:io';

import 'package:google_mlkit_language_id/google_mlkit_language_id.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'package:mangayomi/services/translation/translation_engine.dart';
import 'package:mangayomi/services/translation/translation_pack_manager.dart';

/// Google ML Kit on-device translation. iOS and Android only.
class MlKitTranslationEngine implements TranslationEngine {
  MlKitTranslationEngine();

  final _models = OnDeviceTranslatorModelManager();

  TranslateLanguage _language(String code) {
    return TranslateLanguage.values.firstWhere(
      (language) => language.bcpCode == code,
      orElse: () => TranslateLanguage.english,
    );
  }

  @override
  Future<String> identifyLanguage(String text) async {
    if (!Platform.isIOS && !Platform.isAndroid) return 'und';
    final identifier = LanguageIdentifier(confidenceThreshold: 0.5);
    try {
      return await identifier.identifyLanguage(text);
    } finally {
      await identifier.close();
    }
  }

  @override
  Future<bool> isModelDownloaded(String bcpCode) {
    return _models.isModelDownloaded(bcpCode);
  }

  @override
  Future<void> downloadModel(String bcpCode) async {
    final ok = await _models.downloadModel(bcpCode, isWifiRequired: false);
    if (!ok) {
      throw StateError('Download del pacchetto $bcpCode non riuscito');
    }
  }

  @override
  Future<void> deleteModel(String bcpCode) async {
    await _models.deleteModel(bcpCode);
  }

  @override
  Future<String> translate({
    required String text,
    required String source,
    required String target,
  }) async {
    final translator = OnDeviceTranslator(
      sourceLanguage: _language(source),
      targetLanguage: _language(target),
    );
    try {
      return await translator.translateText(text);
    } finally {
      await translator.close();
    }
  }
}

TranslationEngine createTranslationEngine() {
  if (Platform.isIOS || Platform.isAndroid) {
    return MlKitTranslationEngine();
  }
  return _UnavailableTranslationEngine();
}

class _UnavailableTranslationEngine implements TranslationEngine {
  @override
  Future<String> identifyLanguage(String text) async => 'und';

  @override
  Future<bool> isModelDownloaded(String bcpCode) async => false;

  @override
  Future<void> downloadModel(String bcpCode) async {
    throw UnsupportedError('La traduzione sul dispositivo richiede iOS.');
  }

  @override
  Future<void> deleteModel(String bcpCode) async {}

  @override
  Future<String> translate({
    required String text,
    required String source,
    required String target,
  }) async {
    throw UnsupportedError('La traduzione sul dispositivo richiede iOS.');
  }
}

TranslationPackManager? _manager;

TranslationPackManager translationPackManager() {
  return _manager ??= TranslationPackManager(engine: createTranslationEngine());
}
