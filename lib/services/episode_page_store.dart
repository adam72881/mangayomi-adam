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
    this.autoContinue = false,
    this.nextDelayMs = 1500,
    this.oldestFirst = false,
    this.startedAt = 0,
    this.checkedAt = 0,
    this.inLibrary = false,
    this.sourceId,
    this.link,
  });

  final int page;
  final String? cursor;
  final bool hasNext;
  final bool partial;
  final int? pagesDone;
  final int? pagesTotal;
  final bool failed;
  final bool autoContinue;
  final int nextDelayMs;
  final bool oldestFirst;
  final int startedAt;
  final int checkedAt;
  final bool inLibrary;
  final int? sourceId;
  final String? link;

  bool expired(int now, {bool? favorite}) =>
      autoContinue &&
      !(favorite ?? inLibrary) &&
      (startedAt <= 0 ||
          now < startedAt ||
          now - startedAt >= const Duration(hours: 1).inMilliseconds);

  bool needsCheck(int now) =>
      checkedAt <= 0 ||
      now < checkedAt ||
      now - checkedAt >= const Duration(minutes: 2).inMilliseconds;

  EpisodePageState withLibrary(bool value) =>
      EpisodePageState.fromJson({...toJson(), 'inLibrary': value});

  Map<String, dynamic> toJson() => {
    'page': page,
    'cursor': cursor,
    'hasNext': hasNext,
    'partial': partial,
    'pagesDone': pagesDone,
    'pagesTotal': pagesTotal,
    'failed': failed,
    if (autoContinue) ...{
      'autoContinue': true,
      'nextDelayMs': nextDelayMs,
      'oldestFirst': oldestFirst,
      'startedAt': startedAt,
      'checkedAt': checkedAt,
      'inLibrary': inLibrary,
      'sourceId': sourceId,
      'link': link,
    },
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
      autoContinue: json['autoContinue'] == true,
      nextDelayMs: ((json['nextDelayMs'] as num?)?.toInt() ?? 1500)
          .clamp(0, 60000)
          .toInt(),
      oldestFirst: json['oldestFirst'] == true,
      startedAt: (json['startedAt'] as num?)?.toInt() ?? 0,
      checkedAt: (json['checkedAt'] as num?)?.toInt() ?? 0,
      inLibrary: json['inLibrary'] == true,
      sourceId: (json['sourceId'] as num?)?.toInt(),
      link: json['link']?.toString(),
    );
  }
}

/// Persists episode cursors so "Continua caricamento" survives a restart.
class EpisodePageStore {
  EpisodePageStore({this.file});

  File? file;
  final Map<int, EpisodePageState> memory = {};
  Future<void>? _reading;
  Future<void> _writing = Future.value();

  Future<void> load() => _reading ??= _read();

  Future<void> _read() async {
    try {
      final target = file ?? await _defaultFile();
      file = target;
      if (!await target.exists()) return;
      final decoded = jsonDecode(await target.readAsString());
      if (decoded is! Map) return;
      decoded.forEach((key, value) {
        final id = int.tryParse('$key');
        if (id == null || value is! Map) return;
        memory[id] = EpisodePageState.fromJson(
          Map<String, dynamic>.from(value),
        );
      });
    } on FileSystemException {
      // Un errore del file non deve eliminare le righe già presenti in Isar.
      _reading = null;
    } on FormatException {
      _reading = null;
    } on TypeError {
      _reading = null;
    } catch (_) {
      // Non conservare per sempre una lettura interrotta dal sistema.
      _reading = null;
      rethrow;
    }
  }

  EpisodePageState? get(int mangaId) => memory[mangaId];

  // La fonte riceve soltanto il proprio cursore per l'indirizzo esatto richiesto.
  String? resumeFor(int? sourceId, String url) {
    if (sourceId == null || url.isEmpty) return null;
    for (final state in memory.values) {
      if (state.autoContinue &&
          state.sourceId == sourceId &&
          state.link == url &&
          !state.expired(DateTime.now().millisecondsSinceEpoch)) {
        return state.cursor;
      }
    }
    return null;
  }

  Future<void> put(int mangaId, EpisodePageState state) async {
    await load();
    memory[mangaId] = state;
    await _enqueue();
  }

  Future<void> remove(int mangaId) async {
    await load();
    if (memory.remove(mangaId) != null) await _enqueue();
  }

  Future<void> _enqueue() {
    // Scritture concorrenti di titoli diversi non possono troncare il file.
    final pending = _writing.then((_) => _flush());
    _writing = pending.catchError((Object _) {});
    return pending;
  }

  Future<void> _flush() async {
    final target = file ?? await _defaultFile();
    file = target;
    await target.parent.create(recursive: true);
    final temp = File('${target.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        for (final entry in memory.entries)
          '${entry.key}': entry.value.toJson(),
      }),
      flush: true,
    );
    await temp.rename(target.path);
  }

  Future<File> _defaultFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/episode_page_cursors.json');
  }
}

final episodePageStore = EpisodePageStore();
