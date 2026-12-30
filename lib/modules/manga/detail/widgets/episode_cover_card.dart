import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/episode_watch_progress.dart';
import 'package:mangayomi/modules/manga/download/download_page_widget.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Thumbnail URLs already resolved by getThumbnail, keyed by episode url.
final episodeThumbnailCache = <String, String>{};

/// Episode URLs whose getThumbnail call failed or returned nothing.
/// Kept for the session so scrolling does not repeat the call.
final episodeThumbnailMisses = <String>{};

/// Anime rows keep the thumbnail slot. Other entries show it only when a
/// thumbnail URL is already known, so manga chapters stay a compact row.
bool episodeShowsThumbnail(Chapter chapter, Manga manga) {
  if ((chapter.thumbnailUrl ?? '').trim().isNotEmpty) return true;
  if (episodeThumbnailCache.containsKey(chapter.url ?? '')) return true;
  return manga.itemType == ItemType.anime;
}

String episodeErrorLabel(String error) {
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

String episodeMetadataLine(Chapter chapter) {
  return [
    if ((chapter.resolution ?? '').trim().isNotEmpty)
      chapter.resolution!.trim(),
    if ((chapter.format ?? '').trim().isNotEmpty) chapter.format!.trim(),
    if ((chapter.author ?? '').trim().isNotEmpty) chapter.author!.trim(),
  ].join(' · ');
}

String? episodeReadingProgress(
  Chapter chapter,
  Manga manga,
  AppLocalizations l10n,
) {
  if (chapter.isRead == true) return null;
  final raw = chapter.lastPageRead ?? '';
  if (raw.isEmpty || raw == '1') return null;
  if (manga.itemType == ItemType.anime) {
    final ms = int.tryParse(raw);
    if (ms == null) return null;
    return l10n.episode_progress(
      Duration(milliseconds: ms).toString().substringBefore('.'),
    );
  }
  if (manga.itemType == ItemType.manga) return l10n.page(raw);
  final percent = ((double.tryParse(raw) ?? 0) * 100).toStringAsFixed(0);
  return l10n.page('$percent %');
}

const episodeListThumbWidth = 150.0;
const episodeListThumbHeight = 84.0;
const episodeCoverThumbHeight = 118.0;

/// Default episode row: a 16:9 thumbnail on the left and the title beside it.
class EpisodeListRow extends ConsumerWidget {
  const EpisodeListRow({
    super.key,
    required this.chapter,
    required this.manga,
    required this.title,
    required this.sourceExist,
    this.onRetry,
  });

  final Chapter chapter;
  final Manga manga;
  final String title;
  final bool sourceExist;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.shiori;
    final l10n = l10nLocalizations(context);
    final progress = l10n == null
        ? null
        : episodeReadingProgress(chapter, manga, l10n);
    final metadata = episodeMetadataLine(chapter);
    final hostSize = [
      if ((chapter.scanlator ?? '').trim().isNotEmpty)
        chapter.scanlator!.trim(),
      if ((chapter.downloadSize ?? '').trim().isNotEmpty)
        chapter.downloadSize!.trim(),
    ].join(' · ');
    final date = (chapter.dateUpload ?? '').trim().isEmpty
        ? ''
        : dateFormat(chapter.dateUpload!, ref: ref, context: context);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s16,
        vertical: ShioriSpace.s8,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EpisodeThumbFrame(
            chapter: chapter,
            manga: manga,
            width: episodeListThumbWidth,
            height: episodeListThumbHeight,
            radius: 10, // shiori: episode thumbnail corner from the list spec
            badge: episodeDurationLabel(chapter),
          ),
          const SizedBox(width: ShioriSpace.s12),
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
                if (hostSize.isNotEmpty)
                  Text(
                    hostSize,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.text.meta.copyWith(
                      color: tokens.color.fgMuted,
                    ),
                  ),
                if (date.isNotEmpty)
                  Text(
                    date,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.text.meta.copyWith(
                      color: tokens.color.fgMuted,
                    ),
                  ),
                if ((chapter.description ?? '').trim().isNotEmpty)
                  Text(
                    chapter.description!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.text.meta.copyWith(
                      color: tokens.color.fgMuted,
                    ),
                  ),
                if (metadata.isNotEmpty)
                  Text(
                    metadata,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.text.meta.copyWith(
                      color: tokens.color.fgMuted,
                    ),
                  ),
                if (progress != null)
                  Text(
                    progress,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.text.meta.copyWith(
                      color: tokens.color.fgMuted,
                    ),
                  ),
                if ((chapter.itemError ?? '').trim().isNotEmpty)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          episodeErrorLabel(chapter.itemError!.trim()),
                          style: tokens.text.meta.copyWith(
                            color: tokens.color.fgMuted,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: onRetry,
                        child: const Text('Riprova'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (chapter.isBookmarked == true)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s4),
              child: Icon(
                Symbols.bookmark_rounded,
                fill: 1,
                size: tokens.scaled(16),
                color: tokens.color.accentInk,
              ),
            ),
          if (!isTv && sourceExist && !(manga.isLocalArchive ?? false))
            ChapterPageDownload(chapter: chapter),
        ],
      ),
    );
  }
}

/// Full-width Copertine card with a medium thumbnail.
class EpisodeCoverCard extends ConsumerWidget {
  const EpisodeCoverCard({
    super.key,
    required this.chapter,
    required this.manga,
    required this.title,
    required this.sourceExist,
    this.onRetry,
  });

  final Chapter chapter;
  final Manga manga;
  final String title;
  final bool sourceExist;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.shiori;
    final l10n = l10nLocalizations(context);
    final progress = l10n == null
        ? null
        : episodeReadingProgress(chapter, manga, l10n);
    final metadata = episodeMetadataLine(chapter);
    final badge = [
      if (episodeDurationLabel(chapter).isNotEmpty)
        episodeDurationLabel(chapter),
      if ((chapter.downloadSize ?? '').trim().isNotEmpty)
        chapter.downloadSize!.trim(),
    ].join(' · ');
    final meta = [
      if ((chapter.scanlator ?? '').trim().isNotEmpty)
        chapter.scanlator!.trim(),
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
          EpisodeThumbFrame(
            chapter: chapter,
            manga: manga,
            height: episodeCoverThumbHeight,
            radius: 10, // shiori: episode thumbnail corner from the list spec
            badge: badge,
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
                    if ((chapter.description ?? '').trim().isNotEmpty)
                      Text(
                        chapter.description!.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tokens.text.meta.copyWith(
                          color: tokens.color.fgMuted,
                        ),
                      ),
                    if (metadata.isNotEmpty)
                      Text(
                        metadata,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tokens.text.meta.copyWith(
                          color: tokens.color.fgMuted,
                        ),
                      ),
                    if (progress != null)
                      Text(
                        progress,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tokens.text.meta.copyWith(
                          color: tokens.color.fgMuted,
                        ),
                      ),
                    if ((chapter.itemError ?? '').trim().isNotEmpty)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              episodeErrorLabel(chapter.itemError!.trim()),
                              style: tokens.text.meta.copyWith(
                                color: tokens.color.fgMuted,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: onRetry,
                            child: const Text('Riprova'),
                          ),
                        ],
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

/// Thumbnail with the duration badge and the watched progress bar.
class EpisodeThumbFrame extends StatelessWidget {
  const EpisodeThumbFrame({
    super.key,
    required this.chapter,
    required this.manga,
    required this.height,
    required this.radius,
    required this.badge,
    this.width,
  });

  final Chapter chapter;
  final Manga manga;
  final double? width;
  final double height;
  final double radius;
  final String badge;

  @override
  Widget build(BuildContext context) {
    final progress = episodeWatchFraction(chapter);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width ?? double.infinity,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            EpisodeCoverThumbnail(chapter: chapter, manga: manga),
            if (badge.isNotEmpty)
              Positioned(
                right: ShioriSpace.s4,
                bottom: progress == null ? ShioriSpace.s4 : ShioriSpace.s8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.scrim,
                    borderRadius: BorderRadius.circular(ShioriShape.badge),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: ShioriSpace.s4,
                      vertical: 2,
                    ),
                    child: Text(
                      badge,
                      style: context.shiori.text.meta.copyWith(
                        color: Colors
                            .white, // shiori: badge sits on the thumbnail scrim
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
                  color:
                      Colors.red, // shiori: watched progress on the thumbnail
                  backgroundColor: context.shiori.color.hairline,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shows the episode thumbnail, or a placeholder until one is known.
class EpisodeCoverThumbnail extends ConsumerStatefulWidget {
  const EpisodeCoverThumbnail({
    super.key,
    required this.chapter,
    required this.manga,
  });

  final Chapter chapter;
  final Manga manga;

  @override
  ConsumerState<EpisodeCoverThumbnail> createState() =>
      _EpisodeCoverThumbnailState();
}

class _EpisodeCoverThumbnailState extends ConsumerState<EpisodeCoverThumbnail> {
  String? _url;

  @override
  void initState() {
    super.initState();
    final existing = (widget.chapter.thumbnailUrl ?? '').trim();
    if (existing.isNotEmpty) {
      _url = existing;
      return;
    }
    final episodeUrl = widget.chapter.url ?? '';
    final cached = episodeThumbnailCache[episodeUrl];
    if (cached != null) {
      _url = cached;
      return;
    }
    if (episodeThumbnailMisses.contains(episodeUrl)) return;
    // Let the row paint first. The lookup runs after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final manga = widget.manga;
    final episodeUrl = widget.chapter.url ?? '';
    if (episodeUrl.isEmpty || manga.lang == null || manga.source == null) {
      return;
    }
    if (episodeThumbnailMisses.contains(episodeUrl)) return;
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
      if (trimmed.isEmpty) {
        episodeThumbnailMisses.add(episodeUrl);
        return;
      }
      episodeThumbnailCache[episodeUrl] = trimmed;
      if (!mounted) return;
      setState(() => _url = trimmed);
    } catch (_) {
      episodeThumbnailMisses.add(episodeUrl);
    }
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
    final manga = widget.manga;
    final headers = manga.source != null && manga.lang != null
        ? ref.watch(
            headersProvider(
              source: manga.source!,
              lang: manga.lang!,
              sourceId: manga.sourceId,
            ),
          )
        : null;
    return Image(
      image: coverProvider(
        url,
        headers: headers,
        sourceId: manga.sourceId,
        sourceName: manga.source,
        sourceLang: manga.lang,
      ),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}

/// Compact chapter row for entries that have no thumbnail.
class CompactChapterRow extends ConsumerWidget {
  const CompactChapterRow({
    super.key,
    required this.chapter,
    required this.manga,
    required this.title,
    required this.sourceExist,
    this.onRetry,
  });

  final Chapter chapter;
  final Manga manga;
  final String title;
  final bool sourceExist;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.shiori;
    final l10n = l10nLocalizations(context);
    final progress = l10n == null
        ? null
        : episodeReadingProgress(chapter, manga, l10n);
    final metadata = episodeMetadataLine(chapter);
    final date = (chapter.dateUpload ?? '').trim().isEmpty
        ? ''
        : dateFormat(chapter.dateUpload!, ref: ref, context: context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s16,
        vertical: ShioriSpace.s8,
      ),
      child: Row(
        children: [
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
                if ((chapter.description ?? '').trim().isNotEmpty)
                  Text(
                    chapter.description!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.text.meta.copyWith(
                      color: tokens.color.fgMuted,
                    ),
                  ),
                if (metadata.isNotEmpty || date.isNotEmpty || progress != null)
                  Text(
                    [
                      if (date.isNotEmpty) date,
                      if (metadata.isNotEmpty) metadata,
                      ?progress,
                      if ((chapter.scanlator ?? '').trim().isNotEmpty)
                        chapter.scanlator!.trim(),
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.text.meta.copyWith(
                      color: tokens.color.fgMuted,
                    ),
                  ),
                if ((chapter.itemError ?? '').trim().isNotEmpty)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          episodeErrorLabel(chapter.itemError!.trim()),
                          style: tokens.text.meta.copyWith(
                            color: tokens.color.fgMuted,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: onRetry,
                        child: const Text('Riprova'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (chapter.isBookmarked == true)
            Icon(
              Symbols.bookmark_rounded,
              fill: 1,
              size: tokens.scaled(16),
              color: tokens.color.accentInk,
            ),
          if (!isTv && sourceExist && !(manga.isLocalArchive ?? false))
            ChapterPageDownload(chapter: chapter),
        ],
      ),
    );
  }
}
