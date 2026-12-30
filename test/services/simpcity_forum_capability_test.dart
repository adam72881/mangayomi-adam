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
