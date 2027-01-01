import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/episode_page_store.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

/// One `getEpisodes` page. Tests replace this with a fake slow extension.
typedef EpisodePageRequest = Future<MEpisodePage?> Function({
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
  // Gli altri adapter implementano getEpisodes con un semplice null.
  if (source.sourceCodeLanguage != SourceCodeLanguage.javascript) {
    return Future.value(null);
  }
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

typedef EpisodeProgress = ({
  int page,
  String? cursor,
  bool hasNext,
  bool partial,
  int? pagesDone,
  int? pagesTotal,
  bool failed,
});

final episodePageCursors = <int, EpisodeProgress>{};
final episodeRefreshLoads = <int, IsolateCancelToken>{};
final episodeRefreshErrors = <int, String>{};

// Il cambio di modalità non deve cancellare gli episodi e i progressi
// già salvati. La disponibilità dipende dalla scheda appena richiesta.
const asianSourceId = 9284011654;
bool isAsianTorrentTitle(int? sourceId, String? link) {
  if (sourceId != asianSourceId || link == null) return false;
  final path = Uri.tryParse(link)?.pathSegments;
  return path != null &&
      path.length == 3 &&
      path.first == 'meta' &&
      path.last.startsWith('jstrm:') &&
      path.last.endsWith('.json');
}

final _emptyReasons = <int, ({String link, String reason})>{};
void rememberEpisodeAvailability(
  int id,
  int? sourceId,
  String? link,
  String? message, {
  required bool empty,
}) {
  _emptyReasons.remove(id);
  if (!empty || !isAsianTorrentTitle(sourceId, link)) return;
  final text = message?.trim() ?? '';
  final safe =
      text.isNotEmpty &&
      text.length < 260 &&
      !RegExp(r'magnet:|https?://|[\r\n]', caseSensitive: false).hasMatch(text);
  if (_emptyReasons.length >= 50) {
    _emptyReasons.remove(_emptyReasons.keys.first);
  }
  _emptyReasons[id] = (
    link: link!,
    reason: safe ? text : 'Nessun episodio. Controlla 98T · Riproduzione nelle preferenze di Asian e aggiorna la scheda.',
  );
}

String? episodeAvailability(int? id, int? sourceId, String? link) {
  final stored = _emptyReasons[id];
  if (stored == null ||
      stored.link != link ||
      !isAsianTorrentTitle(sourceId, link)) {
    return null;
  }
  return stored.reason;
}

final episodeProgressRevision = ValueNotifier<(int, int)>((0, 0));

void notifyEpisodeProgress(int id) {
  episodeProgressRevision.value = (id, episodeProgressRevision.value.$2 + 1);
}

/// Un solo timer per vista. Non riavviarlo a ogni rebuild durante lo scorrimento.
class EpisodeAutoTimer {
  Timer? _timer;
  Object? _key;

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _key = null;
  }

  void update({
    required EpisodePageState? state,
    required bool visible,
    required bool paused,
    required bool busy,
    required void Function() load,
  }) {
    if (!visible ||
        paused ||
        busy ||
        state == null ||
        !state.autoContinue ||
        state.failed ||
        !state.hasNext) {
      cancel();
      return;
    }
    final key = (
      state.sourceId,
      state.link,
      state.page,
      state.cursor,
      state.nextDelayMs,
    );
    if (_timer != null && key == _key) return;
    cancel();
    _key = key;
    _timer = Timer(
      Duration(milliseconds: state.nextDelayMs.clamp(0, 60000).toInt()),
      () {
        _timer = null;
        load();
      },
    );
  }
}

Future<void> rememberEpisodePage(
  int mangaId,
  EpisodeProgress state, {
  MEpisodePage? response,
  Manga? manga,
  bool checked = false,
}) async {
  final old = episodePageStore.get(mangaId);
  final now = DateTime.now().millisecondsSinceEpoch;
  final auto = response?.autoContinue ?? old?.autoContinue ?? false;
  final saved = EpisodePageState(
    page: state.page,
    cursor: state.cursor,
    hasNext: state.hasNext,
    partial: state.partial,
    pagesDone: state.pagesDone,
    pagesTotal: state.pagesTotal,
    failed: state.failed,
    autoContinue: auto,
    nextDelayMs: response?.nextDelayMs ?? old?.nextDelayMs ?? 1500,
    oldestFirst: response?.oldestFirst ?? old?.oldestFirst ?? false,
    startedAt: old?.autoContinue == true ? old!.startedAt : now,
    checkedAt: checked ? now : old?.checkedAt ?? now,
    sourceId: manga?.sourceId ?? old?.sourceId,
    link: manga?.link ?? old?.link,
    inLibrary: manga?.favorite ?? old?.inLibrary ?? false,
  );
  episodePageCursors[mangaId] = state;
  await episodePageStore.put(mangaId, saved);
  notifyEpisodeProgress(mangaId);
}

// La prima pagina può essere anche un controllo delle sole novità. Il cursore
// di continuazione non va azzerato se l'estensione non lo sostituisce.
Future<void> rememberFirstEpisodePage(
  Manga manga,
  MEpisodePage first, {
  required bool isInit,
}) async {
  final id = manga.id!;
  if ((first.pageError ?? '').isNotEmpty) throw Exception(first.pageError);
  final saved = episodePageCursors[id];
  // A refresh with no cursor must not replace a continuation already saved.
  final resuming =
      saved != null &&
      (saved.page > 1 ||
          saved.hasNext ||
          episodePageStore.get(id)?.autoContinue == true);
  if (!resuming &&
      !first.autoContinue &&
      !episodeCursorShouldAdoptFirstPage(
        isInit: isInit,
        savedPage: saved?.page,
        savedHasNext: saved?.hasNext,
      )) {
    return;
  }
  final replace = !resuming || first.resumeCursor != null;
  await rememberEpisodePage(
    id,
    (
      page: resuming ? saved.page : 1,
      cursor: replace ? (first.resumeCursor ?? first.cursor) : saved.cursor,
      hasNext: replace ? first.hasNextPage : saved.hasNext,
      partial: replace ? first.partial : saved.partial,
      pagesDone: replace ? first.pagesDone : saved.pagesDone,
      pagesTotal: replace ? first.pagesTotal : saved.pagesTotal,
      failed: false,
    ),
    response: first,
    manga: manga,
    checked: true,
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

/// Ripristina solo la voce giusta. Scade il cursore, non la cronologia in Isar.
Future<void> restoreEpisodePage(int mangaId, {Manga? manga}) async {
  await episodePageStore.load();
  var saved = episodePageStore.get(mangaId);
  if (saved == null) return;
  if (saved.autoContinue && manga != null) {
    final favorite = manga.favorite == true;
    if (saved.sourceId != manga.sourceId ||
        saved.link != manga.link ||
        saved.expired(
          DateTime.now().millisecondsSinceEpoch,
          favorite: favorite,
        )) {
      episodePageCursors.remove(mangaId);
      await episodePageStore.remove(mangaId);
      return;
    }
    if (favorite != saved.inLibrary) {
      saved = saved.withLibrary(favorite);
      await episodePageStore.put(mangaId, saved);
    }
  }
  episodePageCursors[mangaId] ??= (
    page: saved.page,
    cursor: saved.cursor,
    hasNext: saved.hasNext,
    partial: saved.partial,
    pagesDone: saved.pagesDone,
    pagesTotal: saved.pagesTotal,
    failed: saved.failed,
  );
}

/// Inserisce un gruppo in una sola transazione, senza cambiare il cursore.
/// Una pagina letta da Discussione e la stessa pagina ricevuta da Video
/// devono condividere identificativi, associazioni Isar e stato di visione.
Future<Manga?> appendEpisodeRows({
  required int mangaId,
  required String link,
  required int? sourceId,
  required List<MChapter> episodes,
  required bool Function() stopped,
}) {
  return mangaRepository.writeTransactionAsync<Manga?>(() async {
    final current = await mangaRepository.findByIdAsync(mangaId);
    if (current == null ||
        current.link != link ||
        current.sourceId != sourceId ||
        stopped()) {
      return null;
    }
    final rows = visibleFolderEntries(episodes);
    if (rows.isEmpty) return current;
    final existing = await chapterRepository.getAllByMangaIds([mangaId]);
    final byId = {
      for (final row in existing)
        if ((row.extensionId ?? '').trim().isNotEmpty)
          row.extensionId!.trim(): row,
    };
    final byUrl = {
      for (final row in existing)
        if ((row.url ?? '').isNotEmpty) row.url!.trim(): row,
    };
    final seen = {
      for (final row in existing)
        if ((row.url ?? '').isNotEmpty) row.url!.trim().getUrlWithoutDomain,
    };
    final now = DateTime.now().millisecondsSinceEpoch;
    final added = <Chapter>[];
    final migrated = <Chapter>[];
    for (final MChapter episode in rows) {
      final url = episode.url?.trim();
      if (url == null || url.isEmpty) continue;
      final id = episode.id?.trim() ?? '';
      if (id.isNotEmpty && byId.containsKey(id)) continue;
      if (id.isEmpty && !seen.add(url.getUrlWithoutDomain)) continue;
      final stored = byUrl[url];
      if (stored != null && (stored.extensionId ?? '').isEmpty) {
        if (id.isNotEmpty) {
          stored.extensionId = id;
          byId[id] = stored;
          migrated.add(stored);
        }
        continue;
      }
      final chapter = Chapter(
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
      )..manga.value = current;
      if (id.isNotEmpty) byId[id] = chapter;
      byUrl[url] = chapter;
      seen.add(url.getUrlWithoutDomain);
      added.add(chapter);
    }
    if (stopped()) return null;
    if (migrated.isNotEmpty) await chapterRepository.putAllAsync(migrated);
    if (added.isNotEmpty) {
      await chapterRepository.putAllAsync(added);
      for (final item in added) {
        await item.manga.save();
      }
    }
    return current;
  });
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
  if (episodePageLoads.containsKey(mangaId) ||
      episodeRefreshLoads.containsKey(mangaId)) {
    return false;
  }
  final token = cancelToken ?? IsolateCancelToken();
  episodePageLoads[mangaId] = token;
  final link = manga.link!;
  bool stopped() =>
      token.isCancelled || !identical(episodePageLoads[mangaId], token);
  EpisodeProgress? previous;
  try {
    await restoreEpisodePage(mangaId, manga: manga);
    final state = episodePageCursors[mangaId];
    if (stopped() || state == null || !state.hasNext) return false;
    previous = state;
    final next = await episodePageRequest(
      url: link,
      page: state.page + 1,
      cursor: state.cursor,
      source: source,
      proxyServer: proxyServer,
      cancelToken: token,
    );
    if (stopped()) return false;
    final automatic = episodePageStore.get(mangaId)?.autoContinue == true;
    if (next == null && automatic) {
      throw Exception('Il sito non ha restituito la pagina richiesta.');
    }
    final cursor = next?.resumeCursor ?? next?.cursor;
    if (next != null &&
        next.hasNextPage &&
        (automatic || next.autoContinue) &&
        ((cursor != null && cursor.isNotEmpty && cursor == state.cursor) ||
            (next.pagesDone != null &&
                next.pagesDone == state.pagesDone &&
                next.pagesTotal == state.pagesTotal &&
                next.episodes.isEmpty &&
                cursor == state.cursor))) {
      throw Exception('La fonte ha restituito di nuovo la stessa pagina.');
    }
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
    final owner = await appendEpisodeRows(
      mangaId: mangaId,
      link: link,
      sourceId: manga.sourceId,
      episodes: next.episodes,
      stopped: stopped,
    );
    if (owner == null || stopped()) return false;
    if ((next.pageError ?? '').isNotEmpty) throw Exception(next.pageError);
    await rememberEpisodePage(
      mangaId,
      (
        page: state.page + 1,
        cursor: cursor,
        hasNext: next.hasNextPage,
        partial: next.partial,
        pagesDone: next.pagesDone,
        pagesTotal: next.pagesTotal,
        failed: false,
      ),
      response: next,
      manga: owner,
    );
    return next.hasNextPage;
  } on IsolateCallCancelled {
    return false;
  } catch (_) {
    if (stopped()) return false;
    final state = previous;
    if (state != null) {
      await rememberEpisodePage(mangaId, (
        page: state.page,
        cursor: state.cursor,
        hasNext: true,
        partial: state.partial,
        pagesDone: state.pagesDone,
        pagesTotal: state.pagesTotal,
        failed: true,
      ));
    }
    rethrow;
  } finally {
    if (identical(episodePageLoads[mangaId], token)) {
      episodePageLoads.remove(mangaId);
      notifyEpisodeProgress(mangaId);
    }
  }
}
