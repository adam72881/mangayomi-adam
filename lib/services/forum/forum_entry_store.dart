import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Remembers whether an entry declared `hasDiscussion`.
///
/// Opening the entry reads this flag. It does not fetch posts.
class ForumEntryStore {
  ForumEntryStore({this.file});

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

  bool hasDiscussion(int mangaId) => memory[mangaId] == true;

  Future<void> setHasDiscussion(int mangaId, bool value) async {
    if (value) {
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
          for (final entry in memory.entries) '${entry.key}': entry.value,
        }),
      );
    } catch (_) {}
  }

  Future<File> _defaultFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/forum_entries.json');
  }
}

final forumEntryStore = ForumEntryStore();
