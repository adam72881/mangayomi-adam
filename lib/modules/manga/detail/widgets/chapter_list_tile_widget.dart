import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/utils/haptics.dart';
import 'package:flutter/services.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/modules/manga/detail/providers/state_providers.dart';
import 'package:mangayomi/modules/manga/detail/widgets/chapter_swipe.dart';
import 'package:mangayomi/modules/manga/detail/widgets/episode_cover_card.dart';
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
            child: EpisodeListRow(
              chapter: chapter,
              manga: manga,
              title: title,
              sourceExist: sourceExist,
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
}
