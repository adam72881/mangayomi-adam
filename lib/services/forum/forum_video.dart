import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/episode_pages.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

// Un vecchio blocco «link» non è necessariamente una pagina da aprire
// fuori dall'app. Accettare solo indirizzi interi e pubblici compatibili
// con i lettori dell'estensione. Non ricavare mai un URL dal testo, da una
// query di conferma o da un parametro di sessione.
final _socialPlayer = RegExp(
  r'^https://([a-z0-9.-]+)/([a-z]+)/([a-zA-Z0-9_-]{1,160}(?:\.[a-zA-Z0-9_-]+)*)/?$',
);
final _notVideo = RegExp(
  r'^(?:Archivio|File)\s|\.(?:zip|rar|7z|tar|gz|bz2|xz|pdf|png|jpe?g|webp|gif|avif|mp3|flac|wav|txt|exe|apk|iso)$',
  caseSensitive: false,
);

// I messaggi memorizzati prima del nuovo parser possono contenere
// ancora www o la porta HTTPS standard. Non cambiare altri host o percorsi.
final _bunkrAddress = RegExp(
  r'^https://(?:www\.)?(bunkr\.[a-z]+)(?::443)?(?=/[afv]/)',
  caseSensitive: false,
);

String _canonicalForumUrl(String url) {
  final address = _bunkrAddress.firstMatch(url);
  if (address == null) return url;
  final host = address[1]!.toLowerCase();
  if (!isForumBunkrHost(host)) return url;
  return 'https://$host${url.substring(address.end)}';
}

bool socialForumConfirmation(Uri uri) =>
    uri.scheme == 'https' &&
    uri.host == 'forums.socialmediagirls.com' &&
    uri.port == 443 &&
    uri.userInfo.isEmpty &&
    uri.path.startsWith('/goto/link-confir');

MForumBlock? socialForumMedia(String url, {String? title, String? thumbnail}) {
  if (url.length > 2048 || _notVideo.hasMatch((title ?? '').trim())) {
    return null;
  }
  final canonical = _canonicalForumUrl(url);
  final match = _socialPlayer.firstMatch(canonical);
  if (match == null || _notVideo.hasMatch(match[3]!)) return null;
  final host = match[1]!;
  final type = match[2]!;
  final code = match[3]!;
  final folder = gofileForumPath(socialMediaGirlsSourceId, canonical);
  String name;
  String path = type;
  if (folder != null) {
    name = folder.startsWith('/bk/')
        ? 'Bunkr'
        : folder.startsWith('/pd/')
        ? 'Pixeldrain'
        : 'Gofile';
  } else if (host == 'turbo.cr' &&
      const {'v', 'embed', 'd'}.contains(type) &&
      !code.contains('.')) {
    name = 'Turbo';
    path = 'embed';
  } else if (host == 'cyberdrop.cr' && const {'e', 'f'}.contains(type)) {
    name = 'Cyberdrop';
    path = 'e';
  } else if (const {
        'filester.me',
        'filester.gg',
        'filester.sh',
        'filester.si',
      }.contains(host) &&
      type == 'd') {
    name = 'Filester';
  } else if (const {'f', 'v'}.contains(type) && isForumBunkrHost(host)) {
    name = 'Bunkr';
    path = 'f';
  } else {
    return null;
  }
  final link = 'https://$host/$path/$code';
  return MForumBlock(
    type: folder == null ? 'video' : 'folder',
    episodeId: folder == null ? link : 'folder:$name:$path:$code',
    url: link,
    thumbnailUrl: thumbnail,
    title: folder == null ? 'Video · $name' : 'Cartella · $name',
  );
}

MForumPost socialForumPost(MForumPost post) {
  if (post.error != null) return post;
  var changed = false;
  final blocks = <MForumBlock>[];
  for (final block in post.blocks) {
    final media = block.type == 'link' || block.type == 'embed'
        ? socialForumMedia(
            block.url ?? '',
            title: block.title,
            thumbnail: block.thumbnailUrl,
          )
        : null;
    if (media != null) changed = true;
    blocks.add(media ?? block);
  }
  if (!changed) return post;
  return MForumPost.fromJson({
    ...post.toJson(),
    'blocks': [for (final block in blocks) block.toJson()],
  });
}

// Aggiorna solo il messaggio visibile dopo la scelta manuale nel browser.
// Non memorizzare la pagina di conferma o associarla ad altri messaggi.
MForumPost confirmedSocialForumPost(
  MForumPost post,
  String confirmation,
  MForumBlock media,
) {
  final page = Uri.tryParse(confirmation);
  if (post.error != null || page == null || !socialForumConfirmation(page)) {
    return post;
  }
  final matches = post.blocks.where(
    (block) => block.type == 'link' && block.url == confirmation,
  );
  // Alcuni post mostrano più pulsanti con lo stesso URL generico: in quel
  // caso il lettore si apre, ma non si può attribuire il file a un pulsante.
  if (matches.length != 1) return post;
  final chosen = matches.single;
  return MForumPost.fromJson({
    ...post.toJson(),
    'blocks': [
      for (final block in post.blocks)
        (block == chosen ? media : block).toJson(),
    ],
  });
}

// SocialMediaGirls dichiara gli stessi id in Discussione e in Video.
// Non avviare il lettore, non aprire album né considerare come episodi i
// normali collegamenti, le conferme del forum o il testo delle citazioni.
Future<void> syncSocialForumEpisodes({
  required Manga manga,
  required List<MForumPost> posts,
  required bool Function() stopped,
}) async {
  final id = manga.id;
  final link = manga.link;
  if (manga.sourceId != socialMediaGirlsSourceId ||
      id == null ||
      link == null ||
      link.isEmpty ||
      stopped()) {
    return;
  }
  final rows = <MChapter>[];
  final seen = <String>{};
  for (final post in posts) {
    if (post.error != null) continue;
    for (final block in post.blocks) {
      final key = block.episodeId?.trim() ?? '';
      final url = block.url?.trim() ?? '';
      if (key.isEmpty || url.isEmpty) continue;
      final folder =
          block.type == 'folder' &&
          gofileForumPath(manga.sourceId, url) != null;
      if (!folder && !block.isVideo) continue;
      final uri = Uri.tryParse(url);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment ||
          !seen.add(key)) {
        continue;
      }
      rows.add(
        MChapter(
          id: key,
          name: block.title ?? (folder ? 'Cartella' : 'Video'),
          url: url,
          dateUpload: post.dateUpload,
          thumbnailUrl: block.thumbnailUrl,
          kind: folder ? 'folder' : 'video',
          mediaType: folder ? null : 'video',
        ),
      );
    }
  }
  if (rows.isEmpty) return;
  await appendEpisodeRows(
    mangaId: id,
    link: link,
    sourceId: manga.sourceId,
    episodes: rows,
    stopped: stopped,
  );
}

/// Finds the episode whose URL matches [videoUrl], or stores one so the
/// existing player and video history use the same URL key as episodes.
///
/// The extension must return the same URL in the post and in the episode
/// list / `getVideoList` `originalUrl`.
Future<Chapter> chapterForForumVideo({
  required Manga manga,
  required String videoUrl,
  String? title,
  String? episodeId,
  String? thumbnailUrl,
  String? dateUpload,
}) async {
  final mangaId = manga.id;
  if (mangaId == null) {
    throw StateError('La discussione non è ancora stata salvata.');
  }
  final exact = chapterRepository.findByUrlAndMangaId(videoUrl, mangaId);
  if (exact != null) return exact..manga.value = manga;

  final existing = await chapterRepository.getAllByMangaIds([mangaId]);
  final key = videoUrl.getUrlWithoutDomain;
  for (final chapter in existing) {
    final url = chapter.url?.trim() ?? '';
    if (url.isEmpty) continue;
    final sameId =
        (episodeId ?? '').isNotEmpty && chapter.extensionId == episodeId;
    final relative =
        Uri.tryParse(url)?.hasAuthority == false ||
        Uri.tryParse(videoUrl)?.hasAuthority == false;
    if (sameId ||
        url == videoUrl ||
        (relative && url.getUrlWithoutDomain == key)) {
      return chapter..manga.value = manga;
    }
  }

  final now = DateTime.now().millisecondsSinceEpoch;
  final chapter = Chapter(
    name: (title ?? '').trim().isEmpty ? videoUrl : title,
    url: videoUrl,
    dateUpload: dateUpload ?? now.toString(),
    extensionId: episodeId,
    thumbnailUrl: thumbnailUrl,
    scanlator: '',
    mangaId: mangaId,
    updatedAt: now,
    kind: 'video',
    mediaType: 'video',
  )..manga.value = manga;
  // Riga e collegamento Isar devono essere scritti nella stessa transazione.
  await chapterRepository.putAllAndSaveLinks([chapter]);
  return chapter;
}
