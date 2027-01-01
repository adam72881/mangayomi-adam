import 'dart:io';

import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/extension_cache.dart';
import 'package:mangayomi/services/forum/forum_video.dart';
import 'package:mangayomi/services/http/m_client.dart' show isCloudflare;
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:media_kit/media_kit.dart';

import 'cases.dart';
import 'generated.dart';

JsExtensionService makeSource(int id, String name, String url, String script) {
  extensionCache.clear(id);
  final source = Source(
    id: id,
    name: name,
    lang: 'en',
    baseUrl: url,
    sourceCode: script,
  )..sourceCodeLanguage = SourceCodeLanguage.javascript;
  return JsExtensionService(source);
}

Future<void> readForum(Map<String, Object> result, bool update) async {
  final script = update ? candidate : social145;
  final tag = update ? 'nuova' : 'originale';
  final service = makeSource(
    9284011658,
    'SocialMediaGirls',
    'https://forums.socialmediagirls.com',
    '$script\n$threadFixture',
  );
  try {
    final detail = await service.getDetail(threadPath);
    final entries = detail.episodePage!.episodes;
    final page = (await service.getForumPosts(threadPath, 1, null))!;
    final messages = page.posts.map(socialForumPost).toList();
    final blocks = messages.expand((post) => post.blocks).toList();
    final videos = blocks.where((block) => block.isVideo).toList();
    final links = blocks.where((block) => block.type == 'link').toList();
    result['${tag}Episodi'] = entries.length;
    result['${tag}Video'] = videos.length;
    result['${tag}Link'] = links.length;
    result['${tag}Richieste'] = service.runtime
        .evaluate('fixtureCalls')
        .stringResult;
    verify(
      links.any(
        (link) => (link.url ?? '').contains('/goto/link-confirmation/'),
      ),
      'Conferma del forum',
    );
    verify(
      links.any((link) => (link.url ?? '').endsWith('/notizie')),
      'Pagina normale',
    );
    if (!update) {
      verify(entries.isEmpty && videos.isEmpty, 'Riproduzione difetto 1.0.4');
      return;
    }
    verify(
      entries.length == 2 && videos.length == 2,
      'Conteggio nuova estensione',
    );
    verify(
      entries.map((e) => e.url).toSet().containsAll(expectedVideos),
      'Episodi',
    );
    verify(
      videos.map((e) => e.url).toSet().containsAll(expectedVideos),
      'Video',
    );
    for (final episode in entries) {
      final sources = await service.getVideoList(episode.url!);
      verify(
        sources.length == 1 && sources.first.url == episode.url,
        'Collegamento al lettore',
      );
    }
    verify(result['${tag}Richieste'] == '1', 'Richieste aggiuntive');
  } finally {
    service.dispose();
  }
}

Future<void> readBunkr(Map<String, Object> result, bool update) async {
  final script = update ? candidate : social145;
  final tag = update ? 'nuova' : 'originale';
  final service = makeSource(
    9284011658,
    'SocialMediaGirls',
    'https://forums.socialmediagirls.com',
    '$script\n$bunkrFixture',
  );
  try {
    final detail = await service.getDetail(bunkrPath);
    final entries = detail.episodePage!.episodes;
    final discussion = (await service.getForumPosts(bunkrPath, 1, null))!;
    final blocks = discussion.posts
        .map(socialForumPost)
        .expand((post) => post.blocks)
        .toList();
    final clips = blocks.where((block) => block.isVideo).toList();
    final albums = blocks.where((block) => block.type == 'folder').toList();
    result['${tag}BunkrRighe'] = entries.length;
    result['${tag}BunkrFile'] = clips.length;
    result['${tag}BunkrAlbum'] = albums.length;
    verify(
      blocks.any(
        (block) =>
            block.type == 'link' &&
            (block.url ?? '').contains('/goto/link-confirmation/'),
      ),
      'Non sostituire conferme del forum',
    );
    verify(
      service.runtime.evaluate('fixtureCalls').stringResult == '1',
      'Unica richiesta al forum di prova',
    );
    if (!update) {
      verify(
        entries.isEmpty && clips.isEmpty && albums.isEmpty,
        'Caso Bunkr www nella 1.0.4',
      );
      return;
    }
    verify(
      entries.length == 2 && clips.length == 1 && albums.length == 1,
      'Una riga per ciascun elemento Bunkr distinto',
    );
    final clip = clips.single;
    final album = albums.single;
    verify(clip.url == 'https://bunkr.cr/f/ProvaVideo', 'File senza duplicati');
    verify(album.url == 'https://bunkr.cr/a/ProvaAlbum', 'Album separato');
    verify(
      gofileForumPath(socialMediaGirlsSourceId, album.url!) ==
          '/bk/bk~a~ProvaAlbum',
      'Navigazione interna album',
    );
    for (final item in [clip, album]) {
      final entry = entries.singleWhere((row) => row.url == item.url);
      verify(
        entry.id == item.episodeId && entry.kind == item.type,
        'Id e tipo condivisi fra Discussione e Video',
      );
    }
  } finally {
    service.dispose();
  }
}

Future<void> checkShows(Map<String, Object> result) async {
  final service = makeSource(
    7720431957,
    'Stripchat',
    'https://stripchat.com',
    '$strip145\n$stripFixture',
  );
  try {
    final detail = await service.getDetail('/Prova#id=12345');
    final episode = detail.chapters!.single;
    final videos = await service.getVideoList(episode.url!);
    result['tracceHLS'] = videos.length;
    verify(
      videos.single.url == 'https://media.example.org/demo/live/media.m3u8',
      'HLS pubblico',
    );
    verify(
      service.runtime.evaluate('fixtureCalls').stringResult == '2',
      'Master e variante',
    );
    service.runtime.evaluate('room.status = "private";');
    var denied = false;
    try {
      await service.getVideoList(episode.url!);
    } catch (_) {
      denied = true;
    }
    verify(
      denied && service.runtime.evaluate('fixtureCalls').stringResult == '2',
      'Accesso riservato',
    );
    result['riservatoEscluso'] = true;
  } finally {
    service.dispose();
  }
}

Future<void> localPlayback(Map<String, Object> result) async {
  final sample = File('${Directory.systemTemp.path}/sample.mp4');
  verify(await sample.exists(), 'Filmato locale mancante');
  MediaKit.ensureInitialized();
  final player = Player();
  try {
    final ready = player.stream.position.firstWhere(
      (p) => p.inMilliseconds > 40,
    );
    await player.setVolume(0);
    await player.open(Media(sample.uri.toString()));
    final position = await ready.timeout(const Duration(seconds: 18));
    result['lettorePosizioneMs'] = position.inMilliseconds;
    result['larghezzaFilmato'] = player.state.width ?? 0;
  } finally {
    await player.dispose();
  }
}

Future<void> main() => runChecks((report) async {
  report.addAll(compareHttp(isCloudflare));
  await readForum(report, false);
  await readForum(report, true);
  await readBunkr(report, false);
  await readBunkr(report, true);
  await checkShows(report);
  await localPlayback(report);
});
