import 'package:mangayomi/eval/model/m_chapter.dart';

/// One page of episodes or chapters from an optional `getEpisodes` hook.
class MEpisodePage {
  MEpisodePage({
    required this.episodes,
    this.hasNextPage = false,
    this.cursor,
    this.partial = false,
    this.pagesDone,
    this.pagesTotal,
    this.autoContinue = false,
    this.nextDelayMs = 1500,
    this.resumeCursor,
    this.oldestFirst = false,
    this.pageError,
  });

  final List<MChapter> episodes;
  final bool hasNextPage;
  final String? cursor;
  final bool partial;
  final int? pagesDone;
  final int? pagesTotal;
  final bool autoContinue;
  final int nextDelayMs;
  final String? resumeCursor;
  final bool oldestFirst;
  final String? pageError;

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
      partial: json['partial'] == true,
      pagesDone: (json['pagesDone'] as num?)?.toInt(),
      pagesTotal: (json['pagesTotal'] as num?)?.toInt(),
      autoContinue: json['autoContinue'] == true,
      nextDelayMs: (int.tryParse('${json['nextDelayMs']}') ?? 1500)
          .clamp(0, 60000)
          .toInt(),
      resumeCursor: json['resumeCursor']?.toString(),
      oldestFirst: json['oldestFirst'] == true,
      pageError: json['pageError']?.toString().trim(),
    );
  }
}
