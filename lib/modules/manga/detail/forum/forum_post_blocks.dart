import 'package:flutter_html/flutter_html.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Renders the ordered blocks of one post.
class ForumPostBlocks extends StatelessWidget {
  const ForumPostBlocks({
    super.key,
    required this.post,
    required this.translatedText,
    required this.onOpenVideo,
    required this.onOpenLink,
  });

  final MForumPost post;
  final String? translatedText;
  final void Function(String url) onOpenVideo;
  final void Function(String url) onOpenLink;

  @override
  Widget build(BuildContext context) {
    if (translatedText != null) {
      return Text(translatedText!, style: context.shiori.text.body);
    }
    if (post.blocks.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final block in post.blocks)
            Padding(
              padding: const EdgeInsets.only(bottom: ShioriSpace.s8),
              child: _Block(
                block: block,
                onOpenVideo: onOpenVideo,
                onOpenLink: onOpenLink,
              ),
            ),
        ],
      );
    }
    if ((post.html ?? '').trim().isNotEmpty) {
      return Html(data: post.html);
    }
    return Text(post.text ?? '', style: context.shiori.text.body);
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
        final url = block.url ?? '';
        return ShioriButton.secondary(
          label: (block.title ?? '').trim().isEmpty
              ? 'Apri video'
              : block.title!,
          onPressed: url.isEmpty ? null : () => onOpenVideo(url),
        );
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
