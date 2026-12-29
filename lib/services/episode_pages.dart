import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/episode_identity.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

/// Pagination state for a title whose source implements getEpisodes.
final episodePageCursors =
    <
      int,
      ({
        int page,
        String? cursor,
        bool hasNext,
        bool partial,
        int? pagesDone,
        int? pagesTotal,
      })
    >{};

/// Appends the next episode page. Existing chapters, read state, and history
/// stay in place; a URL already stored is not inserted again.
Future<bool> loadNextEpisodePage({
  required Manga manga,
  required Source source,
  required String proxyServer,
}) async {
  final mangaId = manga.id;
  if (mangaId == null || manga.link == null) return false;
  final state = episodePageCursors[mangaId];
  if (state == null || !state.hasNext) return false;

  final next = await getIsolateService.get<MEpisodePage?>(
    url: manga.link!,
    page: state.page + 1,
    query: state.cursor,
    source: source,
    serviceType: 'getEpisodes',
    proxyServer: proxyServer,
  );
  if (next == null) {
    episodePageCursors[mangaId] = (
      page: state.page,
      cursor: state.cursor,
      hasNext: false,
      partial: state.partial,
      pagesDone: state.pagesDone,
      pagesTotal: state.pagesTotal,
    );
    return false;
  }

  final existing = await chapterRepository.getAllByMangaIds([mangaId]);
  final seen = {
    for (final chapter in existing) ...[
      if ((chapter.extensionId ?? '').trim().isNotEmpty)
        'id:${chapter.extensionId!.trim()}',
      if ((chapter.url ?? '').trim().isNotEmpty)
        chapter.url!.trim().getUrlWithoutDomain,
    ],
  };
  final now = DateTime.now().millisecondsSinceEpoch;
  final added = <Chapter>[];
  for (final MChapter episode in visibleFolderEntries(next.episodes)) {
    final url = episode.url?.trim();
    if (url == null || url.isEmpty) continue;
    final id = episode.id?.trim() ?? '';
    final key = url.getUrlWithoutDomain;
    if (id.isNotEmpty && !seen.add('id:$id')) continue;
    if (!seen.add(key)) continue;
    final stored = matchStoredEpisode(
      existing,
      extensionId: episode.id,
      url: url,
    );
    if (stored != null) {
      if (id.isNotEmpty && (stored.extensionId ?? '').isEmpty) {
        stored.extensionId = id;
        await chapterRepository.putAllAsync([stored]);
      }
      continue;
    }
    added.add(
      Chapter(
        name: episode.name ?? url,
        url: url,
        dateUpload: episode.dateUpload ?? now.toString(),
        scanlator: episode.scanlator ?? '',
        mangaId: mangaId,
        updatedAt: now,
        isFiller: episode.isFiller,
        thumbnailUrl: episode.thumbnailUrl,
        description: episode.description,
        downloadSize: episode.downloadSize,
        duration: episode.duration,
        kind: episode.kind,
        mediaType: episode.mediaType,
        extensionId: episode.id,
        resolution: episode.resolution,
        format: episode.format,
        author: episode.author,
        itemError: episode.error,
      )..manga.value = manga,
    );
  }
  if (added.isNotEmpty) {
    await chapterRepository.putAllAsync(added);
    for (final chapter in added) {
      await chapter.manga.save();
    }
  }
  episodePageCursors[mangaId] = (
    page: state.page + 1,
    cursor: next.cursor,
    hasNext: next.hasNextPage,
    partial: next.partial,
    pagesDone: next.pagesDone,
    pagesTotal: next.pagesTotal,
  );
  return next.hasNextPage;
}
