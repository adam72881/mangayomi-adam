import 'package:flutter_html/flutter_html.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/widgets/episode_cover_card.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

// Valgono anche i collegamenti salvati sulla 140. Il titolo non basta:
// un file singolo o un archivio non è un album.
final _filesterAlbum = RegExp(
  r'^https://filester\.(?:gg|me|si|sh)/f/[a-z0-9_-]+/?(?:[?#][^\s\\]*)?$',
  caseSensitive: false,
);
final _forumPhoto = RegExp(
  r'^https://(?:www\.)?goonbox\.cr/img/[a-z0-9_-]{1,128}/?(?:[?#][^\s\\]*)?$',
  caseSensitive: false,
);

/// Mostra i contenuti nell'ordine del messaggio.
class ForumPostBlocks extends StatelessWidget {
  const ForumPostBlocks({
    super.key,
    this.manga,
    required this.post,
    required this.translatedText,
    required this.onOpenVideo,
    required this.onOpenLink,
  });

  final Manga? manga;
  final MForumPost post;
  final String? translatedText;
  final void Function(String url) onOpenVideo;
  final void Function(String url) onOpenLink;

  @override
  Widget build(BuildContext context) {
    final content = <Widget>[];
    final media = <MForumBlock>[];
    final seenUrls = <String>{};
    void flushMedia() {
      if (media.isEmpty) return;
      final video = media.first.isVideo;
      content.add(
        _MediaGrid(
          items: List.of(media),
          manga: manga,
          onOpen: video ? onOpenVideo : onOpenLink,
        ),
      );
      media.clear();
    }

    if (translatedText != null) {
      content.add(Text(translatedText!, style: context.shiori.text.body));
    } else if (post.blocks.isEmpty) {
      if ((post.html ?? '').trim().isNotEmpty) {
        content.add(Html(data: post.html));
      } else if ((post.text ?? '').trim().isNotEmpty) {
        content.add(Text(post.text!, style: context.shiori.text.body));
      }
    }
    for (final stored in post.blocks) {
      final link = stored.url?.trim() ?? '';
      final oldLink =
          manga?.sourceId == simpcitySourceId && stored.type == 'link';
      final routed =
          (stored.type == 'folder' || stored.type == 'link') &&
          gofileForumPath(manga?.sourceId, link) != null;
      if (routed && (stored.thumbnailUrl ?? '').trim().isNotEmpty) {
        // Tieni affiancate le anteprime delle raccolte. Un album senza
        // immagine resta un tasto compatto, senza riquadri vuoti.
        if (media.isNotEmpty && media.last.type != 'folder') flushMedia();
        if (seenUrls.add(link)) {
          media.add(
            MForumBlock(
              type: 'folder',
              url: link,
              thumbnailUrl: stored.thumbnailUrl,
              title: stored.title,
            ),
          );
        }
        continue;
      }
      if (oldLink && _filesterAlbum.hasMatch(link)) {
        flushMedia();
        if (seenUrls.add(link)) {
          content.add(
            _MediaGrid(items: [stored], manga: manga, onOpen: onOpenLink),
          );
        }
        continue;
      }
      // Le pagine della 140 possono contenere ancora immagini singole.
      final legacyImage =
          isMediaForum(manga?.sourceId) &&
          stored.type == 'image' &&
          link.startsWith('https://');
      final block = legacyImage || (oldLink && _forumPhoto.hasMatch(link))
          ? MForumBlock(
              type: 'photo',
              url: link,
              thumbnailUrl: legacyImage ? link : stored.thumbnailUrl,
            )
          : stored;
      if ((block.isVideo || block.type == 'photo') &&
          (block.url ?? '').isNotEmpty) {
        if (media.isNotEmpty && media.last.type != block.type) flushMedia();
        if (seenUrls.add(block.url!)) media.add(block);
        continue;
      }
      if (translatedText != null &&
          (block.type == 'text' || block.type == 'quote')) {
        // Un testo è già stato tradotto, i collegamenti e i lettori no.
        for (final child in block.children) {
          if (child.type == 'text' || child.type == 'quote') continue;
          flushMedia();
          content.add(
            _Block(
              block: child,
              onOpenVideo: onOpenVideo,
              onOpenLink: onOpenLink,
            ),
          );
        }
        continue;
      }
      flushMedia();
      content.add(
        _Block(block: block, onOpenVideo: onOpenVideo, onOpenLink: onOpenLink),
      );
    }
    if (media.isNotEmpty && !media.last.isVideo) flushMedia();
    for (final item in post.attachments) {
      final url = item.url ?? '';
      if (item.isVideo && url.isNotEmpty && seenUrls.add(url)) {
        media.add(MForumBlock(type: 'video', url: url, title: item.name));
      }
    }
    flushMedia();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < content.length; i++) ...[
          if (i != 0) const SizedBox(height: ShioriSpace.s8),
          content[i],
        ],
      ],
    );
  }
}

class _MediaGrid extends StatelessWidget {
  const _MediaGrid({required this.items, required this.onOpen, this.manga});
  final Manga? manga;
  final List<MForumBlock> items;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = items.length == 1 || box.maxWidth < 245
          ? 1
          : box.maxWidth > 520
          ? 3
          : 2;
      // Le foto restano compatte anche quando la riga è dispari. Un video
      // isolato usa invece la larghezza della riga per mostrare il suo titolo.
      double widthAt(int i) {
        if (items.first.type == 'photo') {
          return (box.maxWidth - (columns - 1) * ShioriSpace.s8) / columns;
        }
        final left = items.length - (i ~/ columns) * columns;
        final count = left < columns ? left : columns;
        return (box.maxWidth - (count - 1) * ShioriSpace.s8) / count;
      }

      return Wrap(
        spacing: ShioriSpace.s8,
        runSpacing: ShioriSpace.s8,
        children: [
          for (var i = 0; i < items.length; i++)
            SizedBox(width: widthAt(i), child: _tile(context, items[i])),
        ],
      );
    },
  );

  Widget _tile(BuildContext context, MForumBlock video) {
    final image = video.thumbnailUrl ?? '';
    final filester =
        video.type == 'link' && _filesterAlbum.hasMatch(video.url ?? '');
    final folder = video.type == 'folder';
    final album = filester || folder;
    final title = filester ? 'Album Filester' : (video.title ?? '').trim();
    final parent = manga;
    final photo = video.type == 'photo';
    final preview = parent != null && isMediaForum(parent.sourceId)
        ? EpisodeCoverThumbnail(
            key: ValueKey(video.url),
            manga: parent,
            chapter: Chapter(
              mangaId: parent.id,
              name: title,
              url: video.url,
              kind: folder ? 'folder' : null,
              thumbnailUrl: video.thumbnailUrl,
            ),
            onOpenPhotoLink: photo ? () => onOpen(video.url!) : null,
          )
        : null;
    if (photo) {
      if (preview == null) {
        return TextButton(
          onPressed: () => onOpen(video.url!),
          child: const Text('Apri foto'),
        );
      }
      return Material(
        borderRadius: BorderRadius.circular(ShioriShape.cover),
        clipBehavior: Clip.antiAlias,
        child: preview,
      );
    }
    return Material(
      borderRadius: BorderRadius.circular(ShioriShape.cover),
      clipBehavior: Clip.antiAlias,
      color: Theme.of(context).colorScheme.surfaceContainerHighest
          .withValues(alpha: 1),
      child: InkWell(
        onTap: () => onOpen(video.url!),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (preview != null)
                    preview
                  else if (image.isNotEmpty)
                    cachedNetworkImage(
                      imageUrl: image,
                      width: double.infinity,
                      height: double.infinity,
                      fit: BoxFit.cover,
                      errorWidget: const SizedBox.shrink(),
                    ),
                  Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(ShioriSpace.s4),
                        child: Icon(
                          album
                              ? Symbols.folder_rounded
                              : Symbols.play_arrow_rounded,
                          fill: 1,
                          color: Colors.white,
                          size: ShioriSpace.s24,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(ShioriSpace.s8),
              child: Text(
                title.isNotEmpty
                    ? title
                    : album
                    ? 'Apri raccolta'
                    : 'Riproduci video',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.shiori.text.meta,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({
    required this.block,
    required this.onOpenVideo,
    required this.onOpenLink,
  });

  final MForumBlock block;
  final void Function(String url) onOpenVideo;
  final void Function(String url) onOpenLink;

  @override
  Widget build(BuildContext context) {
    final c = context.shiori.color;
    switch (block.type) {
      case 'quote':
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(ShioriSpace.s12),
          decoration: BoxDecoration(
            color: c.ink2,
            borderRadius: BorderRadius.circular(ShioriShape.card),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ((block.author ?? '').isNotEmpty)
                Text(block.author!, style: context.shiori.caption),
              if ((block.html ?? '').isNotEmpty)
                Html(data: block.html)
              else
                Text(
                  (block.text ?? '').replaceFirst(
                    RegExp(
                      r'\s*Click to expand\s*(?:\.{3}|…)?\s*$',
                      caseSensitive: false,
                    ),
                    '',
                  ),
                  style: context.shiori.text.body,
                ),
              for (final child in block.children)
                _Block(
                  block: child,
                  onOpenVideo: onOpenVideo,
                  onOpenLink: onOpenLink,
                ),
            ],
          ),
        );
      case 'image':
        final url = block.url ?? '';
        if (url.isEmpty) return const SizedBox.shrink();
        return cachedNetworkImage(
          imageUrl: url,
          width: double.infinity,
          height: null,
          fit: BoxFit.contain,
        );
      case 'video':
        if ((block.url ?? '').isEmpty) {
          return Text('Video non disponibile', style: context.shiori.caption);
        }
        return _MediaGrid(items: [block], onOpen: onOpenVideo);
      case 'folder':
      case 'link':
        final url = block.url ?? '';
        return ShioriButton.quiet(
          label: (block.title ?? block.text ?? url).trim().isEmpty
              ? url
              : (block.title ?? block.text ?? url),
          onPressed: url.isEmpty ? null : () => onOpenLink(url),
        );
      case 'spoiler':
        return _Spoiler(
          block: block,
          onOpenVideo: onOpenVideo,
          onOpenLink: onOpenLink,
        );
      case 'embed':
        final url = block.url ?? '';
        return ShioriListRow(
          title: (block.title ?? '').trim().isEmpty
              ? 'Contenuto incorporato'
              : block.title!,
          subtitle: url,
          onTap: url.isEmpty ? null : () => onOpenLink(url),
        );
      default:
        if ((block.html ?? '').isNotEmpty) return Html(data: block.html);
        return Text(block.text ?? '', style: context.shiori.text.body);
    }
  }
}

class _Spoiler extends StatefulWidget {
  const _Spoiler({
    required this.block,
    required this.onOpenVideo,
    required this.onOpenLink,
  });

  final MForumBlock block;
  final void Function(String url) onOpenVideo;
  final void Function(String url) onOpenLink;

  @override
  State<_Spoiler> createState() => _SpoilerState();
}

class _SpoilerState extends State<_Spoiler> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ShioriButton.quiet(
          label: _open ? 'Nascondi spoiler' : 'Mostra spoiler',
          onPressed: () => setState(() => _open = !_open),
        ),
        if (_open) ...[
          if ((widget.block.html ?? '').isNotEmpty)
            Html(data: widget.block.html)
          else
            Text(widget.block.text ?? '', style: context.shiori.text.body),
          for (final child in widget.block.children)
            _Block(
              block: child,
              onOpenVideo: widget.onOpenVideo,
              onOpenLink: widget.onOpenLink,
            ),
        ],
      ],
    );
  }
}
