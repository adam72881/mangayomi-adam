import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Last read position and seen marker for one forum thread.
///
/// Kept apart from episode [History]: reading a thread does not write a
/// chapter history row. Videos opened from posts still use episode history.
class ForumThreadState {
  const ForumThreadState({
    this.lastReadPostId,
    this.lastReadPage = 1,
    this.lastSeenPostId,
    this.videoScroll = 0,
    this.discussionScroll = 0,
    this.videoOnly = false,
  });

  final String? lastReadPostId;
  final int lastReadPage;
  final String? lastSeenPostId;
  final double videoScroll;
  final double discussionScroll;
  final bool videoOnly;

  ForumThreadState copyWith({
    String? lastReadPostId,
    int? lastReadPage,
    String? lastSeenPostId,
    double? videoScroll,
    double? discussionScroll,
    bool? videoOnly,
  }) {
    return ForumThreadState(
      lastReadPostId: lastReadPostId ?? this.lastReadPostId,
      lastReadPage: lastReadPage ?? this.lastReadPage,
      lastSeenPostId: lastSeenPostId ?? this.lastSeenPostId,
      videoScroll: videoScroll ?? this.videoScroll,
      discussionScroll: discussionScroll ?? this.discussionScroll,
      videoOnly: videoOnly ?? this.videoOnly,
    );
  }

  Map<String, dynamic> toJson() => {
    'lastReadPostId': lastReadPostId,
    'lastReadPage': lastReadPage,
    'lastSeenPostId': lastSeenPostId,
    'videoScroll': videoScroll,
    'discussionScroll': discussionScroll,
    'videoOnly': videoOnly,
  };

  factory ForumThreadState.fromJson(Map<String, dynamic> json) {
    return ForumThreadState(
      lastReadPostId: json['lastReadPostId']?.toString(),
      lastReadPage: (json['lastReadPage'] as num?)?.toInt() ?? 1,
      lastSeenPostId: json['lastSeenPostId']?.toString(),
      videoScroll: (json['videoScroll'] as num?)?.toDouble() ?? 0,
      discussionScroll: (json['discussionScroll'] as num?)?.toDouble() ?? 0,
      videoOnly: json['videoOnly'] == true,
    );
  }
}

/// True when [latestPostId] is newer than the last post the reader saw.
bool forumHasNewPosts({
  required String? latestPostId,
  required String? lastSeenPostId,
}) {
  final latest = (latestPostId ?? '').trim();
  if (latest.isEmpty) return false;
  final seen = (lastSeenPostId ?? '').trim();
  if (seen.isEmpty) return false;
  return latest != seen;
}

String forumThreadKey({required int sourceId, required String url}) =>
    '$sourceId|$url';

class ForumHistoryStore {
  ForumHistoryStore({this.file});

  File? file;
  final Map<String, ForumThreadState> memory = {};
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
        if (value is! Map) return;
        memory['$key'] = ForumThreadState.fromJson(
          Map<String, dynamic>.from(value),
        );
      });
    } catch (_) {}
  }

  ForumThreadState get(String key) => memory[key] ?? const ForumThreadState();

  Future<void> put(String key, ForumThreadState state) async {
    memory[key] = state;
    await _flush();
  }

  Future<void> _flush() async {
    try {
      final target = file ?? await _defaultFile();
      file = target;
      await target.parent.create(recursive: true);
      await target.writeAsString(
        jsonEncode({
          for (final entry in memory.entries) entry.key: entry.value.toJson(),
        }),
      );
    } catch (_) {}
  }

  Future<File> _defaultFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/forum_history.json');
  }
}

final forumHistoryStore = ForumHistoryStore();
