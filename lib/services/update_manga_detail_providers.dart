import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/data_image.dart';
import 'package:mangayomi/services/episode_pages.dart';
import 'package:mangayomi/services/episode_page_store.dart';
import 'package:mangayomi/services/source_error_message.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/utils/episode_identity.dart';
import 'package:mangayomi/services/forum/forum_entry_store.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:mangayomi/services/listing_page_cache.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/fetch_interval.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
part 'update_manga_detail_providers.g.dart';

@riverpod
Future<dynamic> updateMangaDetail(
  Ref ref, {
  required int? mangaId,
  required bool isInit,
  bool showToast = true,
}) async {
  final cancelToken = IsolateCancelToken();
  final releaseKeepAlive = keepSourceCallAlive(ref, cancelToken);
  var started = false;
  try {
    final initialManga = mangaRepository.findById(mangaId!);
    if (initialManga == null) return;
    var manga = initialManga;

    manga.chapters.loadSync();

    if (manga.isLocalArchive ?? false) return;
    final source = getSource(
      manga.lang!,
      manga.source!,
      manga.sourceId,
      installedOnly: true,
    );
    if (source == null) return;
    final supportsPaging =
        source.sourceCodeLanguage == SourceCodeLanguage.javascript;
    if (episodeRefreshLoads.containsKey(mangaId)) return;
    if (supportsPaging || episodePageStore.get(mangaId) != null) {
      await restoreEpisodePage(mangaId, manga: manga);
    }
    final stored = episodePageStore.get(mangaId);
    // Anche se contiene vecchi episodi, una scheda 98T va rivalutata:
    // il lettore selezionato può essere cambiato da quando era in libreria.
    if (isInit && !isAsianTorrentTitle(manga.sourceId, manga.link)) {
      if (stored?.autoContinue == true) {
        if (!stored!.failed &&
            !stored.needsCheck(DateTime.now().millisecondsSinceEpoch)) {
          return;
        }
      } else if (manga.chapters.isNotEmpty) {
        // Consente la prima ripresa dopo l'aggiornamento dalla 138.
        await forumEntryStore.load();
        if (!forumEntryStore.hasDiscussion(mangaId)) return;
      }
    }
    if (cancelToken.isCancelled || episodeRefreshLoads.containsKey(mangaId)) {
      return;
    }
    if (episodePageLoads.containsKey(mangaId)) {
      if (!showToast || isInit) return;
      cancelEpisodePageLoad(mangaId);
    }
    if (supportsPaging) {
      episodeRefreshLoads[mangaId] = cancelToken;
      episodeRefreshErrors.remove(mangaId);
      started = true;
      notifyEpisodeProgress(mangaId);
    }
    final requestedLink = manga.link;
    final requestedSourceId = manga.sourceId;
    final requestedSource = manga.source;
    final requestedLang = manga.lang;
    final requestedItemType = manga.itemType;

    // Una vera rilettura, anche se il provider è ancora mantenuto in vita.
    final detail = getDetailProvider(url: manga.link!, source: source);
    final getManga = supportsPaging
        ? await ref.refresh(detail.future)
        : await ref.read(detail.future);
    if (cancelToken.isCancelled) return;
    // Se la scheda ha già riletto le novità e restituito un punto di
    // ripresa esplicito, un'altra chiamata da un worker diverso scaricherebbe
    // di nuovo la prima pagina e potrebbe perdere il cursore appena aggiornato.
    final refreshWithoutCursor =
        !isInit && stored != null && getManga.episodePage?.resumeCursor == null;
    final MEpisodePage? firstEpisodePage = refreshWithoutCursor
        ? await episodePageRequest(
            url: manga.link!,
            page: 1,
            cursor: null,
            source: source,
            proxyServer: ref.read(androidProxyServerStateProvider),
            cancelToken: cancelToken,
          )
        : getManga.episodePage ??
              await episodePageRequest(
                url: manga.link!,
                page: 1,
                cursor: null,
                source: source,
                proxyServer: ref.read(androidProxyServerStateProvider),
                cancelToken: cancelToken,
              );
    if (cancelToken.isCancelled) return;
    if (firstEpisodePage != null) getManga.chapters = firstEpisodePage.episodes;

    final genre =
        getManga.genre
            ?.map((e) => e.toString().trim())
            .toList()
            .toSet()
            .toList() ??
        [];

    final imgUrl = getManga.imageUrl.trimmedOrDefault(manga.imageUrl);
    final dataCover = decodeDataImage(imgUrl);
    final now = DateTime.now().millisecondsSinceEpoch;

    manga
      ..customCoverImage = dataCover ?? manga.customCoverImage
      ..imageUrl = dataCover != null
          ? manga.imageUrl
          : imgUrl == null
          ? null
          : imgUrl.startsWith('http')
          ? imgUrl
          : '${source.baseUrl ?? ''}/${imgUrl.getUrlWithoutDomain}'
      ..name = getManga.name.trimmedOrDefault(manga.name)
      ..genre = (genre.isEmpty ? null : genre) ?? manga.genre ?? []
      ..author = getManga.author.trimmedOrDefault(manga.author) ?? ""
      ..artist = getManga.artist.trimmedOrDefault(manga.artist) ?? ""
      ..status = getManga.status == Status.unknown
          ? manga.status
          : getManga.status ?? Status.unknown
      ..description =
          getManga.description.trimmedOrDefault(manga.description) ?? ""
      ..link = getManga.link.trimmedOrDefault(manga.link)
      ..source = manga.source
      ..lang = manga.lang
      ..itemType = source.itemType
      ..lastUpdate = now
      ..updatedAt = now;

    // Persist the discussion flag only. Posts load when Discussione opens.
    await forumEntryStore.load();
    var hasDiscussion = getManga.hasDiscussion;
    if (!hasDiscussion && supportsPaging) {
      try {
        hasDiscussion = await getIsolateService.get<bool>(
          source: source,
          serviceType: 'supportsForumPosts',
          proxyServer: ref.read(androidProxyServerStateProvider),
        );
      } catch (_) {
        hasDiscussion = false;
      }
    }
    await forumEntryStore.setHasDiscussion(mangaId, hasDiscussion);

    final returnedChapters = getManga.chapters ?? const <MChapter>[];
    final chaps = visibleFolderEntries(returnedChapters);
    // Opened folder with photos and no videos: remember it so the parent can
    // hide it. No subfolder was fetched to decide this.
    if (returnedChapters.isNotEmpty && chaps.isEmpty) {
      photoOnlyFolderIds.add(mangaId);
    }

    final metadata = manga;
    final aliases = <int, Chapter>{};
    var accepted = false;
    await mangaRepository.writeTransactionAsync(() async {
      // Reading, another refresh, or source migration may have changed the
      // stored objects while the network request was in flight.
      final current = await mangaRepository.findByIdAsync(mangaId);
      if (cancelToken.isCancelled ||
          current == null ||
          current.link != requestedLink ||
          current.sourceId != requestedSourceId ||
          current.source != requestedSource ||
          current.lang != requestedLang ||
          current.itemType != requestedItemType) {
        return;
      }
      final originalChapters = await chapterRepository.getAllByMangaIds([
        mangaId,
      ]);
      final consolidated = await chapterRepository.consolidateDuplicatesAsync(
        originalChapters,
        mangaName: current.name ?? '',
        now: now,
        isScheduled: isDownloadScheduled,
        resolveDirectories: downloadedMangaDirectories,
      );
      aliases.addAll(consolidated.canonicalById);
      current
        ..imageUrl = metadata.imageUrl
        // Storage paths include the work/chapter labels. Metadata changes must
        // not strand completed archives or partial download folders.
        ..name = consolidated.storageIds.isNotEmpty
            ? current.name
            : metadata.name
        ..genre = metadata.genre
        ..author = metadata.author
        ..artist = metadata.artist
        ..status = metadata.status
        ..description = metadata.description
        ..link = metadata.link
        ..itemType = metadata.itemType
        ..lastUpdate = now
        ..updatedAt = now;
      manga = current;
      final savedMangaId = await mangaRepository.putAsync(manga);
      accepted = true;

      if (chaps.isEmpty) return;

      final existingChapters = consolidated.chapters;
      final recognition = ChapterRecognition();

      // Season and episode together, never the episode alone. The episode
      // alone makes season 2 episode 1 the same chapter as season 1 episode 1,
      // so whichever arrives second is dropped before it reaches the library
      // and a two season show displays one season.
      //
      // Not parseChapterNumber either: that truncates, so 12, 12.1 and 12.5
      // all answer 12 and two of the three are dropped the same way.
      String? identityOf(Chapter c, {bool withScanlator = true}) {
        if (c.name == null) return null;
        // Folders and rows with a stable id are not numbered episodes.
        if (chapterHasExplicitIdentity(c)) return null;
        return recognition.chapterIdentityKey(
          manga.name ?? '',
          c.name!,
          withScanlator ? (c.scanlator ?? '') : null,
        );
      }

      final existingByUrl = <String, Chapter>{};
      final existingByComposite = <String, Chapter>{};
      for (final c in originalChapters) {
        final candidate = consolidated.canonicalById[c.id] ?? c;
        final u = c.url?.trim();
        final urlKey = (u == null || u.isEmpty) ? null : u.getUrlWithoutDomain;
        final compositeKey = identityOf(c);

        final prior =
            (urlKey != null ? existingByUrl[urlKey] : null) ??
            (compositeKey != null ? existingByComposite[compositeKey] : null);
        if (prior == null) {
          if (urlKey != null) existingByUrl[urlKey] = candidate;
          if (compositeKey != null) {
            existingByComposite[compositeKey] = candidate;
          }
        } else {
          final priorHasState =
              (prior.isRead ?? false) || (prior.lastPageRead ?? '').isNotEmpty;
          final keep = priorHasState ? prior : candidate;
          if (urlKey != null) existingByUrl[urlKey] = keep;
          if (compositeKey != null) existingByComposite[compositeKey] = keep;
        }
      }

      // Keyed without the scanlator: the same episode from a different group
      // is still that episode, so read state carries. Keyed with the season
      // for the same reason as above.
      final readByEpisode = <String, bool>{};
      for (final c in existingChapters) {
        final key = identityOf(c, withScanlator: false);
        if (key != null) {
          readByEpisode[key] =
              (readByEpisode[key] ?? false) || (c.isRead ?? false);
        }
      }

      final newChapters = <Chapter>[];
      final seenKeys = <String>{};
      final chaptersToUpdate = <Chapter>[];

      for (final chap in chaps) {
        final url = chap.url?.trim();
        if (url == null || url.isEmpty) continue;
        final key = url.getUrlWithoutDomain;

        final incomingExplicit = hasExplicitEpisodeIdentity(
          extensionId: chap.id,
          kind: chap.kind,
          url: url,
        );
        final compositeKey = chap.name == null || incomingExplicit
            ? null
            : recognition.chapterIdentityKey(
                manga.name!,
                chap.name!,
                chap.scanlator ?? '',
              );
        final episodeKey = chap.name == null || incomingExplicit
            ? null
            : recognition.chapterIdentityKey(manga.name!, chap.name!);

        final incomingId = chap.id?.trim() ?? '';
        if (incomingId.isNotEmpty) {
          if (!seenKeys.add('id:$incomingId')) continue;
        } else if (!seenKeys.add(key)) {
          continue;
        }
        if (compositeKey != null && !seenKeys.add('c:$compositeKey')) {
          continue;
        }

        final matched = matchStoredEpisode(
          originalChapters,
          extensionId: chap.id,
          url: url,
        );
        // A duplicate removed above still matches by URL. Follow it to the
        // chapter that was kept, otherwise the deleted row is written back.
        final urlMatch = existingByUrl[key];
        final urlMatchId = (urlMatch?.extensionId ?? '').trim();
        final urlUsable =
            urlMatch != null &&
            (urlMatchId.isEmpty || urlMatchId == incomingId);
        final existing =
            (matched == null
                ? null
                : consolidated.canonicalById[matched.id] ?? matched) ??
            (urlUsable ? urlMatch : null) ??
            (compositeKey != null ? existingByComposite[compositeKey] : null);

        if (existing == null) {
          final alreadyRead =
              episodeKey != null && (readByEpisode[episodeKey] ?? false);

          final newChapter = Chapter(
            name: chap.name!,
            url: url,
            dateUpload: chap.dateUpload == null
                ? now.toString()
                : chap.dateUpload.toString(),
            scanlator: chap.scanlator ?? '',
            mangaId: savedMangaId,
            updatedAt: now,
            isFiller: chap.isFiller,
            thumbnailUrl: chap.thumbnailUrl,
            description: chap.description,
            downloadSize: chap.downloadSize,
            duration: chap.duration,
            kind: chap.kind,
            mediaType: chap.mediaType,
            extensionId: chap.id,
            resolution: chap.resolution,
            format: chap.format,
            author: chap.author,
            itemError: chap.error,
          )..manga.value = manga;

          if (alreadyRead) {
            newChapter.isRead = alreadyRead;
            newChapter.lastPageRead = "1";
          }

          existingByUrl[key] = newChapter;
          if (compositeKey != null) {
            existingByComposite[compositeKey] = newChapter;
          }

          newChapters.add(newChapter);
        } else {
          final active =
              consolidated.activeIds.contains(existing.id) ||
              isDownloadScheduled(existing.id);
          final stored =
              consolidated.storageIds.contains(existing.id) || active;
          if (!active && existing.url != url) {
            ChapterCache().remove(existing);
          }
          existing
            ..extensionId = (chap.id ?? '').trim().isEmpty
                ? existing.extensionId
                : chap.id
            ..name = stored ? existing.name : chap.name
            ..url = active ? existing.url : url
            ..scanlator = stored ? existing.scanlator : chap.scanlator
            ..updatedAt = now
            ..isFiller = chap.isFiller
            ..thumbnailUrl = chap.thumbnailUrl ?? existing.thumbnailUrl
            ..description = chap.description ?? existing.description
            ..downloadSize = chap.downloadSize ?? existing.downloadSize
            ..duration = chap.duration ?? existing.duration
            ..resolution = chap.resolution ?? existing.resolution
            ..dateUpload = chap.dateUpload ?? existing.dateUpload
            ..kind = chap.kind ?? existing.kind
            ..mediaType = chap.mediaType ?? existing.mediaType;
          chaptersToUpdate.add(existing);
        }
      }

      if (chaptersToUpdate.isNotEmpty) {
        await chapterRepository.putAllAsync(chaptersToUpdate);
      }
      if (consolidated.updates.isNotEmpty) {
        for (final update in consolidated.updates) {
          update.chapterName = update.chapter.value?.name;
        }
        await updateRepository.putAllAsync(consolidated.updates);
      }

      if (newChapters.isNotEmpty) {
        final hasExisting = existingChapters.isNotEmpty;

        final orderedNew = newChapters.reversed.toList();

        for (final chap in orderedNew) {
          chap.manga.value = manga;
        }

        await chapterRepository.putAllAsync(orderedNew);
        for (final chap in orderedNew) {
          await chap.manga.save();
        }

        final updatesToInsert = <Update>[];
        for (final chap in orderedNew) {
          if (hasExisting && !(chap.isRead ?? false)) {
            updatesToInsert.add(
              Update(
                mangaId: savedMangaId,
                chapterName: chap.name,
                date: now.toString(),
                updatedAt: now,
              )..chapter.value = chap,
            );
          }
        }

        if (updatesToInsert.isNotEmpty) {
          await updateRepository.putAllAsync(updatesToInsert);
          for (final upd in updatesToInsert) {
            await upd.chapter.save();
          }
        }
      }

      final allChapters = newChapters.isEmpty
          ? existingChapters
          : [...existingChapters, ...newChapters];
      if (allChapters.isNotEmpty) {
        final interval = FetchInterval.calculateInterval(allChapters);
        manga
          ..id = savedMangaId
          ..smartUpdateDays = interval;
        await mangaRepository.putAsync(manga);
      }
    }, afterCommit: () => chapterRepository.publishAliases(aliases));
    if (!accepted || cancelToken.isCancelled) return;
    rememberEpisodeAvailability(
      mangaId,
      manga.sourceId,
      manga.link,
      getManga.emptyEpisodesMessage,
      empty: returnedChapters.isEmpty,
    );
    if (rememberAlbumPhotos(mangaId, manga.sourceId, manga.link, getManga)) {
      listingPageCache.clearSource(manga.sourceId);
    }
    if (firstEpisodePage != null) {
      await rememberFirstEpisodePage(manga, firstEpisodePage, isInit: isInit);
    } else if (stored?.autoContinue == true) {
      episodePageCursors.remove(mangaId);
      await episodePageStore.remove(mangaId);
    }
  } on IsolateCallCancelled {
    if (!cancelToken.isCancelled) rethrow;
  } catch (e, s) {
    if (showToast && mangaId != null && started) {
      episodeRefreshErrors[mangaId] = describeSourceError(e).reason;
    }
    if (showToast) {
      toastError(e, stack: s, source: 'updateMangaDetail');
    } else {
      rethrow;
    }
  } finally {
    if (mangaId != null &&
        started &&
        identical(episodeRefreshLoads[mangaId], cancelToken)) {
      episodeRefreshLoads.remove(mangaId);
      notifyEpisodeProgress(mangaId);
    }
    releaseKeepAlive();
  }
}
