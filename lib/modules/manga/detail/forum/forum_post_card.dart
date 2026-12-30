import 'package:flutter/services.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_post_blocks.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ForumPostCard extends StatelessWidget {
  const ForumPostCard({
    super.key,
    this.manga,
    required this.post,
    required this.translatedText,
    required this.onRetry,
    required this.onOpenVideo,
    required this.onOpenLink,
    required this.onJump,
    required this.onTranslate,
    required this.onRestore,
  });

  final Manga? manga;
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
    final author = (post.author ?? '').trim();
    final day = forumDateLabel(post.date ?? post.dateUpload);
    final avatar = CircleAvatar(
      radius: ShioriSpace.s16,
      backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
      foregroundColor: Theme.of(context).colorScheme.onSecondaryContainer,
      child: Text(author.isEmpty ? '?' : author.characters.first.toUpperCase()),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s12,
        ShioriSpace.s4,
        ShioriSpace.s12,
        ShioriSpace.s4,
      ),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainer
            .withValues(alpha: 1),
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(ShioriShape.card),
        child: InkWell(
          onLongPress: () => _showActions(context),
          child: Padding(
            padding: const EdgeInsets.all(ShioriSpace.s12),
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
                          errorWidget: avatar,
                        ),
                      )
                    else
                      avatar,
                    const SizedBox(width: ShioriSpace.s8),
                    Expanded(
                      child: Text(
                        author.isEmpty ? 'Utente' : author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.shiori.text.row.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (day.isNotEmpty)
                      Flexible(
                        fit: FlexFit.loose,
                        child: Text(
                          day,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.shiori.caption,
                        ),
                      ),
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
                      ShioriButton.secondary(
                        label: 'Riprova',
                        onPressed: onRetry,
                      ),
                    ],
                  )
                else
                  ForumPostBlocks(
                    manga: manga,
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
