import 'package:flutter_html/flutter_html.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/widgets/episode_cover_card.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Renders the ordered blocks of one post.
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
      final photo = media.first.type == 'photo';
      content.add(
        _MediaGrid(
          items: List.of(media),
          manga: manga,
          onOpen: photo ? onOpenLink : onOpenVideo,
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
    for (final block in post.blocks) {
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
    if (media.isNotEmpty && media.last.type == 'photo') flushMedia();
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
      final width = (box.maxWidth - (columns - 1) * ShioriSpace.s8) / columns;
      return Wrap(
        spacing: ShioriSpace.s8,
        runSpacing: ShioriSpace.s8,
        children: [
          for (final item in items)
            SizedBox(width: width, child: _tile(context, item)),
        ],
      );
    },
  );

  Widget _tile(BuildContext context, MForumBlock video) {
    final image = video.thumbnailUrl ?? '';
    final title = (video.title ?? '').trim();
    final parent = manga;
    final photo = video.type == 'photo';
    final preview = parent?.sourceId == simpcitySourceId && parent != null
        ? EpisodeCoverThumbnail(
            key: ValueKey(video.url),
            manga: parent,
            chapter: Chapter(
              mangaId: parent.id,
              name: title,
              url: video.url,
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
        child: AspectRatio(aspectRatio: 1.2, child: preview),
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
                      child: const Padding(
                        padding: EdgeInsets.all(ShioriSpace.s4),
                        child: Icon(
                          Symbols.play_arrow_rounded,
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
                title.isEmpty ? 'Riproduci video' : title,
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
                Text(block.text ?? '', style: context.shiori.text.body),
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
