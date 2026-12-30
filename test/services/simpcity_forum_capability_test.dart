import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_manga.dart';

import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/models/source.dart';

void main() {
  test('the runtime advertises the forumPosts capability', () {
    final source = File('lib/eval/javascript/js_advanced_api.dart')
        .readAsStringSync();
    expect(source, contains('"forumPosts"'));
  });

  test('getDetail hasDiscussion shows the discussion tab', () {
    final detail = MManga.fromJson({'name': 'Thread', 'hasDiscussion': true});
    expect(detail.hasDiscussion, isTrue);
    expect(MManga.fromJson({'name': 'Other'}).hasDiscussion, isFalse);
  });

  // Integrazione facoltativa con il sorgente reale, senza rete e senza credenziali.
  const percorso = String.fromEnvironment('SIMPCITY_SOURCE');
  test(
    '141: anteprime Filester e foto con il parser reale, solo la prima pagina',
    () async {
      final source = Source(
        id: 9284011652,
        name: 'SimpCity',
        lang: 'en',
        baseUrl: 'https://example.test',
        sourceCode:
            await File(percorso).readAsString() +
            r'''
let galleryVisits = 0;
DefaultExtension.prototype.external = async (album, url) => {
  galleryVisits++;
  if (url !== 'https://filester.me/f/Test') throw Error('Pagina inattesa');
  return `<button id="loadAllPagesBtn" data-total="15"></button>
    <div class="file-item" data-type="videos" onclick="window.location.href='/d/Demo'">
      <div class="file-preview"><img src="/covers/card.jpg"></div>
    </div>`;
};
Client.prototype.get = async () => ({statusCode:200,body:JSON.stringify({image:{original_url:'/original.jpg'}})});
''',
      )..sourceCodeLanguage = SourceCodeLanguage.javascript;
      final js = JsExtensionService(source);
      addTearDown(js.dispose);
      expect(
        await js.generatedThumbnail('https://filester.me/f/Test'),
        'https://filester.me/covers/card.jpg',
      );
      expect(
        await js.generatedThumbnail('https://goonbox.cr/img/Test'),
        'https://goonbox.cr/original.jpg',
      );
      expect(js.runtime.evaluate('galleryVisits').stringResult, '1');
    },
    skip: percorso.isEmpty,
  );
  test(
    '140: HTML con collegamenti adiacenti, una cartella, un video e un archivio',
    () async {
      final code = await File(percorso).readAsString();
      final source = Source(
        id: 9284011652,
        name: 'SimpCity',
        lang: 'en',
        baseUrl: 'https://example.test',
        sourceCode:
            code +
            r'''
const impl = DefaultExtension.prototype;
impl.readStore = () => '';
impl.loadProgress = () => null;
impl.oldestFirst = () => false;
impl.threadInfo = () => ({ name: 'Prova', genre: [], cover: 'https://example.test/generica.png' });
impl.updatePreviews = async () => {};
impl.page = async function() {
    this._viewer = '42';
    return new Document(`<article class="message--post" id="js-post-11"><time class="u-dt" data-timestamp="1710000000"></time>
      <article class="message-body"><div class="bbWrapper">
        <blockquote class="bbCodeBlock--quote">Testo citato Click to expand...</blockquote>
        <span><a href="https://goonbox.cr/img/prima"><img class="bbImage" src="https://example.test/prima.jpg"></a></span><span><a href="https://goonbox.cr/img/seconda">Pagina</a></span><br>
        <a class="link--external" href="https://gofile.io/d/Demo">Cartella</a>
        <a class="link--external" href="https://filester.me/d/Archivio">dati.zip</a>
        <a class="link--external" href="https://turbo.cr/v/demo">Video</a>
      </div></article></article>`);
};
impl.external = async () => '<video data-poster="https://example.test/video.jpg"></video>';
''',
      )..sourceCodeLanguage = SourceCodeLanguage.javascript;
      final js = JsExtensionService(source);
      addTearDown(js.dispose);
      const link = '/threads/prova.42/';
      final detail = await js.getDetail(link);
      final rows = detail.episodePage!.episodes;
      expect(rows, hasLength(2));
      expect(rows.first.kind, 'folder');
      expect(rows.first.url, 'https://gofile.io/d/Demo');
      expect(rows.last.name, 'Video 1 · Pagina 1 · Turbo');
      expect(rows.last.thumbnailUrl ?? '', isEmpty);
      final post = (await js.getForumPosts(link, 1, null))!.posts.single;
      expect(post.blocks.map((b) => b.type), [
        'quote',
        'photo',
        'photo',
        'folder',
        'link',
        'video',
      ]);
      expect(post.blocks.first.text, 'Testo citato');
      expect(post.blocks[1].thumbnailUrl, 'https://example.test/prima.jpg');
      expect(post.blocks[4].title, contains('Archivio ZIP'));
      expect(post.blocks.last.episodeId, rows.last.id);
      expect(
        await js.generatedThumbnail(rows.last.url!),
        'https://example.test/video.jpg',
      );
    },
    skip: percorso.isEmpty
        ? 'Richiede il sorgente SimpCity tramite SIMPCITY_SOURCE.'
        : false,
  );
  test('141: video senza classe, riquadri con anteprima e link visibili nei due pannelli', () async {
    final source = Source(
      id: 9284011652,
      name: 'SimpCity',
      lang: 'en',
      baseUrl: 'https://example.test',
      sourceCode:
          await File(percorso).readAsString() +
          r'''
const impl = DefaultExtension.prototype;
impl.readStore = () => '';
impl.loadProgress = () => null;
impl.oldestFirst = () => false;
impl.threadInfo = () => ({name: 'Pagina', genre: [], cover: ''});
impl.updatePreviews = async () => {};
impl.page = async function(){
  this._viewer = '42';
  return new Document(`<article class="message--post" id="js-post-125">
  <article class="message-body"><div class="bbWrapper">
    <iframe src="https://turbo.cr/embed/Prova"></iframe>
    <div class="bbCodeBlock--unfurl"><a href="https://gofile.io/d/Viaggio">Gofile</a></div>
    <div class="bbCodeBlock--unfurl"><a href="https://filester.si/d/Video">Viaggio.mp4</a>
    <img class="bbCodeBlockUnfurl-image" src="https://cdn.example.org/v.jpg"></div>
    <a href="https://pixeldrain.com/l/Lista">Lista</a>
    <video><source src="https://media.example.org/clip.webm"></video>
    <a href="https://media.example.org/clip.mp4">Film</a>
    <div class="bbCodeBlock--hide"><a href="https://media.example.org/escluso.mp4">Riservato</a></div>
  </div></article></article>`);
};
''',
    )..sourceCodeLanguage = SourceCodeLanguage.javascript;
    final service = JsExtensionService(source);
    addTearDown(service.dispose);
    const link = '/threads/guida.125/';
    final entries = (await service.getDetail(link)).episodePage!.episodes;
    final post = (await service.getForumPosts(link, 1, null))!.posts.single;
    final videos = post.blocks.where((b) => b.isVideo);
    expect(entries.length, 6);
    expect(entries.where((e) => e.kind == 'folder').length, 2);
    expect(videos.length, 4);
    expect(
      videos.where((b) => b.url!.contains('filester')).single.thumbnailUrl,
      'https://cdn.example.org/v.jpg',
    );
    expect(post.blocks.where((b) => b.type == 'folder').length, 2);
    expect(entries.any((e) => e.url!.contains('escluso')), isFalse);
    expect(
      (await service.getVideoList('https://media.example.org/clip.mp4'))
          .single
          .url,
      'https://media.example.org/clip.mp4',
    );
  }, skip: percorso.isEmpty);

  test(
    '139: SimpCity, passaggio tra due istanze QuickJS e pagine reali del forum',
    () async {
      const url = '/threads/prova.42/';
      final codice = await File(percorso).readAsString();
      final sorgente = Source(
        id: 42,
        name: 'SimpCity',
        lang: 'en',
        baseUrl: 'https://example.test',
        sourceCode:
            codice +
            r'''
const prova = DefaultExtension.prototype;
prova.readStore = () => '';
prova.loadProgress = () => null;
prova.oldestFirst = () => false;
prova.updatePreviews = async () => {};
prova.page = async function(path) {
  this._viewer = '42';
  const numero = path.includes('page-') ? Number(path.split('page-')[1]) : 1;
  if (!this.pagine) this.pagine = [];
  this.pagine.push(numero);
  return {
    select: selettore => {
      if (selettore.includes('pageNav')) return [{ attr: () => '/threads/prova.42/page-4' }];
      if (selettore === 'article.message--post') return [{ attr: () => 'js-post-' + numero }];
      return [];
    }
  };
};
prova.threadInfo = () => ({ name: 'Prova', section: 'Forum', genre: ['Forum'], cover: '' });
prova.postVideos = (_, numero) => [{
  player: { url: '/v/' + numero, name: 'Video', key: 'id-' + numero },
  page: numero, post: numero, position: 0, row: 1, timestamp: 1710000000 + numero
}];
prova.forumPost = (_, numero) => ({id: 'post-' + numero, text: 'Prova'});
''',
      )..sourceCodeLanguage = SourceCodeLanguage.javascript;
      String pagine(JsExtensionService js) =>
          js.runtime.evaluate('extention.pagine.join(",")').stringResult;
      final prima = JsExtensionService(sorgente);
      final scheda = await prima.getDetail(url);
      expect(scheda.hasDiscussion, isTrue);
      final dati = scheda.episodePage!;
      expect(dati.autoContinue, isTrue);
      expect(dati.pagesTotal, 4);
      expect(dati.pagesDone, 2);
      expect(dati.episodes.map((e) => e.url), ['/v/4', '/v/1']);
      expect(pagine(prima), '1,4');
      prima.dispose();

      final seconda = JsExtensionService(sorgente)..detailCursor = dati.cursor;
      addTearDown(seconda.dispose);
      final riaperta = (await seconda.getDetail(url)).episodePage!;
      expect(pagine(seconda), '4');
      final restanti = await seconda.getEpisodes(url, 2, riaperta.cursor);
      expect(restanti?.pagesDone, 3);
      expect(restanti?.episodes.single.url, '/v/3');
      expect(pagine(seconda), '4,3');
      final fine = await seconda.getEpisodes(url, 3, restanti?.cursor);
      expect(fine?.hasNextPage, isFalse);
      expect(fine?.pagesDone, 4);
      final discussione = await seconda.getForumPosts(url, 1, null);
      expect(discussione?.page, 4);
      expect(discussione?.cursor, '3');
      expect(
        (await seconda.getForumPosts(url, 3, discussione?.cursor))?.page,
        3,
      );
      expect((await seconda.getForumPosts(url, 1, '1'))?.page, 1);
    },
    skip: percorso.isEmpty
        ? 'Richiede il sorgente SimpCity tramite SIMPCITY_SOURCE.'
        : false,
  );
}
