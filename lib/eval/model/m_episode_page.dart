import 'package:mangayomi/eval/model/m_chapter.dart';

/// One page of episodes or chapters from an optional `getEpisodes` hook.
class MEpisodePage {
  MEpisodePage({
    required this.episodes,
    this.hasNextPage = false,
    this.cursor,
  });

  final List<MChapter> episodes;
  final bool hasNextPage;
  final String? cursor;

  factory MEpisodePage.fromJson(Map<String, dynamic> json) {
    final raw = json['episodes'] ?? json['chapters'] ?? json['list'];
    return MEpisodePage(
      episodes: raw is List
          ? raw
                .whereType<Map>()
                .map((e) => MChapter.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : const [],
      hasNextPage: json['hasNextPage'] == true,
      cursor: json['cursor']?.toString(),
    );
  }
}
