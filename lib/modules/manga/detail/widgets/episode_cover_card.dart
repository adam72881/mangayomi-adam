import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/episode_watch_progress.dart';
import 'package:mangayomi/modules/manga/download/download_page_widget.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Thumbnail URLs already resolved by getThumbnail, keyed by episode url.
final episodeThumbnailCache = <String, String>{};

/// Full-width episode card for the Copertine list.
///
/// The row paints immediately with a placeholder. A missing thumbnail is
/// requested only after that first paint, and only for a row the list built.
class EpisodeCoverCard extends ConsumerWidget {
  const EpisodeCoverCard({
    super.key,
    required this.chapter,
    required this.manga,
    required this.title,
    required this.sourceExist,
  });

  final Chapter chapter;
  final Manga manga;
  final String title;
  final bool sourceExist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.shiori;
    final badge = (chapter.duration ?? '').trim().isNotEmpty
        ? chapter.duration!.trim()
        : (chapter.downloadSize ?? '').trim();
    final progress = episodeWatchFraction(chapter);
    final meta = [
      if ((chapter.scanlator ?? '').trim().isNotEmpty)
        chapter.scanlator!.trim(),
      if ((chapter.downloadSize ?? '').trim().isNotEmpty)
        chapter.downloadSize!.trim(),
      if ((chapter.dateUpload ?? '').trim().isNotEmpty)
        dateFormat(chapter.dateUpload!, ref: ref, context: context),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        ShioriSpace.s8,
        ShioriSpace.s16,
        ShioriSpace.s8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(ShioriShape.card),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  EpisodeCoverThumbnail(chapter: chapter, manga: manga),
                  if (badge.isNotEmpty)
                    Positioned(
                      right: ShioriSpace.s8,
                      bottom: progress == null
                          ? ShioriSpace.s8
                          : ShioriSpace.s12,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.scrim,
                          borderRadius: BorderRadius.circular(
                            ShioriShape.badge,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: ShioriSpace.s8,
                            vertical: ShioriSpace.s4,
                          ),
                          child: Text(
                            badge,
                            style: tokens.text.meta.copyWith(
                              color: Colors.white, // shiori: badge sits on the thumbnail scrim
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (progress != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        color: tokens.color.accent,
                        backgroundColor: tokens.color.hairline,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: ShioriSpace.s8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (chapter.isBookmarked == true)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: ShioriSpace.s4,
                    top: ShioriSpace.s4,
                  ),
                  child: Icon(
                    Symbols.bookmark_rounded,
                    fill: 1,
                    size: tokens.scaled(16),
                    color: tokens.color.accentInk,
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tokens.text.row.copyWith(
                        color: chapter.isRead == true
                            ? tokens.color.fgMuted
                            : tokens.color.fg,
                      ),
                    ),
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tokens.text.meta.copyWith(
                          color: tokens.color.fgMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (!isTv && sourceExist && !(manga.isLocalArchive ?? false))
                ChapterPageDownload(chapter: chapter),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shows the episode thumbnail, or a placeholder until one is known.
class EpisodeCoverThumbnail extends StatefulWidget {
  const EpisodeCoverThumbnail({
    super.key,
    required this.chapter,
    required this.manga,
  });

  final Chapter chapter;
  final Manga manga;

  @override
  State<EpisodeCoverThumbnail> createState() => _EpisodeCoverThumbnailState();
}

class _EpisodeCoverThumbnailState extends State<EpisodeCoverThumbnail> {
  String? _url;

  @override
  void initState() {
    super.initState();
    final existing = (widget.chapter.thumbnailUrl ?? '').trim();
    if (existing.isNotEmpty) {
      _url = existing;
      return;
    }
    final cached = episodeThumbnailCache[widget.chapter.url ?? ''];
    if (cached != null) {
      _url = cached;
      return;
    }
    // Let the row paint first. The lookup runs after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final manga = widget.manga;
    final episodeUrl = widget.chapter.url ?? '';
    if (episodeUrl.isEmpty || manga.lang == null || manga.source == null) {
      return;
    }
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
        url: episodeUrl,
      );
      final trimmed = url?.trim() ?? '';
      if (trimmed.isEmpty) return;
      episodeThumbnailCache[episodeUrl] = trimmed;
      if (!mounted) return;
      setState(() => _url = trimmed);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final url = _url;
    final placeholder = ColoredBox(
      color: context.shiori.color.ink2,
      child: Center(
        child: Icon(Symbols.image_rounded, color: context.shiori.color.fgMuted),
      ),
    );
    if (url == null || url.isEmpty) return placeholder;
    return Image(
      image: coverProvider(
        url,
        sourceId: widget.manga.sourceId,
        sourceName: widget.manga.source,
        sourceLang: widget.manga.lang,
      ),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}
