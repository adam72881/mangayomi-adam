import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/utils/haptics.dart';
import 'package:flutter/services.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/modules/widgets/custom_extended_image_provider.dart';
import 'package:mangayomi/modules/widgets/progress_center.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:marquee/marquee.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/modules/manga/detail/providers/state_providers.dart';
import 'package:mangayomi/modules/manga/detail/widgets/chapter_swipe.dart';
import 'package:mangayomi/modules/manga/detail/widgets/episode_cover_card.dart';
import 'package:mangayomi/modules/manga/download/download_page_widget.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:shiori/shiori.dart';

class ChapterListTileWidget extends ConsumerWidget {
  final Chapter chapter;
  final Manga manga;
  final List<Chapter> chapterList;
  final List<Chapter> allChapters;
  final bool sourceExist;
  final bool coverMode;
  const ChapterListTileWidget({
    required this.chapterList,
    required this.chapter,
    required this.manga,
    required this.allChapters,
    required this.sourceExist,
    this.coverMode = false,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context)!;
    final isLongPressed = ref.watch(isLongPressedStateProvider);
    final tokens = context.shiori;
    final c = tokens.color;
    final title = chapterDisplayName(
      chapter,
      manga,
      l10n,
      byNumber: ref.watch(
        chapterNumberDisplayProvider.select((ids) => ids.contains(manga.id)),
      ),
    );

    return ChapterSwipe(
      chapter: chapter,
      enabled: !isLongPressed,
      // Built again by a swipe, which may have just marked it read.
      builder: (context) {
        final isRead = chapter.isRead!;
        // Read chapters step back; their metadata steps back further.
        final metaColor = isRead
            ? c.fgMuted.withValues(alpha: Alphas.secondary)
            : c.fgMuted;
        if (coverMode) {
          return Material(
            color: chapterList.contains(chapter)
                ? c.accent.withValues(alpha: Alphas.accentTint)
                : Colors.transparent,
            child: InkWell(
              onTap: () async => _handleInteraction(ref, context),
              onLongPress: () => _handleInteraction(ref),
              onSecondaryTap: () => _handleInteraction(ref),
              child: EpisodeCoverCard(
                chapter: chapter,
                manga: manga,
                title: title,
                sourceExist: sourceExist,
              ),
            ),
          );
        }
        return Material(
          color: chapterList.contains(chapter)
              ? c.accent.withValues(alpha: Alphas.accentTint)
              : (chapter.isFiller ?? false)
              ? c.accent.withValues(alpha: Alphas.tint)
              : Colors.transparent,
          child: InkWell(
            onTap: () async => _handleInteraction(ref, context),
            onLongPress: () => _handleInteraction(ref),
            onSecondaryTap: () => _handleInteraction(ref),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ShioriSpace.s16,
                vertical: ShioriSpace.s12,
              ),
              child: Row(
                children: [
                  // Unread chapters carry the accent down their edge, so the
                  // place to resume reads at a glance.
                  Container(
                    width: 3,
                    height: 40,
                    decoration: BoxDecoration(
                      color: isRead ? c.hairline : c.accent,
                      borderRadius: BorderRadius.circular(ShioriShape.pill),
                    ),
                  ),
                  const SizedBox(width: ShioriSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if ((chapter.thumbnailUrl ?? '').trim().isNotEmpty)
                              _thumbnailPreview(
                                context,
                                chapter.thumbnailUrl,
                                ref,
                              )
                            else
                              _MissingEpisodeThumbnail(
                                chapter: chapter,
                                manga: manga,
                              ),
                            if (chapter.isBookmarked!)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: ShioriSpace.s4,
                                ),
                                child: Icon(
                                  Symbols.bookmark_rounded,
                                  fill: 1,
                                  size: tokens.scaled(16),
                                  color: c.accentInk,
                                ),
                              ),
                            chapter.description != null
                                ? Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _buildTitle(title, context),
                                        Text(
                                          chapter.description!,
                                          style: tokens.text.meta.copyWith(
                                            color: metaColor,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  )
                                : Expanded(child: _buildTitle(title, context)),
                          ],
                        ),
                        if (_metadataLine(chapter).isNotEmpty)
                          Text(
                            _metadataLine(chapter),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tokens.text.meta.copyWith(color: metaColor),
                          ),
                        if ((chapter.itemError ?? '').isNotEmpty)
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _episodeErrorLabel(chapter.itemError!),
                                  style: tokens.text.meta.copyWith(
                                    color: metaColor,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    _handleInteraction(ref, context),
                                child: const Text('Riprova'),
                              ),
                            ],
                          ),
                        const SizedBox(height: 2),
                        DefaultTextStyle(
                          style: tokens.text.meta.copyWith(color: metaColor),
                          child: Row(
                            children: [
                              if (chapter.isFiller ?? false)
                                Row(
                                  children: [
                                    Icon(
                                      Symbols.label_rounded,
                                      fill: 1,
                                      size: tokens.scaled(16),
                                      color: c.accentInk,
                                    ),
                                    Text(
                                      " Filler ",
                                      style: tokens.text.meta.copyWith(
                                        color: c.accentInk,
                                      ),
                                    ),
                                  ],
                                ),
                              if ((manga.isLocalArchive ?? false) == false)
                                Text(
                                  chapter.dateUpload == null ||
                                          chapter.dateUpload!.isEmpty
                                      ? ""
                                      : dateFormat(
                                          chapter.dateUpload!,
                                          ref: ref,
                                          context: context,
                                        ),
                                ),
                              if (!chapter.isRead!)
                                if (chapter.lastPageRead!.isNotEmpty &&
                                    chapter.lastPageRead != "1")
                                  Row(
                                    children: [
                                      const Text(' · '),
                                      Text(
                                        manga.itemType == ItemType.anime
                                            ? l10n.episode_progress(
                                                Duration(
                                                      milliseconds: int.parse(
                                                        chapter.lastPageRead!,
                                                      ),
                                                    )
                                                    .toString()
                                                    .substringBefore("."),
                                              )
                                            : l10n.page(
                                                manga.itemType == ItemType.manga
                                                    ? chapter.lastPageRead!
                                                    : "${((double.tryParse(chapter.lastPageRead!) ?? 0) * 100).toStringAsFixed(0)} %",
                                              ),
                                      ),
                                    ],
                                  ),
                              if (chapter.scanlator?.isNotEmpty ?? false)
                                Row(
                                  children: [
                                    const Text(' · '),
                                    Text(chapter.scanlator!),
                                  ],
                                ),
                              if (chapter.downloadSize != null)
                                Row(
                                  children: [
                                    const Text(' · '),
                                    Text(chapter.downloadSize!),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!isTv &&
                      sourceExist &&
                      !(manga.isLocalArchive ?? false)) ...[
                    const SizedBox(width: ShioriSpace.s8),
                    ChapterPageDownload(chapter: chapter),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _handleInteraction(WidgetRef ref, [BuildContext? context]) {
    final isLongPressed = ref.read(isLongPressedStateProvider);
    if (isLongPressed) {
      // Shift-click range selection on desktop
      if (HardwareKeyboard.instance.isShiftPressed) {
        ref
            .read(chaptersListStateProvider.notifier)
            .selectRange(chapter, allChapters);
      } else {
        ref.read(chaptersListStateProvider.notifier).update(chapter);
      }
    } else {
      if (context != null) {
        final kind = chapter.kind ?? '';
        if (kind == 'folder' ||
            kind == 'album' ||
            kind == 'category' ||
            kind == 'profile') {
          unawaited(_openFolder(context));
          return;
        }
        chapter.pushToReaderView(context, ignoreIsRead: true);
      } else {
        selectionHaptic();
        ref.read(chaptersListStateProvider.notifier).update(chapter);
        ref.read(isLongPressedStateProvider.notifier).update(!isLongPressed);
      }
    }
  }

  Future<void> _openFolder(BuildContext context) async {
    final link = chapter.url?.trim() ?? '';
    if (link.isEmpty) return;
    final existing = mangaRepository.findByLinkAndItemType(
      link,
      manga.itemType,
    );
    final folder =
        existing ??
        Manga(
          name: chapter.name,
          link: link,
          imageUrl: chapter.thumbnailUrl,
          source: manga.source,
          lang: manga.lang,
          sourceId: manga.sourceId,
          itemType: manga.itemType,
          author: '',
          artist: '',
          genre: const [],
          status: Status.unknown,
          description: '',
          favorite: false,
        );
    if (existing == null) {
      await mangaRepository.save(folder);
    }
    if (!context.mounted || folder.id == null) return;
    await context.push('/manga-reader/detail', extra: folder.id);
  }

  String _episodeErrorLabel(String error) {
    return switch (error) {
      'deleted' => 'Episodio eliminato',
      'unavailable' => 'Episodio non disponibile',
      'unreachable' => 'Episodio non raggiungibile',
      'session' => 'Sessione scaduta',
      'unauthorized' => 'Accesso non autorizzato',
      'rateLimited' => 'Troppe richieste',
      'notLoaded' => 'Episodio non caricato',
      'unsupported' => 'Episodio non supportato',
      _ => error,
    };
  }

  String _metadataLine(Chapter chapter) {
    return [
      if ((chapter.duration ?? '').isNotEmpty) chapter.duration,
      if ((chapter.resolution ?? '').isNotEmpty) chapter.resolution,
      if ((chapter.downloadSize ?? '').isNotEmpty) chapter.downloadSize,
      if ((chapter.format ?? '').isNotEmpty) chapter.format,
      if ((chapter.author ?? '').isNotEmpty) chapter.author,
    ].whereType<String>().join(' · ');
  }

  Widget _buildTitle(String text, BuildContext context) {
    final tokens = context.shiori;
    final style = tokens.text.row.copyWith(
      color: chapter.isRead! ? tokens.color.fgMuted : tokens.color.fg,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final double availableWidth = constraints.maxWidth;
        if (availableWidth <= 0) return const SizedBox.shrink();
        final textPainter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: 1,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: availableWidth);

        final isOverflowing = textPainter.didExceedMaxLines;

        if (isOverflowing && availableWidth > 50) {
          return SizedBox(
            height: style.fontSize! * 1.45,
            child: Marquee(
              text: text,
              style: style,
              blankSpace: 40.0,
              velocity: 30.0,
              pauseAfterRound: const Duration(seconds: 1),
              startPadding: 10.0,
            ),
          );
        } else {
          return Text(text, style: style, overflow: TextOverflow.ellipsis);
        }
      },
    );
  }

  Widget _thumbnailPreview(
    BuildContext context,
    String? imageUrl,
    WidgetRef ref,
  ) {
    final imageProvider = CustomExtendedNetworkImageProvider(
      toImgUrl(imageUrl ?? ""),
    );
    // Decode the 50x65 preview at thumbnail resolution; the full-resolution
    // provider is only handed to the zoom dialog.
    final thumbnailProvider = coverProvider(
      toImgUrl(imageUrl ?? ""),
      headers: ref.watch(
        headersProvider(
          source: manga.source ?? '',
          lang: manga.lang ?? '',
          sourceId: manga.sourceId,
        ),
      ),
      sourceId: manga.sourceId,
      sourceName: manga.source,
      sourceLang: manga.lang,
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        end: ShioriSpace.s8,
        top: ShioriSpace.s4,
        bottom: ShioriSpace.s4,
      ),
      child: GestureDetector(
        onTap: () {
          _openImage(context, imageProvider);
        },
        child: SizedBox(
          width: 50,
          height: 65,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ShioriShape.cover),
              image: DecorationImage(
                image: thumbnailProvider,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openImage(BuildContext context, ImageProvider imageProvider) {
    showDialog(
      context: context,
      builder: (context) {
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: PhotoViewGallery.builder(
                  backgroundDecoration: const BoxDecoration(
                    color: Colors.transparent,
                  ),
                  itemCount: 1,
                  builder: (context, index) {
                    return PhotoViewGalleryPageOptions(
                      imageProvider: imageProvider,
                      minScale: PhotoViewComputedScale.contained,
                      maxScale: 2.0,
                    );
                  },
                  loadingBuilder: (context, event) {
                    return const ProgressCenter();
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Asks the extension for a thumbnail only when the row has none.
/// The folder page itself does not wait for this.
class _MissingEpisodeThumbnail extends StatefulWidget {
  const _MissingEpisodeThumbnail({required this.chapter, required this.manga});

  final Chapter chapter;
  final Manga manga;

  @override
  State<_MissingEpisodeThumbnail> createState() =>
      _MissingEpisodeThumbnailState();
}

class _MissingEpisodeThumbnailState extends State<_MissingEpisodeThumbnail> {
  String? _url;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final manga = widget.manga;
    if (manga.lang == null || manga.source == null) return;
    final source = getSource(
      manga.lang!,
      manga.source!,
      manga.sourceId,
      installedOnly: true,
    );
    if (source == null) return;
    try {
      final url = await getIsolateService.get<String?>(
        source: source,
        serviceType: 'getThumbnail',
        url: widget.chapter.url,
      );
      if (!mounted || url == null || url.trim().isEmpty) return;
      setState(() => _url = url.trim());
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final url = _url;
    if (url == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s8),
      child: SizedBox(
        width: 48,
        height: 65,
        child: Image(
          image: coverProvider(
            url,
            sourceId: widget.manga.sourceId,
            sourceName: widget.manga.source,
            sourceLang: widget.manga.lang,
          ),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
