import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/in_library_badge.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/manga/detail/manga_detail_main.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/data_image.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/modules/widgets/bottom_text_widget.dart';
import 'package:mangayomi/modules/widgets/cover_view_widget.dart';

class MangaImageCardWidget extends ConsumerWidget {
  final Source source;
  final ItemType itemType;
  final bool isComfortableGrid;
  final MManga? getMangaDetail;
  final Manga? libraryManga;
  final bool autofocus;

  const MangaImageCardWidget({
    required this.source,
    super.key,
    required this.getMangaDetail,
    required this.isComfortableGrid,
    required this.itemType,
    this.libraryManga,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasData = libraryManga != null;
    return CoverViewWidget(
      autofocus: autofocus,
      bottomTextWidget: BottomTextWidget(
        maxLines: 1,
        text: getMangaDetail!.name!,
        isComfortableGrid: isComfortableGrid,
      ),
      isComfortableGrid: isComfortableGrid,
      image: hasData && libraryManga!.customCoverImage != null
          ? MemoryImage(libraryManga!.customCoverImage as Uint8List)
                as ImageProvider
          : null,
      coverUrl: hasData && libraryManga!.customCoverImage != null
          ? null
          : toImgUrl(
              hasData
                  ? libraryManga!.customCoverFromTracker ??
                        libraryManga!.imageUrl ??
                        ""
                  : getMangaDetail!.imageUrl ?? "",
            ),
      coverSource: source,
      coverEntryLink: hasData ? libraryManga!.link : getMangaDetail!.link,
      coverHeaders: ref.watch(
        headersProvider(
          source: source.name!,
          lang: source.lang!,
          sourceId: source.id,
        ),
      ),
      onTap: () => _toMangaRdD(ref, context, false),
      onLongPress: () => _toMangaRdD(ref, context, true),
      onSecondaryTap: () => _toMangaRdD(ref, context, true),
      children: [
        Container(
          color: hasData && libraryManga!.favorite! ? inLibraryVeil : null,
        ),
        if (hasData && libraryManga!.favorite!)
          const PositionedDirectional(
            top: ShioriSpace.s4,
            start: ShioriSpace.s4,
            child: InLibraryBadge(),
          ),
        if (!isComfortableGrid)
          BottomTextWidget(
            isTorrent: source.isTorrent,
            text: getMangaDetail!.name!,
          ),
      ],
    );
  }

  Future<void> _toMangaRdD(WidgetRef ref, BuildContext context, bool favorite) {
    return pushToMangaReaderDetail(
      ref: ref,
      context: context,
      getManga: getMangaDetail!,
      lang: source.lang!,
      source: source.name!,
      itemType: itemType,
      addToFavourite: favorite,
      sourceId: source.id,
    );
  }
}

class MangaImageCardListTileWidget extends ConsumerWidget {
  final Source source;
  final ItemType itemType;
  final MManga? getMangaDetail;
  final Manga? libraryManga;

  const MangaImageCardListTileWidget({
    required this.source,
    super.key,
    required this.itemType,
    required this.getMangaDetail,
    this.libraryManga,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasData = libraryManga != null;
    final image = hasData && libraryManga!.customCoverImage != null
        ? MemoryImage(libraryManga!.customCoverImage as Uint8List)
              as ImageProvider
        : coverProvider(
            toImgUrl(
              hasData
                  ? libraryManga!.customCoverFromTracker ??
                        libraryManga!.imageUrl ??
                        ""
                  : getMangaDetail!.imageUrl ?? "",
            ),
            headers: ref.watch(
              headersProvider(
                source: source.name!,
                lang: source.lang!,
                sourceId: source.id,
              ),
            ),
            sourceId: source.id,
            sourceName: source.name,
            sourceLang: source.lang,
          );
    return Padding(
      padding: const EdgeInsets.all(ShioriSpace.s8),
      child: Material(
        borderRadius: BorderRadius.circular(ShioriShape.cover),
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => pushToMangaReaderDetail(
            ref: ref,
            context: context,
            getManga: getMangaDetail!,
            lang: source.lang!,
            source: source.name!,
            itemType: itemType,
            sourceId: source.id,
          ),
          onLongPress: () => pushToMangaReaderDetail(
            ref: ref,
            context: context,
            getManga: getMangaDetail!,
            lang: source.lang!,
            source: source.name!,
            itemType: itemType,
            addToFavourite: true,
            sourceId: source.id,
          ),
          onSecondaryTap: () => pushToMangaReaderDetail(
            ref: ref,
            context: context,
            getManga: getMangaDetail!,
            lang: source.lang!,
            source: source.name!,
            itemType: itemType,
            addToFavourite: true,
            sourceId: source.id,
          ),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: ShioriSpace.s12,
                ),
                child: Stack(
                  children: [
                    Material(
                      borderRadius: BorderRadius.circular(ShioriShape.cover),
                      color: Colors.transparent,
                      clipBehavior: Clip.antiAlias,
                      child: Image(
                        height: 55,
                        width: 40,
                        fit: BoxFit.cover,
                        image: image,
                      ),
                    ),
                    Container(
                      height: 55,
                      width: 40,
                      color: hasData && libraryManga!.favorite!
                          ? inLibraryVeil
                          : null,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Text(
                  getMangaDetail!.name!,
                  maxLines: 2,
                  style: TextStyle(
                    overflow: TextOverflow.ellipsis,
                    color: context.textColor,
                  ),
                ),
              ),
              if (hasData && libraryManga!.favorite!)
                const Padding(
                  padding: EdgeInsets.all(ShioriSpace.s8),
                  child: InLibraryBadge(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> pushToMangaReaderDetail({
  MManga? getManga,
  required WidgetRef ref,
  required String lang,
  required BuildContext context,
  required String source,
  required int? sourceId,
  int? archiveId,
  Manga? mangaM,
  ItemType? itemType,
  bool useMaterialRoute = false,
  bool addToFavourite = false,
}) async {
  try {
    await _pushToMangaReaderDetail(
      getManga: getManga,
      ref: ref,
      lang: lang,
      context: context,
      source: source,
      sourceId: sourceId,
      archiveId: archiveId,
      mangaM: mangaM,
      itemType: itemType,
      useMaterialRoute: useMaterialRoute,
      addToFavourite: addToFavourite,
    );
  } catch (error, stack) {
    toastError(error, stack: stack, source: 'open_detail');
  }
}

Future<void> _pushToMangaReaderDetail({
  MManga? getManga,
  required WidgetRef ref,
  required String lang,
  required BuildContext context,
  required String source,
  required int? sourceId,
  int? archiveId,
  Manga? mangaM,
  ItemType? itemType,
  bool useMaterialRoute = false,
  bool addToFavourite = false,
}) async {
  // Only the database work is timed. Waiting for the detail route to close
  // must not be treated as a stuck open.
  final mangaId = await _resolveMangaIdForOpen(
    getManga: getManga,
    lang: lang,
    source: source,
    sourceId: sourceId,
    archiveId: archiveId,
    mangaM: mangaM,
    itemType: itemType,
  ).timeout(const Duration(seconds: 8));
  if (!addToFavourite) {
    if (context.mounted) {
      if (useMaterialRoute) {
        await Navigator.push(
          context,
          createRoute(page: MangaReaderDetail(mangaId: mangaId)),
        );
      } else {
        await context.push('/manga-reader/detail', extra: mangaId);
      }
    }
  } else {
    final stored = await mangaRepository.findByIdAsync(mangaId);
    if (stored == null) return;
    await mangaRepository.save(
      stored..favorite = !(stored.favorite ?? false),
    );
  }
}

Future<int> _resolveMangaIdForOpen({
  MManga? getManga,
  required String lang,
  required String source,
  required int? sourceId,
  int? archiveId,
  Manga? mangaM,
  ItemType? itemType,
}) async {
  int? mangaId;
  if (archiveId != null) {
    mangaId = archiveId;
  } else if (mangaM?.id != null) {
    mangaId = mangaM?.id;
  } else if (source == "local") {
    mangaId = (await mangaRepository.findLocalArchiveByName(getManga?.name))
        ?.id;
  }

  if (mangaId == null) {
    final incoming = getManga;
    final manga =
        mangaM ??
        Manga(
          customCoverImage: decodeDataImage(incoming?.imageUrl),
          imageUrl: decodeDataImage(incoming?.imageUrl) == null
              ? incoming?.imageUrl
              : null,
          name: (incoming?.name ?? '').trim(),
          genre: incoming?.genre?.map((e) => e.toString()).toList() ?? [],
          author: incoming?.author ?? "",
          status: incoming?.status ?? Status.unknown,
          description: incoming?.description ?? "",
          link: incoming?.link,
          source: source,
          lang: lang,
          lastUpdate: 0,
          itemType: itemType ?? ItemType.manga,
          artist: incoming?.artist ?? '',
          sourceId: sourceId,
        );
    if ((manga.name ?? '').isEmpty) {
      throw StateError('This item has no title to open');
    }
    final empty = await mangaRepository.isEmptyByLangNameSource(
      lang,
      manga.name,
      manga.source,
    );
    if (empty) {
      await mangaRepository.save(manga);
    }

    final foundMangas = await mangaRepository.findAllByLangNameSource(
      lang,
      manga.name,
      manga.source,
    );
    Manga? matchedManga;
    for (final foundManga in foundMangas) {
      if (foundManga.sourceId == null || foundManga.sourceId == sourceId) {
        matchedManga = foundManga;
        break;
      }
    }
    if (matchedManga == null) {
      await mangaRepository.save(manga);
      matchedManga = manga;
    }
    mangaId = matchedManga.id;
    if (mangaId == null) {
      throw StateError('Could not save this item');
    }
  }

  final mang = await mangaRepository.findByIdAsync(mangaId);
  if (mang == null) {
    throw StateError('Could not open this item');
  }
  if (mang.sourceId == null && !(mang.isLocalArchive ?? false)) {
    await mangaRepository.save(mang..sourceId = sourceId);
  }
  final settings = await settingsRepository.currentAsync;
  final exists =
      settings?.sortChapterList?.any((e) => e.mangaId == mangaId) ?? false;
  if (!exists && settings != null) {
    await settingsRepository.update(
      (s) => s
        ..sortChapterList = [
          ...(settings.sortChapterList ?? []),
          SortChapter()..mangaId = mangaId,
        ]
        ..chapterFilterBookmarkedList = [
          ...(settings.chapterFilterBookmarkedList ?? []),
          ChapterFilterBookmarked()..mangaId = mangaId,
        ]
        ..chapterFilterDownloadedList = [
          ...(settings.chapterFilterDownloadedList ?? []),
          ChapterFilterDownloaded()..mangaId = mangaId,
        ]
        ..chapterFilterUnreadList = [
          ...(settings.chapterFilterUnreadList ?? []),
          ChapterFilterUnread()..mangaId = mangaId,
        ],
    );
  }
  return mangaId;
}
