import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Target language for on-device translation. Default is Italian.
class TranslationPrefsStore {
  TranslationPrefsStore({this.file});

  File? file;
  String targetLanguage = 'it';
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final target = file ?? await _defaultFile();
      file = target;
      if (!await target.exists()) return;
      final decoded = jsonDecode(await target.readAsString());
      if (decoded is Map && decoded['target'] is String) {
        final value = (decoded['target'] as String).trim();
        if (value.isNotEmpty) targetLanguage = value;
      }
    } catch (_) {}
  }

  Future<void> setTargetLanguage(String code) async {
    targetLanguage = code.trim().isEmpty ? 'it' : code.trim();
    await _flush();
  }

  Future<void> _flush() async {
    try {
      final target = file ?? await _defaultFile();
      file = target;
      await target.parent.create(recursive: true);
      await target.writeAsString(jsonEncode({'target': targetLanguage}));
    } catch (_) {}
  }

  Future<File> _defaultFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/translation_prefs.json');
  }
}

final translationPrefsStore = TranslationPrefsStore();
