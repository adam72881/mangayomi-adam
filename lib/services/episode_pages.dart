import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/episode_page_store.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/utils/episode_identity.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

/// One `getEpisodes` page. Tests replace this with a fake slow extension.
typedef EpisodePageRequest =
    Future<MEpisodePage?> Function({
      required String url,
      required int page,
      String? cursor,
      required Source source,
      required String proxyServer,
      IsolateCancelToken? cancelToken,
    });

Future<MEpisodePage?> defaultEpisodePageRequest({
  required String url,
  required int page,
  String? cursor,
  required Source source,
  required String proxyServer,
  IsolateCancelToken? cancelToken,
}) {
  return getIsolateService.get<MEpisodePage?>(
    url: url,
    page: page,
    query: cursor,
    source: source,
    serviceType: 'getEpisodes',
    proxyServer: proxyServer,
    cancelToken: cancelToken,
  );
}

EpisodePageRequest episodePageRequest = defaultEpisodePageRequest;

/// In-flight next-page loads, keyed by manga id. A scroll tick must not start
/// the same page twice, and leaving the detail page cancels the load.
final episodePageLoads = <int, IsolateCancelToken>{};

void cancelEpisodePageLoad(int? mangaId) {
  if (mangaId == null) return;
  episodePageLoads.remove(mangaId)?.cancel();
}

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
        bool failed,
      })
    >{};

Future<void> rememberEpisodePage(
  int mangaId,
  ({
    int page,
    String? cursor,
    bool hasNext,
    bool partial,
    int? pagesDone,
    int? pagesTotal,
    bool failed,
  })
  state,
) async {
  episodePageCursors[mangaId] = state;
  await episodePageStore.put(
    mangaId,
    EpisodePageState(
      page: state.page,
      cursor: state.cursor,
      hasNext: state.hasNext,
      partial: state.partial,
      pagesDone: state.pagesDone,
      pagesTotal: state.pagesTotal,
      failed: state.failed,
    ),
  );
}

/// A refresh may save page 1 only when nothing further is already stored.
bool episodeCursorMayResetToFirstPage(int? savedPage) {
  return savedPage == null || savedPage <= 1;
}

/// Manual refresh rechecks from page 1 when the saved list has no next page,
/// so newly published episodes can appear. Opening the entry keeps a later cursor.
bool episodeCursorShouldAdoptFirstPage({
  required bool isInit,
  required int? savedPage,
  required bool? savedHasNext,
}) {
  if (!isInit && savedHasNext == false) return true;
  return episodeCursorMayResetToFirstPage(savedPage);
}

/// Restores a cursor saved before the app was closed.
Future<void> restoreEpisodePage(int mangaId) async {
  if (episodePageCursors.containsKey(mangaId)) return;
  await episodePageStore.load();
  final saved = episodePageStore.get(mangaId);
  if (saved == null) return;
  episodePageCursors[mangaId] = (
    page: saved.page,
    cursor: saved.cursor,
    hasNext: saved.hasNext,
    partial: saved.partial,
    pagesDone: saved.pagesDone,
    pagesTotal: saved.pagesTotal,
    failed: saved.failed,
  );
}

/// Appends the next episode page. Existing chapters, read state, and history
/// stay in place; a URL already stored is not inserted again.
Future<bool> loadNextEpisodePage({
  required Manga manga,
  required Source source,
  required String proxyServer,
  IsolateCancelToken? cancelToken,
}) async {
  final mangaId = manga.id;
  if (mangaId == null || manga.link == null) return false;
  if (episodePageLoads.containsKey(mangaId)) return false;
  await restoreEpisodePage(mangaId);
  final state = episodePageCursors[mangaId];
  if (state == null || !state.hasNext) return false;

  final token = cancelToken ?? IsolateCancelToken();
  episodePageLoads[mangaId] = token;
  final MEpisodePage? next;
  try {
    next = await episodePageRequest(
      url: manga.link!,
      page: state.page + 1,
      cursor: state.cursor,
      source: source,
      proxyServer: proxyServer,
      cancelToken: token,
    );
  } on IsolateCallCancelled {
    return false;
  } catch (_) {
    if (token.isCancelled) return false;
    await rememberEpisodePage(mangaId, (
      page: state.page,
      cursor: state.cursor,
      hasNext: true,
      partial: state.partial,
      pagesDone: state.pagesDone,
      pagesTotal: state.pagesTotal,
      failed: true,
    ));
    rethrow;
  } finally {
    if (identical(episodePageLoads[mangaId], token)) {
      episodePageLoads.remove(mangaId);
    }
  }
  if (token.isCancelled) return false;
  if (next == null) {
    await rememberEpisodePage(mangaId, (
      page: state.page,
      cursor: state.cursor,
      hasNext: false,
      partial: state.partial,
      pagesDone: state.pagesDone,
      pagesTotal: state.pagesTotal,
      failed: false,
    ));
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
    if (id.isNotEmpty) {
      if (!seen.add('id:$id')) continue;
    } else if (!seen.add(key)) {
      continue;
    }
    final stored = matchStoredEpisode(
      existing,
      extensionId: episode.id,
      url: url,
    );
    if (stored != null) {
      if (id.isNotEmpty && (stored.extensionId ?? '').isEmpty) {
        stored.extensionId = id;
        await chapterRepository.putAll([stored]);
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
    await chapterRepository.putAll(added);
    for (final chapter in added) {
      await chapter.manga.save();
    }
  }
  await rememberEpisodePage(mangaId, (
    page: state.page + 1,
    cursor: next.cursor,
    hasNext: next.hasNextPage,
    partial: next.partial,
    pagesDone: next.pagesDone,
    pagesTotal: next.pagesTotal,
    failed: false,
  ));
  return next.hasNextPage;
}
