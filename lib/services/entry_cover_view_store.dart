import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Per-entry episode list mode. Missing or false means the plain list.
class EntryCoverViewStore {
  EntryCoverViewStore({this.file});

  File? file;
  final Map<int, bool> memory = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final target = file ?? await _defaultFile();
      file = target;
      if (!await target.exists()) return;
      final decoded = jsonDecode(await target.readAsString());
      if (decoded is! Map) return;
      decoded.forEach((key, value) {
        final id = int.tryParse('$key');
        if (id == null) return;
        memory[id] = value == true;
      });
    } catch (_) {}
  }

  /// Default is the list. A missing entry is not Copertine.
  bool coverView(int mangaId) => memory[mangaId] == true;

  Future<void> setCoverView(int mangaId, bool coverView) async {
    if (coverView) {
      memory[mangaId] = true;
    } else {
      memory.remove(mangaId);
    }
    await _flush();
  }

  Future<void> _flush() async {
    try {
      final target = file ?? await _defaultFile();
      file = target;
      await target.parent.create(recursive: true);
      await target.writeAsString(
        jsonEncode({
          for (final entry in memory.entries)
            if (entry.value) '${entry.key}': true,
        }),
      );
    } catch (_) {}
  }

  Future<File> _defaultFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/entry_cover_view.json');
  }
}

final entryCoverViewStore = EntryCoverViewStore();
