import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/extension_cache.dart';
import 'package:mangayomi/services/user_verification.dart';

// Il sorgente vive nel repository delle estensioni. Nessuna richiesta di rete:
// le risposte di prova passano dal vero parser HTML e dal runtime QuickJS.
const _path = String.fromEnvironment('SOCIALMEDIAGIRLS_SOURCE');
const _samples = String.fromEnvironment('SMG_PUBLIC_SAMPLES');
const _base = 'https://forums.socialmediagirls.com';
const _sourceId = 9284011658;

JsExtensionService _provider(String fixture) {
  final source = Source(
    id: _sourceId,
    name: 'SocialMediaGirls',
    lang: 'en',
    baseUrl: _base,
    sourceCode:
        '${File(_path).readAsStringSync()}\n'
        'SharedPreferences.prototype.get = () => "newest";\n$fixture',
  )..sourceCodeLanguage = SourceCodeLanguage.javascript;
  final service = JsExtensionService(source);
  addTearDown(service.dispose);
  return service;
}

void main() {
  if (_path.isEmpty) {
    test(
      'SocialMediaGirls: integrazione QuickJS',
      () {},
      skip: 'Impostare SOCIALMEDIAGIRLS_SOURCE per usare la sorgente reale.',
    );
    return;
  }
  setUp(() => extensionCache.clear(_sourceId));
  tearDown(() => extensionCache.clear(_sourceId));

  test(
    'Accedi: una sola finestra, poi conferma dal forum senza credenziali',
    () async {
      final provider = _provider(r'''
let signedIn = false;
let requests = 0;
Client.prototype.get = async function (url, headers, timeout, options) {
  requests++;
  if (url !== FORUM + '/' || headers.Cookie || options.retry !== false) throw Error('GET inattesa');
  const page = `<html data-template="forum_list" data-logged-in="${signedIn}">
    <body><span data-logged-in="true"></span></body></html>`;
  return {statusCode: 200, body: page};
};
Client.prototype.post = () => { throw Error('Non inviare credenziali'); };
''');
      expect(provider.supportsLogin(), isTrue);
      expect(provider.loginFields(), isEmpty);
      var prompts = 0;
      final saved = await afterUserVerification(
        initial: () => provider.login({}),
        prompt: (error) async {
          prompts++;
          expect(trustedVerificationUrl(error, _base, null), '$_base/login/');
          provider.runtime.evaluate('signedIn = true');
          return true;
        },
        retry: () => provider.login({}),
      );
      expect(saved, {'browserSession': true});
      expect(prompts, 1);
      expect(provider.runtime.evaluate('requests').stringResult, '2');
      expect(await provider.login({}), {'browserSession': true});
      expect(provider.runtime.evaluate('requests').stringResult, '3');
    },
  );

  test(
    'Se chiudo come ospite non risulto collegato e non riapro il sito',
    () async {
      final provider = _provider('''
Client.prototype.get = async () => ({statusCode: 200,
  body: '<html data-logged-in="false" data-template="forum_list"></html>'});
''');
      var prompts = 0;
      await expectLater(
        afterUserVerification(
          initial: () => provider.login({}),
          prompt: (_) async {
            prompts++;
            return true;
          },
          retry: () => provider.login({}),
        ),
        throwsA(predicate<Object>(needsUserVerification)),
      );
      expect(prompts, 1);
    },
  );

  test(
    'Lettura, segnaposto privati, link e paginazione tra due istanze',
    () async {
      const link = '/threads/guida.42/';
      const fixture = r'''
const richieste = [];
Client.prototype.get = async function(url) {
  richieste.push(url);
  const id = url.endsWith('page-2') ? '22' : '11';
  return {statusCode: 200, body: `<html data-template="thread_view" data-logged-in="false">
    <h1 class="p-title-value">Guida</h1>
    <article class="message--post" id="js-post-${id}" data-author="Ada">
      <time class="u-dt" data-timestamp="1710000000"></time>
      <article class="message-body"><div class="bbWrapper">Testo &amp; prova<br>
        <span class="hlfg-hidden-content hlfg-hidden-link"><a href="/login/" class="hlfg-login-link">Login</a></span>
        <span class="hlfg-hidden-content"><a href="/login/">Login</a></span>
        <div hidden><a href="https://example.invalid/hidden">Riservato</a></div>
        <blockquote class="bbCodeBlock--quote" data-quote="Autore">Citazione</blockquote>
        <a href="https://example.org/documentation">Guida</a>
        <video><source src="/media/prova.mp4"></video>
      </div></article>
    </article>
    <a class="pageNavSimple-el--last" href="/threads/guida.42/page-2">2</a>
  </html>`};
};
''';
      final provider = _provider(fixture);
      final detail = await provider.getDetail(link);
      expect(detail.hasDiscussion, isTrue);
      expect(detail.episodePage!.autoContinue, isFalse);
      expect(detail.chapters!.single.url, '$_base/media/prova.mp4');
      // Da ospite leggiamo solo la prima pagina e la più recente. Lo stesso
      // video su entrambe non deve produrre due episodi, né altre letture.
      expect(detail.episodePage!.pagesDone, 2);
      expect(detail.episodePage!.pagesTotal, 2);
      expect(detail.episodePage!.hasNextPage, isFalse);
      expect(
        provider.runtime.evaluate('richieste.join(",")').stringResult,
        '$_base$link,$_base${link}page-2',
      );
      // Il passaggio a Discussione riusa entrambe le pagine nella cache.
      final second = _provider(fixture);
      final page = (await second.getForumPosts(link, 1, null))!;
      expect(second.runtime.evaluate('richieste.length').stringResult, '0');
      expect(page.page, 2);
      expect(page.totalPages, 2);
      expect(page.cursor, '1');
      final post = page.posts.single;
      expect(post.author, 'Ada');
      expect(post.id, '22');
      expect(post.url, '$_base/posts/22/');
      expect(post.date, contains('mar 2024'));
      expect(post.dateUpload, '1710000000000');
      expect(post.text, contains('Testo & prova'));
      expect(post.text!.split('Accedi'), hasLength(2));
      expect(post.text, isNot(contains('Riservato')));
      expect(post.text, isNot(contains('Login')));
      expect(post.blocks.map((b) => b.type), [
        'text',
        'text',
        'quote',
        'link',
        'video',
      ]);
      expect(post.blocks.last.episodeId, detail.chapters!.single.id);
      expect(post.blocks[3].url, 'https://example.org/documentation');
      final end = (await second.getForumPosts(link, 1, page.cursor))!;
      expect(end.posts.single.id, '11');
      expect(end.hasNextPage, isFalse);
      expect(second.runtime.evaluate('richieste.length').stringResult, '0');
      // Dopo il primo utilizzo la pagina non deve rimanere bloccata in cache.
      final refreshed = (await second.getForumPosts(link, 2, 'goto'))!;
      expect(refreshed.page, 2);
      expect(refreshed.posts.single.id, '22');
      expect(
        second.runtime.evaluate('richieste.join(",")').stringResult,
        '$_base${link}page-2',
      );
    },
  );

  test(
    'Stesso cursore tra istanze, aggiornamento e ordinamento del forum',
    () async {
      const link = '/threads/guida.42/';
      const fixture = r'''
const visits = [];
let guest = false;
Client.prototype.get = async function(url) {
  const n = Number(url.split('page-')[1] || 1);
  visits.push(n);
  function message(i) {
    return `<article class="message--post" id="js-post-${n}${i}">
      <article class="message-body"><div class="bbWrapper">Messaggio ${i}
        ${i === 1 && n !== 3 ? `<video src="/media/clip${n}.mp4" poster="/data/poster${n}.jpg"></video>` : ''}
      </div></article></article>`;
  }
  return {statusCode: 200, body: `<html data-template="thread_view" data-logged-in="${!guest}" data-content-key="thread-42">
    <h1 class="p-title-value">Guida</h1>
    ${message(1)}${message(2)}
    <a class="pageNavSimple-el--last" href="/threads/guida.42/page-4">4</a>
  </html>`};
};
''';
      String visits(JsExtensionService service) =>
          service.runtime.evaluate('visits.join(",")').stringResult;
      final first = _provider(fixture);
      final opening = (await first.getDetail(link)).episodePage!;
      expect(opening.autoContinue, isTrue);
      expect(opening.pagesDone, 2);
      expect(opening.pagesTotal, 4);
      expect(opening.episodes.map((row) => row.url), [
        '$_base/media/clip4.mp4',
        '$_base/media/clip1.mp4',
      ]);
      expect(visits(first), '1,4');
      final next = _provider(fixture)..detailCursor = opening.cursor;
      final reopened = (await next.getDetail(link)).episodePage!;
      expect(visits(next), '4');
      final refresh = (await next.getEpisodes(link, 1, null))!;
      expect(refresh.resumeCursor, reopened.cursor);
      expect(visits(next), '4');
      final textOnly = (await next.getEpisodes(link, 2, refresh.cursor))!;
      expect(textOnly.episodes, isEmpty);
      expect(textOnly.pagesDone, 3);
      expect(textOnly.hasNextPage, isTrue);
      next.runtime.evaluate('guest = true');
      await expectLater(
        next.getEpisodes(link, 3, textOnly.cursor),
        throwsA(throwsAccessHint),
      );
      next.runtime.evaluate('guest = false');
      final end = (await next.getEpisodes(link, 3, textOnly.cursor))!;
      expect(end.pagesDone, 4);
      expect(end.hasNextPage, isFalse);
      expect(visits(next), '4,3,2,2');
      final discussion = (await next.getForumPosts(link, 1, null))!;
      expect(discussion.page, 4);
      expect(discussion.posts.map((post) => post.id), ['42', '41']);
      final clip = discussion.posts.last.blocks.last;
      expect(clip.episodeId, opening.episodes.first.id);
      expect(clip.thumbnailUrl, '$_base/data/poster4.jpg');
      expect((await next.getVideoList(clip.url!)).single.originalUrl, clip.url);
      expect((await next.getForumPosts(link, 3, discussion.cursor))!.page, 3);
      expect((await next.getForumPosts(link, 1, '1'))!.page, 1);
      next.runtime.evaluate(
        'SharedPreferences.prototype.get = () => "oldest"; void 0;',
      );
      final oldest = (await next.getForumPosts(link, 1, null))!;
      expect(oldest.page, 1);
      expect(oldest.cursor, '2');
      expect(oldest.posts.map((post) => post.id), ['11', '12']);
    },
  );

  test(
    'Cartella e foto native solo se il forum è abilitato dall’app',
    () async {
      const link = '/threads/guida.42/';
      const fixture = r'''
Client.prototype.get = async () => ({statusCode: 200, body: `
  <html data-template="thread_view" data-logged-in="false">
    <h1 class="p-title-value">Guida</h1>
    <article class="message--post" id="js-post-75" data-author="Ada">
      <article class="message-body"><div class="bbWrapper">
        <a href="https://gofile.io/d/Viaggio">Viaggio</a>
        <img class="bbImage" src="/media/monti.jpg">
        <a href="https://gofile.io.example.org/d/Viaggio">Sito esterno</a>
      </div></article>
    </article>
  </html>`});
''';
      final native = _provider(fixture);
      final detail = await native.getDetail(link);
      expect(detail.chapters!.single.kind, 'folder');
      expect(detail.chapters!.single.url, 'https://gofile.io/d/Viaggio');
      final modern = (await native.getForumPosts(link, 1, null))!;
      expect(modern.posts.single.blocks.map((b) => b.type), [
        'folder',
        'photo',
        'link',
      ]);
      extensionCache.clear(_sourceId);
      final released = _provider('''
mangayomi.features = mangayomi.features.filter(name => name !== 'forumMedia');
$fixture
''');
      final older = (await released.getForumPosts(link, 1, null))!;
      expect(older.posts.single.blocks.map((b) => b.type), [
        'link',
        'link',
        'link',
      ]);
      expect((await released.getDetail(link)).chapters, isEmpty);
    },
  );

  test(
    '138: la continuazione all’indietro non richiede la pagina iniziale',
    () async {
      const link = '/threads/guida.42/';
      final legacy = _provider(r'''
mangayomi.build = 138;
mangayomi.has = name => ['forumPosts', 'webview', 'login'].includes(name);
const visits = [];
DefaultExtension.prototype.thread = async function(link, number) {
  visits.push(number);
  return {link, number, last: 5, episodes: [], posts: [{id: String(number)}]};
};
''');
      final last = (await legacy.getForumPosts(link, 1, null))!;
      expect(last.page, 1);
      expect(last.posts.single.id, '5');
      final earlier = (await legacy.getForumPosts(link, 2, last.cursor))!;
      expect(earlier.posts.single.id, '4');
      expect(legacy.runtime.evaluate('visits.join(",")').stringResult, '1,5,4');
      expect(await legacy.getEpisodes(link, 1, null), isNull);
    },
  );

  test(
    'Una ricerca riservata non apre la verifica senza toccare Accedi',
    () async {
      final provider = _provider('''
Client.prototype.get = async () => ({statusCode: 403,
  body: '<html data-template="login" data-logged-in="false"></html>'});
''');
      await expectLater(
        provider.search('esempio', 1, []),
        throwsA(
          predicate<Object>(
            (e) => !needsUserVerification(e) && e.toString().contains('Accedi'),
          ),
        ),
      );
    },
  );

  test(
    'Ricerca: usa il modulo del forum e segue solo i risultati locali',
    () async {
      final provider = _provider(r'''
let submits = 0;
Client.prototype.get = async url => {
  if (url === FORUM + '/search/') return {statusCode: 200, body: `<html data-template="search_form" data-logged-in="true"><body>
    <form method="post" action="https://example.org/search/"><input name="keywords"></form>
    <form method="post" action="/search/prova"><input name="keywords"><input type="hidden" name="esterno" value="no"></form>
    </body></html>`};
  if (url === FORUM + '/search/20/') return {statusCode: 200,body: `<html data-template="search_results" data-logged-in="true"><body>
    <div class="contentRow"><div class="contentRow-title"><a href="/threads/esempio.14/">Risultato</a></div></div>
    </body></html>`};
  throw Error('Pagina inattesa');
};
Client.prototype.post = async (url, headers, body) => {
  if (url !== FORUM + '/search/prova' || body !== 'keywords=sole%20%26%20luna') throw Error('Modulo errato');
  submits++;
  return {statusCode:303,headers:{location:'/search/20/'}};
};
''');
      final results = await provider.search('sole & luna', 1, []);
      expect(results.list.single.link, '/threads/esempio.14/');
      expect(provider.runtime.evaluate('submits').stringResult, '1');
    },
  );

  test(
    '146 v2: distinguere un file Bunkr dal suo album senza aprire i link',
    () async {
      const path = '/threads/prova.7801/';
      final service = _provider(r'''
let calls = 0;
Client.prototype.get = async url => {
  calls++;
  if (url !== FORUM + '/threads/prova.7801/') throw Error('Lettura esterna non ammessa');
  return {statusCode: 200, body: `<html data-template="thread_view" data-logged-in="false">
  <body><article class="message--post" id="js-post-901"><article class="message-body"><div class="bbWrapper">
    <div class="bbCodeBlock--unfurl">
    <a href="https://bunkr.cr/">Bunkr</a>
    <a href="https://www.bunkr.cr/v/ProvaVideo">Collegamento</a>
    </div>
    <a href="https://www.bunkr.cr/f/ProvaVideo/">Replica</a>
    <a href="https://www.bunkr.cr:443/a/ProvaAlbum">Raccolta</a>
    <a href="https://www.bunkr.cr/f/Archivio.zip">Archivio</a>
    <a href="https://www.bunkr.cr/i/Immagine">Foto</a>
    <a href="https://www.bunkr.cr/f/Foto">Esempio.jpg</a>
    <a href="https://www.bunkr.cr.example.org/f/NonValido">Bunkr</a>
    <a href="https://www.bunkr.cr:8443/v/NonValido">Porta diversa</a>
    <a href="https://www.bunkr.cr/f/NonValido?session=demo">Pagina</a>
    <a href="/goto/link-confirmation/">https://bunkr.cr/f/DaConfermare</a>
    <div hidden><a href="https://bunkr.cr/f/NonVisibile">Non visibile</a></div>
    <a href="https://media.example.org/guarda">
      <video controls><source src="https://media.example.org/film.mp4" type="video/mp4"></video>
    </a>
    <a href="https://media.example.org/prova.mp4#t=1.5">Collegamento</a>
    <a href="https://media.example.org/guarda"><video src="https://altro.example.org/x.mp4"></video></a>
    <a href="https://media.example.org/file.mp4?session=demo">Solo link</a>
  </div></article></article></body></html>`};
};
''');
      final detail = await service.getDetail(path);
      final episodes = detail.episodePage!.episodes;
      final page = (await service.getForumPosts(path, 1, null))!;
      final blocks = page.posts.expand((post) => post.blocks).toList();
      final videos = blocks.where((block) => block.isVideo);
      final album = blocks.singleWhere((block) => block.type == 'folder');
      expect(videos, hasLength(3));
      expect(videos.map((b) => b.url).toSet(), {
        'https://bunkr.cr/f/ProvaVideo',
        'https://media.example.org/film.mp4',
        'https://media.example.org/prova.mp4',
      });
      expect(album.url, 'https://bunkr.cr/a/ProvaAlbum');
      expect(album.episodeId, 'folder:Bunkr:a:ProvaAlbum');
      expect(episodes, hasLength(4));
      for (final block in [...videos, album]) {
        final row = episodes.singleWhere((ep) => ep.url == block.url);
        expect(row.kind, block.type);
        expect(row.id, block.episodeId);
      }
      expect(
        blocks.any(
          (block) =>
              block.type == 'link' &&
              block.url == '$_base/goto/link-confirmation/',
        ),
        isTrue,
      );
      expect(service.runtime.evaluate('calls').stringResult, '1');
    },
  );

  test('144: da schede con logo e link visibili agli stessi episodi, senza altre richieste', () async {
    const thread = '/threads/prova.801/';
    final js = _provider(r'''
let letture = 0;
Client.prototype.get = async url => {
  if (url !== FORUM + '/threads/prova.801/') throw Error('Richiesta esterna non ammessa');
  letture++;
  return {statusCode: 200, body: `<html data-template="thread_view" data-logged-in="false">
  <body><article class="message--post" id="js-post-300"><article class="message-body"><div class="bbWrapper">
    <div class="bbCodeBlock--unfurl"><a href="https://turbo.cr/">Logo</a>
    <a href="https://turbo.cr/v/Prova">Video</a><img src="https://example.org/prova.jpg"></div>
    <a href="turbo.cr/embed/Prova">Stesso video</a>
    <div class="bbCodeBlock--unfurl"><a href="https://gofile.io/">Logo</a>
    <a href="https://gofile.io/d/Cartella">Album</a></div>
    <div hidden><a href="https://turbo.cr/v/Nascosto">Non visibile</a></div>
    <a href="/goto/link-confirmation/">https://turbo.cr/embed/DaConfermare</a>
  </div></article></article>
  <article class="message--post" id="js-post-301"><article class="message-body"><div class="bbWrapper">
    Secondo:https://filester.me/d/Secondo
  </div></article></article></body></html>`};
};
''');
    final scheda = await js.getDetail(thread);
    final righe = scheda.episodePage!.episodes;
    expect(righe, hasLength(3));
    expect(
      righe.where((e) => e.kind == 'folder').single.url,
      'https://gofile.io/d/Cartella',
    );
    final video = righe.where((e) => e.kind == 'video').toList();
    expect(video.first.name, startsWith('Video 2 · Pagina 1'));
    expect(video.last.name, startsWith('Video 1 · Pagina 1'));
    expect(video.last.thumbnailUrl, 'https://example.org/prova.jpg');
    final forum = (await js.getForumPosts(thread, 1, null))!;
    final blocchi = forum.posts.expand((p) => p.blocks).toList();
    expect(
      blocchi.where((b) => b.type == 'link').single.url,
      '$_base/goto/link-confirmation/',
    );
    expect(
      blocchi.where((b) => b.isVideo).map((b) => b.url),
      video.map((v) => v.url),
    );
    expect(js.runtime.evaluate('letture').stringResult, '1');
  });

  test('141: raccolte in Video e Discussione senza letture anticipate né conferme automatiche', () async {
    const thread = '/threads/viaggio.800/';
    const code = r'''
let calls = 0;
Client.prototype.get = async (url) => {
  calls++;
  if (url !== FORUM + '/threads/viaggio.800/') throw Error('Non aprire i servizi prima del tocco');
  return {statusCode: 200, body: `<html data-template="thread_view" data-logged-in="true">
  <article class="message--post" id="js-post-302"><article class="message-body"><div class="bbWrapper">
  <div class="bbCodeBlock--unfurl"><a href="https://gofile.io/d/Viaggio">Viaggio</a>
  <img src="https://example.org/anteprima.jpg"></div>
  <a href="https://bunkr.pk/a/Demo"><img src="https://example.org/album.jpg"></a>
  <a href="https://bunkr.cr/a/Demo">Stesso album</a>
  <br>https://gofile.io/d/Seconda<br>
  <a href="https://pixeldrain.com/l/Lista">Titolo</a>
  <a href="/goto/link-confirmation/">Collegamento</a>
  <a href="https://bunkr.pk/f/Video">Video</a>
  <a href="https://goonbox.cr/img/Demo">Immagine</a>
  <div class="bbCodeBlock--hide"><a href="https://gofile.io/d/Nascosta">Nascosta</a></div>
  </div></article></article></html>`};
};
''';
    extensionCache.clear(_sourceId);
    final js = _provider(code);
    final menu = await js.getFilterListAsync(context: {'filters': []});
    expect(menu.filters.length, greaterThanOrEqualTo(5));
    expect(js.runtime.evaluate('calls').stringResult, '0');
    final details = (await js.getDetail(thread)).episodePage!.episodes;
    expect(js.runtime.evaluate('calls').stringResult, '1');
    final rows = details.where((e) => e.kind == 'folder').toList();
    expect(rows.length, 4);
    expect(rows.where((e) => (e.thumbnailUrl ?? '').isNotEmpty).length, 2);
    final post = (await js.getForumPosts(thread, 1, null))!.posts.single;
    final folders = post.blocks.where((b) => b.type == 'folder');
    expect(folders.length, 4);
    expect(folders.map((b) => b.url).toSet(), rows.map((e) => e.url).toSet());
    expect(
      post.blocks.where((b) => b.isVideo).single.url,
      'https://bunkr.pk/f/Video',
    );
    expect(
      post.blocks.where((b) => b.type == 'link').single.url,
      '$_base/goto/link-confirmation/',
    );
    expect(
      post.blocks.where((b) => b.type == 'photo').single.url,
      'https://goonbox.cr/img/Demo',
    );
    // Il testo privato non è trasferito con la cache della scheda. Una sola
    // lettura per pannello, nessun accesso alle cartelle o alle conferme.
    expect(js.runtime.evaluate('calls').stringResult, '2');
  });

  test('Video e Discussione: file visibili e HLS in ordine, non link interni o privati', () async {
    const thread = '/threads/video.640/';
    const code = r'''
Client.prototype.get = async url => {
  if (url === FORUM + '/threads/video.640/') return {statusCode: 200, body: `
  <html data-template="thread_view" data-logged-in="true">
  <article class="message--post" id="js-post-10"><article class="message-body"><div class="bbWrapper">
  <video><source src="https://media.example.org/clip.mp4" type="video/mp4"></video>
  <a href="https://media.example.org/test/clip.webm">Secondo</a>
  <br>https://media.example.org/hls/master.m3u8<br>
  <a href="https://localhost/locale.mp4">Locale</a>
  <a href="https://127.0.0.1/file.mp4">Non esterno</a>
  <a href="https://media.example.org/login.mp4?session=demo">Riservato</a>
  <a href="/goto/link-confirmation/">Video.mp4</a>
  </div></article></article></html>`};
  if (url.endsWith('/hls/master.m3u8')) return {statusCode:200,body:'#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800,RESOLUTION=640x360\nsmall.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=1600,RESOLUTION=1280x720\n/large.m3u8'};
  throw Error('Richiesta inattesa');
};
''';
    extensionCache.clear(_sourceId);
    final js = _provider(code);
    final rows = (await js.getDetail(thread)).episodePage!.episodes;
    expect(rows.length, 3);
    final post = (await js.getForumPosts(thread, 1, null))!.posts.single;
    expect(post.blocks.where((b) => b.isVideo).length, 3);
    final videos = await js.getVideoList(
      'https://media.example.org/hls/master.m3u8',
    );
    expect(videos.map((v) => v.quality), ['720p', '360p']);
    expect(videos.first.url, 'https://media.example.org/large.m3u8');
    expect(videos.last.url, 'https://media.example.org/hls/small.m3u8');
    final mp4 = await js.getVideoList('https://media.example.org/clip.mp4');
    expect(mp4.single.originalUrl, 'https://media.example.org/clip.mp4');
  });

  test('SocialMediaGirls 140 e 141: pagina intera e lettori condivisi tra Video e Discussione', () async {
    const link = '/threads/prova.93/';
    const source = r'''
let calls = 0;
const viewed = [];
Client.prototype.get = async url => {
  if (!url.startsWith(FORUM + '/threads/')) throw Error('Non aprire gli host in anticipo');
  calls++;
  const n = Number(url.split('page-')[1] || 1);
  const rows = Array.from({length:20},(_,i) => {
    const blocks = [`<a class="link--external" href="https://turbo.cr/v/AA${n}">Primo.mp4 — turbo.cr</a>`,
      `<a href="https://turbo.cr/embed/AA${n}">Doppione</a>`,
      `<iframe src="https://turbo.cr/embed/BB${n}"></iframe>`,
      `<div class="bbCodeBlock--unfurl"><a href="https://filester.me/d/C${n}">Titolo.mp4</a></div>`,
      `<a href="https://filester.me/d/Zip">Archivio.zip</a>`,
      `<a href="https://imgbox.com/abc">&lt;img src=&quot;https://thumbs4.imgbox.com/f/test.jpg&quot;&gt;</a>`,
      `<a href="https://imagepond.net/item/a"><img src="https://media.imagepond.net/media/uno.jpeg"></a>`,
      `<a href="/goto/link-confirmation/">Collegamento</a>`,
      `<span class="hlfg-hidden-content"><a href="https://turbo.cr/embed/hidden">Nascosto</a></span>`];
    return `<article class="message--post" id="js-post-${n}0${i}"><article class="message-body"><div class="bbWrapper">${blocks[i] || 'Testo di prova'}</div></article></article>`;
  });
  return {statusCode:200,body:`<html data-template="thread_view" data-content-key="thread-93" data-logged-in="true"><body>${rows.join('')}
    <a class="pageNavSimple-el--last" href="/threads/prova.93/page-1173">1173</a></body></html>`};
};
DefaultExtension.prototype.turbo = async function(player) {
  viewed.push(player.url);
  return 'https://cdn.example.org/prova.mp4';
};
''';
    for (final modern in [false, true]) {
      extensionCache.clear(_sourceId);
      final js = _provider(
        source +
            (modern
                ? ''
                : '''
mangayomi.build = 140;
mangayomi.features = mangayomi.features.filter(f => f !== 'forumMedia');
'''),
      );
      final page = (await js.getDetail(link)).episodePage!;
      expect(page.episodes, hasLength(6));
      expect(page.pagesTotal, 1173);
      expect(page.pagesDone, 2);
      expect(js.runtime.evaluate('calls').stringResult, '2');
      final thread = (await js.getForumPosts(link, 1169, 'goto'))!;
      expect(thread.posts, hasLength(20));
      final clips = thread.posts
          .expand((p) => p.blocks)
          .where((b) => b.isVideo)
          .toList();
      expect(clips, hasLength(4));
      final pics = thread.posts
          .expand((p) => p.blocks)
          .where((b) => b.type == (modern ? 'photo' : 'image'));
      expect(pics, hasLength(2));
      expect(
        thread.posts
            .expand((p) => p.blocks)
            .any((b) => b.title?.startsWith('<img') ?? false),
        isFalse,
      );
      final next = (await js.getEpisodes(link, 2, page.cursor))!;
      expect(next.episodes, hasLength(3));
      expect(next.episodes.every((e) => e.url!.endsWith('1169')), isTrue);
      expect(js.runtime.evaluate('calls').stringResult, '3');
      expect(js.runtime.evaluate('viewed.length').stringResult, '0');
      final turbo = clips.firstWhere((b) => b.url!.contains('turbo.cr'));
      final files = await js.getVideoList(turbo.url!);
      expect(files.single.originalUrl, turbo.url);
      expect(files.single.url, 'https://cdn.example.org/prova.mp4');
    }
  });

  test('SocialMediaGirls: copertina della discussione, sezione e pagina successiva', () async {
    final js = _provider(r'''
const calls = [];
Client.prototype.get = async url => {
  const path = url.slice(FORUM.length);
  calls.push(path);
  if (path !== '/youtubers/' && path !== '/youtubers/page-2') throw Error('Sezione errata');
  const page = path.endsWith('page-2') ? '2':'1';
  return {statusCode:200,body:`<html data-template="forum_view" data-logged-in="true"><body>
    <div class="structItem--thread"><div class="structItem-iconContainer">
    <a class="avatar dtt-thread-thumbnail"><img src="https://media.imagepond.net/images/demo.jpg"></a></div>
    <div class="structItem-title"><a href="/threads/prova.5${page}/">Test</a></div></div>
    ${page === '1'? '<a class="pageNav-jump--next" href="/youtubers/page-2">2</a>' : ''}</body></html>`};
};
''');
    final filters = js
        .getFilterList()
        .filters
        .whereType<SelectFilter>()
        .toList();
    expect(filters.length, greaterThanOrEqualTo(5));
    final category = filters.singleWhere((f) => f.name == 'Categoria');
    final section = filters.singleWhere((f) => f.name == 'Sezione');
    expect(category.values, hasLength(9));
    expect(section.values, hasLength(30));
    section.state = section.values.indexWhere(
      (item) => item.value == '/youtubers/',
    );
    expect(section.state, greaterThan(0));
    final a = await js.getPopular(1, filters: filters);
    final b = await js.getLatestUpdates(2, filters: filters);
    expect(
      a.list.single.imageUrl,
      'https://media.imagepond.net/images/demo.jpg',
    );
    expect(a.hasNextPage, isTrue);
    expect(b.list.single.link, '/threads/prova.52/');
    expect(b.hasNextPage, isFalse);
    expect(js.runtime.evaluate('calls.length').stringResult, '2');
  });

  if (_samples.isNotEmpty) {
    test('Confronto facoltativo con pagine pubbliche già scaricate', () async {
      final samples = jsonDecode(File(_samples).readAsStringSync());
      final provider = _provider('''
const samples = ${jsonEncode(samples)};
Client.prototype.get = async function(url) {
  const pages = {
    '/': 'home', '/trending-threads/': 'popular', '/whats-new/posts/': 'latest',
    '/threads/forum-rules.14/': 'rules', '/threads/introducing-new-features.307732/': 'guide',
    '/search/': 'form'
  };
  const key = pages[url.slice(FORUM.length)];
  if (!key) throw Error('Pagina inattesa');
  return {statusCode: key === 'form' ? 403 : 200, body: samples[key]};
};
''');
      final home = await provider.getPopular(1);
      final latest = await provider.getLatestUpdates(1);
      expect(home.list.length, greaterThan(1));
      final filters = (await provider.getFilterListAsync()).filters
          .whereType<SelectFilter>();
      expect(
        filters.singleWhere((item) => item.name == 'Sezione').values.length,
        greaterThan(20),
      );
      expect(
        latest.list.where((item) => (item.imageUrl ?? '').isNotEmpty).length,
        greaterThan(5),
      );
      expect(latest.list.length, greaterThan(1));
      expect(latest.hasNextPage, isTrue);
      expect(latest.list.every((m) => m.link!.startsWith('/threads/')), isTrue);
      const rules = '/threads/forum-rules.14/';
      final detail = await provider.getDetail(rules);
      expect(detail.hasDiscussion, isTrue);
      final messages = (await provider.getForumPosts(rules, 1, null))!.posts;
      expect(messages.first.id, '34');
      final guide = (await provider.getForumPosts(
        '/threads/introducing-new-features.307732/',
        1,
        null,
      ))!.posts;
      expect(guide.any((post) => post.text!.contains('Accedi')), isTrue);
      expect(
        guide
            .expand((post) => post.blocks)
            .any((block) => block.url == '$_base/login/'),
        isFalse,
      );
      await expectLater(
        provider.search('guida', 1, []),
        throwsA(throwsAccessHint),
      );
    });
  }
}

final throwsAccessHint = predicate<Object>(
  (e) => e.toString().contains('Accedi'),
);
