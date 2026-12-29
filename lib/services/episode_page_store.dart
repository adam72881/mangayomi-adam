import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Saved episode-page cursor for one library entry.
class EpisodePageState {
  const EpisodePageState({
    required this.page,
    required this.hasNext,
    this.cursor,
    this.partial = false,
    this.pagesDone,
    this.pagesTotal,
    this.failed = false,
  });

  final int page;
  final String? cursor;
  final bool hasNext;
  final bool partial;
  final int? pagesDone;
  final int? pagesTotal;
  final bool failed;

  Map<String, dynamic> toJson() => {
    'page': page,
    'cursor': cursor,
    'hasNext': hasNext,
    'partial': partial,
    'pagesDone': pagesDone,
    'pagesTotal': pagesTotal,
    'failed': failed,
  };

  factory EpisodePageState.fromJson(Map<String, dynamic> json) {
    return EpisodePageState(
      page: (json['page'] as num?)?.toInt() ?? 1,
      cursor: json['cursor']?.toString(),
      hasNext: json['hasNext'] == true,
      partial: json['partial'] == true,
      pagesDone: (json['pagesDone'] as num?)?.toInt(),
      pagesTotal: (json['pagesTotal'] as num?)?.toInt(),
      failed: json['failed'] == true,
    );
  }
}

/// Persists episode cursors so "Continua caricamento" survives a restart.
class EpisodePageStore {
  EpisodePageStore({this.file});

  File? file;
  final Map<int, EpisodePageState> memory = {};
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
        if (id == null || value is! Map) return;
        memory[id] = EpisodePageState.fromJson(Map<String, dynamic>.from(value));
      });
    } catch (_) {}
  }

  EpisodePageState? get(int mangaId) => memory[mangaId];

  Future<void> put(int mangaId, EpisodePageState state) async {
    memory[mangaId] = state;
    await _flush();
  }

  Future<void> _flush() async {
    try {
      final target = file ?? await _defaultFile();
      file = target;
      await target.parent.create(recursive: true);
      await target.writeAsString(
        jsonEncode({
          for (final entry in memory.entries) '${entry.key}': entry.value.toJson(),
        }),
      );
    } catch (_) {}
  }

  Future<File> _defaultFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/episode_page_cursors.json');
  }
}

final episodePageStore = EpisodePageStore();
