/// On-device translation, mocked in tests.
abstract class TranslationEngine {
  Future<String> identifyLanguage(String text);

  Future<bool> isModelDownloaded(String bcpCode);

  Future<void> downloadModel(String bcpCode);

  Future<void> deleteModel(String bcpCode);

  Future<String> translate({
    required String text,
    required String source,
    required String target,
  });
}
