import 'package:flutter/services.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_post_blocks.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ForumPostCard extends StatelessWidget {
  const ForumPostCard({
    super.key,
    required this.post,
    required this.translatedText,
    required this.onRetry,
    required this.onOpenVideo,
    required this.onOpenLink,
    required this.onJump,
    required this.onTranslate,
    required this.onRestore,
  });

  final MForumPost post;
  final String? translatedText;
  final VoidCallback onRetry;
  final void Function(String url) onOpenVideo;
  final void Function(String url) onOpenLink;
  final VoidCallback onJump;
  final VoidCallback onTranslate;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final unavailable = (post.error ?? '').trim().isNotEmpty;
    return InkWell(
      onLongPress: () => _showActions(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ShioriSpace.s16,
          vertical: ShioriSpace.s12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if ((post.avatar ?? '').isNotEmpty)
                  ClipOval(
                    child: cachedCompressedNetworkImage(
                      imageUrl: post.avatar!,
                      width: ShioriSpace.s32,
                      height: ShioriSpace.s32,
                      fit: BoxFit.cover,
                    ),
                  ),
                if ((post.avatar ?? '').isNotEmpty)
                  const SizedBox(width: ShioriSpace.s8),
                Expanded(
                  child: Text(
                    post.author ?? '',
                    style: context.shiori.text.row,
                  ),
                ),
                if ((post.date ?? '').isNotEmpty)
                  Text(post.date!, style: context.shiori.caption),
              ],
            ),
            const SizedBox(height: ShioriSpace.s8),
            if (unavailable)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Contenuto non disponibile',
                    style: context.shiori.text.body,
                  ),
                  const SizedBox(height: ShioriSpace.s8),
                  ShioriButton.secondary(label: 'Riprova', onPressed: onRetry),
                ],
              )
            else
              ForumPostBlocks(
                post: post,
                translatedText: translatedText,
                onOpenVideo: onOpenVideo,
                onOpenLink: onOpenLink,
              ),
            if (translatedText != null)
              Padding(
                padding: const EdgeInsets.only(top: ShioriSpace.s8),
                child: ShioriButton.quiet(
                  label: 'Mostra originale',
                  onPressed: onRestore,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showActions(BuildContext context) async {
    final video = post.videoUrl;
    await showShioriSheet<void>(
      context,
      title: post.author ?? 'Messaggio',
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ShioriListRow(
            title: 'Vai al messaggio',
            onTap: () {
              Navigator.pop(context);
              onJump();
            },
          ),
          ShioriListRow(
            title: 'Copia link',
            onTap: () async {
              Navigator.pop(context);
              final link = post.url ?? '';
              if (link.isEmpty) return;
              await Clipboard.setData(ClipboardData(text: link));
              botToast('Link copiato');
            },
          ),
          if (video != null)
            ShioriListRow(
              title: 'Apri video',
              onTap: () {
                Navigator.pop(context);
                onOpenVideo(video);
              },
            ),
          ShioriListRow(
            title: translatedText == null ? 'Traduci' : 'Mostra originale',
            onTap: () {
              Navigator.pop(context);
              if (translatedText == null) {
                onTranslate();
              } else {
                onRestore();
              }
            },
          ),
        ],
      ),
    );
  }
}
