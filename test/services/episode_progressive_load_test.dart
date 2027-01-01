// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/episode_page_store.dart';
import 'package:mangayomi/services/episode_pages.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/forum/forum_video.dart';
import 'package:mangayomi/services/isolate_cancel.dart';
import 'package:mangayomi/services/missing_cover_fetcher.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

MChapter _video(String id) =>
    MChapter(name: 'Video $id', url: '/v/$id', id: id);

void main() {
  late Directory directory;
  late Isar db;
  late PathProviderPlatform previousPaths;
  late Source source;
  late Manga manga;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = previous;
    }
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('episode-pages-');
    previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    db = await Isar.open(
      [
        MangaSchema,
        ChapterSchema,
        SettingsSchema,
        SourceSchema,
        UpdateSchema,
        HistorySchema,
        DownloadSchema,
      ],
      directory: directory.path,
      name: 'episode_pages',
    );
    app.isar = db;
    episodePageCursors.clear();
    episodePageLoads.clear();
    episodePageStore.file = File('${directory.path}/cursors.json');
    episodePageStore.memory.clear();
    source = Source(
      id: 1,
      name: 'Gofile',
      lang: 'en',
      isAdded: true,
      sourceCode: 'class DefaultExtension {}',
    );
    manga = Manga(
      id: 1,
      name: 'Album',
      sourceId: 1,
      source: 'Gofile',
      lang: 'en',
      link: '/album',
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      status: Status.ongoing,
      description: '',
      favorite: true,
    );
    db.writeTxnSync(() {
      db.settings.putSync(Settings());
      db.sources.putSync(source);
      db.mangas.putSync(manga);
    });
  });

  tearDown(() async {
    episodePageRequest = defaultEpisodePageRequest;
    episodePageCursors.clear();
    episodePageLoads.clear();
    await db.close(deleteFromDisk: true);
    await directory.delete(recursive: true);
    PathProviderPlatform.instance = previousPaths;
  });

  test('140: a parità di data i video usano pagina e numero, non l’ID di inserimento', () {
    manga.sourceId = simpcitySourceId;
    final rows = [
      for (final n in [13, 14, 9, 10, 11, 7])
        Chapter(
          id: 20 - n % 4 + n * 10,
          mangaId: manga.id,
          dateUpload: '1770000000000',
          name: 'Video $n · Pagina 464 · Turbo',
          url: '/v/$n',
          extensionId: 'sc:Turbo:$n',
        ),
      Chapter(
        id: 340,
        mangaId: manga.id,
        dateUpload: '1770000000000',
        name: 'Video 17 · Pagina 463 · Turbo',
        url: '/v/17',
        extensionId: 'sc:Turbo:17',
      ),
    ];
    final expected = [
      '/v/14',
      '/v/13',
      '/v/11',
      '/v/10',
      '/v/9',
      '/v/7',
      '/v/17',
    ];
    expect(
      manga.getSortedFilteredChapters(progressive: rows).map((e) => e.url),
      expected,
    );
    expect(
      manga
          .getSortedFilteredChapters(progressive: rows, oldestFirst: true)
          .map((e) => e.url),
      expected.reversed,
    );
  });

  test('139: una pagina inclusa nella scheda, ripresa a freddo e nuovo controllo dopo ore', () async {
    var reads = 0;
    var supplementary = 0;
    final container = ProviderContainer(
      overrides: [
        getDetailProvider.overrideWith((ref, args) async {
          reads++;
          return MManga.fromJson({
            'name': 'Album',
            'link': '/album',
            'hasDiscussion': true,
            'episodePage': {
              'episodes': [
                {
                  'name': 'Video 1',
                  'id': '1',
                  'url': '/v/1',
                  'dateUpload': '1000',
                },
                if (reads > 1)
                  {
                    'name': 'Video 2',
                    'id': '2',
                    'url': '/v/2',
                    'dateUpload': '2000',
                  },
              ],
              'autoContinue': true,
              'pagesDone': 1,
              'pagesTotal': 3,
              'hasNextPage': true,
              'partial': true,
              'cursor': 'primo',
              'nextDelayMs': 5000,
            },
          });
        }),
      ],
    );
    addTearDown(container.dispose);
    episodePageRequest =
        ({
          required url,
          required page,
          cursor,
          required source,
          required proxyServer,
          cancelToken,
        }) async {
          supplementary++;
          // Continuation keeps the saved cursor. Refresh asks with no cursor.
          expect(
            cursor,
            supplementary == 1
                ? 'primo'
                : supplementary == 2
                ? 'ultimo'
                : null,
          );
          return MEpisodePage(
            episodes: supplementary == 1 ? [] : [_video('1'), _video('3')],
            autoContinue: true,
            hasNextPage: supplementary == 1,
            cursor: supplementary == 1 ? 'ultimo' : 'finito',
            pagesDone: supplementary + 1,
            pagesTotal: 3,
            partial: supplementary == 1,
          );
        };
    Future<void> refresh(bool init) async {
      await container.refresh(
        updateMangaDetailProvider(
          mangaId: 1,
          isInit: init,
          showToast: false,
        ).future,
      );
    }

    Future<bool> more() =>
        loadNextEpisodePage(manga: manga, source: source, proxyServer: '');
    await refresh(true);
    expect(reads, 1);
    expect(supplementary, 0);
    expect(episodePageStore.get(1)?.nextDelayMs, 5000);
    final item = (await chapterRepository.getAllByMangaIds([1])).single;
    db.writeTxnSync(
      () => db.chapters.putSync(
        item
          ..isRead = true
          ..lastPageRead = '34',
      ),
    );
    await refresh(true);
    expect(reads, 1);
    expect(await more(), isTrue);
    expect(episodePageStore.get(1)?.pagesDone, 2);
    expect(episodePageStore.resumeFor(2, '/album'), isNull);
    expect(episodePageStore.resumeFor(1, '/altra'), isNull);
    expect(episodePageStore.resumeFor(1, '/album'), 'ultimo');
    final restarted = EpisodePageStore(file: episodePageStore.file);
    await Future.wait([restarted.load(), restarted.load()]);
    expect(restarted.get(1)?.pagesDone, 2);
    expect(restarted.get(1)?.cursor, 'ultimo');
    final old = DateTime.now()
        .subtract(const Duration(hours: 8))
        .millisecondsSinceEpoch;
    await episodePageStore.put(
      1,
      EpisodePageState.fromJson({
        ...restarted.get(1)!.toJson(),
        'startedAt': old,
        'checkedAt': old,
      }),
    );
    episodePageCursors.clear();
    await refresh(true);
    expect(reads, 2);
    expect(episodePageCursors[1]?.cursor, 'ultimo');
    expect(episodePageCursors[1]?.pagesDone, 2);
    expect(await more(), isFalse);
    await refresh(false);
    expect(reads, 3);
    expect(supplementary, 3);
    expect(episodePageCursors[1]?.cursor, 'finito');
    expect(episodePageCursors[1]?.hasNext, isFalse);
    final rows = await chapterRepository.getAllByMangaIds([1]);
    expect(rows.map((c) => c.url), unorderedEquals(['/v/1', '/v/2', '/v/3']));
    expect(rows.firstWhere((c) => c.extensionId == '1').lastPageRead, '34');
    expect(rows.firstWhere((c) => c.extensionId == '1').isRead, isTrue);
    expect(
      manga.getSortedFilteredChapters(progressive: rows).map((c) => c.url),
      ['/v/3', '/v/2', '/v/1'],
    );
    manga.favorite = false;
    await restoreEpisodePage(1, manga: manga);
    expect(episodePageCursors[1], isNull);
    expect(episodePageStore.get(1), isNull);
    expect(await chapterRepository.getAllByMangaIds([1]), hasLength(3));
  });

  test('139: nessuna pagina riavviata se il server restituisce ancora lo stesso cursore', () async {
    await rememberFirstEpisodePage(
      manga,
      MEpisodePage(
        episodes: [],
        autoContinue: true,
        hasNextPage: true,
        cursor: 'fermo',
        pagesDone: 6,
        pagesTotal: 174,
      ),
      isInit: true,
    );
    episodePageRequest =
        ({
          required url,
          required page,
          cursor,
          required source,
          required proxyServer,
          cancelToken,
        }) async => MEpisodePage(
          episodes: [],
          autoContinue: true,
          hasNextPage: true,
          cursor: 'fermo',
          pagesDone: 6,
          pagesTotal: 174,
        );
    await expectLater(
      loadNextEpisodePage(manga: manga, source: source, proxyServer: ''),
      throwsException,
    );
    expect(episodePageStore.get(1)?.failed, isTrue);
    expect(episodePageStore.get(1)?.cursor, 'fermo');
    expect(episodePageCursors[1]?.pagesDone, 6);
  });

  test('139: senza getEpisodes conserva getDetail; un errore reale non diventa una lista vuota', () async {
    var fail = false;
    // Come nell'app: nessun secondo tentativo implicito di Riverpod su un errore di rete.
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        getDetailProvider.overrideWith(
          (ref, args) async => MManga(
            name: 'Cartella',
            link: '/album',
            hasDiscussion: true,
            chapters: [_video('11')],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    episodePageRequest =
        ({
          required url,
          required page,
          cursor,
          required source,
          required proxyServer,
          cancelToken,
        }) async {
          if (fail) throw Exception('Verifica richiesta');
          return null;
        };
    final detail = updateMangaDetailProvider(
      mangaId: 1,
      isInit: false,
      showToast: false,
    );
    await container.read(detail.future);
    expect((await chapterRepository.getAllByMangaIds([1])).single.url, '/v/11');
    fail = true;
    await expectLater(
      container.refresh(detail.future),
      throwsA(predicate((e) => e.toString().contains('Verifica richiesta'))),
    );
    expect((await chapterRepository.getAllByMangaIds([1])).single.url, '/v/11');
  });

  test('139: QuickJS vede lo stato solo per la voce aperta e riceve il cursore originale', () async {
    source.sourceCode = '''
class DefaultExtension extends MProvider {
  async getDetail(url) {
    if (!mangayomi.has('episodesAutoContinue') || !mangayomi.has('episodeResume')) throw new Error('API assenti');
    if (mangayomi.isInLibrary('/diverso') || mangayomi.episodeResume('/diverso')) throw new Error('Scheda diversa');
    const first = await this.getEpisodes(url, 1, mangayomi.episodeResume(url));
    return { name: 'Prova', link: url, hasDiscussion: true, episodePage: first };
  }
  async getEpisodes(url, page, cursor) {
    if (!mangayomi.has('isInLibrary') || !mangayomi.isInLibrary(url)) throw new Error('Voce non salvata');
    return { episodes: [{name:'Video', id:'id-' + page, url: '/v/' + page}],
      autoContinue:true, hasNextPage: true, cursor: String(cursor) + '/' + page, pagesDone: page, pagesTotal: 3 };
  }
}
''';
    final js = JsExtensionService(source)..detailCursor = 'partenza';
    addTearDown(js.dispose);
    final info = await js.getDetail('/album');
    expect(info.episodePage?.cursor, 'partenza/1');
    expect(info.episodePage?.episodes.single.id, 'id-1');
    final next = await js.getEpisodes('/album', 2, info.episodePage?.cursor);
    expect(next?.cursor, 'partenza/1/2');
  });

  test(
    '143: Aggiorna non richiede due volte le novità con un cursore esplicito',
    () async {
      await rememberFirstEpisodePage(
        manga,
        MEpisodePage(
          episodes: [],
          hasNextPage: true,
          cursor: 'vecchio',
          pagesDone: 1,
          pagesTotal: 5,
          autoContinue: true,
        ),
        isInit: true,
      );
      var extra = 0;
      episodePageRequest =
          ({
            required url,
            required page,
            cursor,
            required source,
            required proxyServer,
            cancelToken,
          }) async {
            extra++;
            return null;
          };
      final container = ProviderContainer(
        overrides: [
          getDetailProvider.overrideWith(
            (ref, args) async => MManga(
              name: 'Album',
              link: '/album',
              hasDiscussion: true,
              episodePage: MEpisodePage(
                episodes: [_video('9')],
                autoContinue: true,
                hasNextPage: true,
                cursor: 'per-la-prima',
                resumeCursor: 'aggiornato',
                pagesDone: 2,
                pagesTotal: 5,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(
        updateMangaDetailProvider(
          mangaId: 1,
          isInit: false,
          showToast: false,
        ).future,
      );
      expect(extra, 0);
      expect(episodePageCursors[1]?.cursor, 'aggiornato');
      expect(episodePageCursors[1]?.pagesDone, 2);
      expect(
        (await chapterRepository.getAllByMangaIds([1])).single.url,
        '/v/9',
      );
    },
  );

  test('143: i post aggiungono episodi anche in pausa, senza doppioni né cambio di cursore', () async {
    const video = 'https://turbo.cr/embed/Prova';
    const folder = 'https://gofile.io/d/Raccolta';
    final post = socialForumPost(
      MForumPost.fromJson({
        'id': '7',
        'dateUpload': '1710000000000',
        'blocks': [
          {'type': 'link', 'url': video},
          {'type': 'video', 'url': video, 'episodeId': video},
          {
            'type': 'folder',
            'episodeId': 'folder:Gofile:d:Raccolta',
            'url': folder,
          },
          {
            'type': 'link',
            'title': 'file.mp4',
            'url': 'https://example.org/pagina',
          },
          {'type': 'photo', 'url': 'https://example.org/immagine.jpg'},
          {
            'type': 'quote',
            'blocks': [
              {
                'type': 'video',
                'url': 'https://example.org/non-inserire.mp4',
                'episodeId': 'altro',
              },
            ],
          },
          {
            'type': 'link',
            'url': 'https://forums.socialmediagirls.com/goto/link-confirmation',
          },
        ],
      }),
    );
    Future<void> add({bool stopped = false}) => syncSocialForumEpisodes(
      manga: manga,
      posts: [post],
      stopped: () => stopped,
    );
    await add();
    expect(db.chapters.countSync(), 0);
    manga.sourceId = socialMediaGirlsSourceId;
    await add(); // La discussione memorizzata non coincide ancora.
    expect(db.chapters.countSync(), 0);
    db.writeTxnSync(() => db.mangas.putSync(manga));
    await rememberFirstEpisodePage(
      manga,
      MEpisodePage(
        episodes: [],
        cursor: 'ancora',
        hasNextPage: true,
        autoContinue: false,
      ),
      isInit: true,
    );
    await add(stopped: true);
    expect(db.chapters.countSync(), 0);
    await add();
    final items = await chapterRepository.getAllByMangaIds([1]);
    expect(items, hasLength(2));
    final movie = items.singleWhere(isPlayableChapter);
    expect(movie.url, video);
    expect(movie.dateUpload, '1710000000000');
    expect(items.singleWhere(isFolderChapter).url, folder);
    db.writeTxnSync(
      () => db.chapters.putSync(
        movie
          ..isRead = true
          ..lastPageRead = '42',
      ),
    );
    await Future.wait([add(), add()]);
    expect(episodePageCursors[1]?.cursor, 'ancora');
    expect(episodePageCursors[1]?.hasNext, isTrue);
    expect(
      (await chapterForForumVideo(manga: manga, videoUrl: video)).id,
      movie.id,
    );
    episodePageRequest =
        ({
          required url,
          required page,
          cursor,
          required source,
          required proxyServer,
          cancelToken,
        }) async => MEpisodePage(
          episodes: [MChapter(id: video, url: video, name: 'Stesso video')],
        );
    await loadNextEpisodePage(manga: manga, source: source, proxyServer: '');
    final saved = await chapterRepository.getAllByMangaIds([1]);
    expect(saved, hasLength(2));
    expect(saved.singleWhere(isPlayableChapter).lastPageRead, '42');
    expect(manga.getSortedFilteredChapters(progressive: saved), hasLength(2));
  });

  // Prova di integrazione facoltativa: usa il vero JavaScript della copia
  // locale e il DOM dell'app. Solo l'HTML di prova è simulato. Nessuna rete.
  const sourceDir = String.fromEnvironment('SOURCES_DIR');
  if (sourceDir.isNotEmpty) {
    test(
      '143: SocialMediaGirls dal DOM a Discussione, Video e lettore interno',
      () async {
        const path = '/threads/322448/';
        final forum = Source(
          id: socialMediaGirlsSourceId,
          name: 'SocialMediaGirls',
          baseUrl: 'https://forums.socialmediagirls.com',
          lang: 'en',
          isAdded: true,
          sourceCode: File('$sourceDir/src/socialmediagirls.js')
              .readAsStringSync(),
        );
        final service = JsExtensionService.forDiagnosis(forum, (_) {});
        addTearDown(service.dispose);
        expect(service.supportsForumPosts(), isTrue);
        final response = service.runtime.evaluate(r'''
        let richiestePagina = 0;
        extention.client.get = async (url) => {
          if (!url.endsWith('/threads/322448/')) throw new Error('Richiesta non prevista');
          richiestePagina++;
          return {statusCode:200, body:`
            <html data-template="thread_view" data-logged-in="false" data-content-key="thread-322448">
              <body><h1 class="p-title-value">Discussione di prova</h1>
                <article class="message message--post" data-content="post-111" id="js-post-111">
                  <article class="message-body"><div class="bbWrapper">
                    <img class="smilie smilie--emoji" src="https://media.example.org/emoji.png" alt=":)">
                    <a href="https://media.example.org/archivio/film.mp4">Film</a>
                    <a href="https://gofile.io/d/Raccolta">Cartella</a>
                    <span class="hlfg-hidden-content hlfg-hidden-link">
                      <a class="hlfg-login-link" href="/login/">Accedi</a>
                    </span>
                  </div></article>
                </article>
                <article class="message message--post" id="js-post-112">
                  <article class="message-body"><div class="bbWrapper">
                    <a href="/goto/link-confirmation">film.mp4</a>
                  </div></article>
                </article>
              </body>
            </html>`};
        };
        void 0;
      ''');
        expect(response.isError, isFalse);
        final detail = await service.getDetail(path);
        final episodes = detail.episodePage!.episodes;
        expect(
          episodes.map((e) => e.kind),
          unorderedEquals(['video', 'folder']),
        );
        expect(detail.description, contains('Accedi'));
        expect(detail.imageUrl, isEmpty);
        final discussion = (await service.getForumPosts(path, 1, null))!;
        expect(discussion.posts, hasLength(2));
        final blocks = discussion.posts.expand((post) => post.blocks);
        expect(blocks.where((b) => b.isVideo), hasLength(1));
        expect(blocks.where((b) => b.type == 'photo'), isEmpty);
        expect(
          blocks.where((b) => b.type == 'link').single.title,
          contains('conferma'),
        );
        final video = blocks.singleWhere((b) => b.isVideo);
        expect(
          episodes.singleWhere((e) => e.kind == 'video').id,
          video.episodeId,
        );
        final streams = await service.getVideoList(video.url!);
        expect(streams.single.url, video.url);
        expect(service.runtime.evaluate('richiestePagina').stringResult, '1');
      },
    );
  }

  test('139: video dalla Discussione prima degli episodi, poi stessa cronologia e URL', () async {
    final chapter = await chapterForForumVideo(
      manga: manga,
      videoUrl: '/v/11',
      title: 'Prova',
      episodeId: '11',
      thumbnailUrl: 'https://example.test/11.png',
    );
    expect(chapter.id, isNotNull);
    db.writeTxnSync(
      () => db.chapters.putSync(
        chapter
          ..isRead = true
          ..lastPageRead = '16',
      ),
    );
    final stored = await chapterForForumVideo(
      manga: manga,
      videoUrl: '/v/11',
      episodeId: '11',
    );
    expect(stored.id, chapter.id);
    expect(stored.manga.value?.id, manga.id);
    await rememberFirstEpisodePage(
      manga,
      MEpisodePage(
        episodes: [],
        cursor: '2',
        hasNextPage: true,
        autoContinue: true,
      ),
      isInit: true,
    );
    episodePageRequest =
        ({
          required url,
          required page,
          cursor,
          required source,
          required proxyServer,
          cancelToken,
        }) async => MEpisodePage(
          episodes: [_video('11'), _video('12')],
          cursor: '3',
          hasNextPage: false,
          autoContinue: true,
        );
    await loadNextEpisodePage(manga: manga, source: source, proxyServer: '');
    final rows = await chapterRepository.getAllByMangaIds([1]);
    expect(rows, hasLength(2));
    expect(
      rows.singleWhere((row) => row.extensionId == '11').lastPageRead,
      '16',
    );
  });

  test('139: salva le righe valide ma riprova la pagina con album incompleto una sola volta su richiesta', () async {
    await rememberFirstEpisodePage(
      manga,
      MEpisodePage(
        episodes: [],
        cursor: 'due',
        hasNextPage: true,
        autoContinue: true,
      ),
      isInit: true,
    );
    var attempts = 0;
    episodePageRequest =
        ({
          required url,
          required page,
          cursor,
          required source,
          required proxyServer,
          cancelToken,
        }) async {
          attempts++;
          expect(cursor, 'due');
          return MEpisodePage(
            episodes: [_video('3'), if (attempts > 1) _video('4')],
            cursor: 'tre',
            autoContinue: true,
            pageError: attempts == 1 ? 'Album incompleto' : null,
          );
        };
    await expectLater(
      loadNextEpisodePage(manga: manga, source: source, proxyServer: ''),
      throwsException,
    );
    expect(await chapterRepository.getAllByMangaIds([1]), hasLength(1));
    expect(episodePageCursors[1]?.cursor, 'due');
    expect(episodePageCursors[1]?.failed, isTrue);
    expect(attempts, 1);
    await loadNextEpisodePage(manga: manga, source: source, proxyServer: '');
    expect(attempts, 2);
    expect(episodePageCursors[1]?.failed, isFalse);
    expect(await chapterRepository.getAllByMangaIds([1]), hasLength(2));
  });

  test('first page lands before a slow later page, then more append', () async {
    final page2 = Completer<MEpisodePage>();
    var page2Started = false;
    episodePageRequest =
        ({
          required url,
          required page,
          cursor,
          required source,
          required proxyServer,
          cancelToken,
        }) async {
          if (page == 1) {
            return MEpisodePage(
              episodes: [_video('1'), _video('2')],
              hasNextPage: true,
              cursor: '2',
            );
          }
          page2Started = true;
          return page2.future;
        };

    final container = ProviderContainer(
      overrides: [
        getDetailProvider.overrideWith(
          (ref, args) async => MManga(name: 'Album', link: '/album'),
        ),
      ],
    );
    addTearDown(container.dispose);

    final refresh = container.read(
      updateMangaDetailProvider(
        mangaId: 1,
        isInit: false,
        showToast: false,
      ).future,
    );
    await refresh.timeout(const Duration(seconds: 5));

    var stored = await chapterRepository.getAllByMangaIds([1]);
    expect(stored.map((c) => c.url).toSet(), {'/v/1', '/v/2'});
    expect(episodePageCursors[1]?.hasNext, isTrue);
    expect(page2Started, isFalse);

    final loadingMore = loadNextEpisodePage(
      manga: manga,
      source: source,
      proxyServer: '',
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(page2Started, isTrue);
    stored = await chapterRepository.getAllByMangaIds([1]);
    expect(stored, hasLength(2));

    page2.complete(
      MEpisodePage(
        episodes: [_video('2'), _video('3')],
        hasNextPage: false,
        cursor: null,
      ),
    );
    expect(await loadingMore, isFalse);
    stored = await chapterRepository.getAllByMangaIds([1]);
    expect(stored.map((c) => c.url).toSet(), {'/v/1', '/v/2', '/v/3'});
    final appended = stored.firstWhere((c) => c.url == '/v/3');
    appended.manga.loadSync();
    expect(appended.manga.value?.id, 1);
  });

  test('a failed next page is reported and keeps the saved cursor', () async {
    episodePageCursors[1] = (
      page: 1,
      cursor: '2',
      hasNext: true,
      partial: true,
      pagesDone: 1,
      pagesTotal: 3,
      failed: false,
    );
    episodePageRequest =
        ({
          required url,
          required page,
          cursor,
          required source,
          required proxyServer,
          cancelToken,
        }) async {
          throw Exception('LiveCamRips page failed');
        };
    await expectLater(
      loadNextEpisodePage(manga: manga, source: source, proxyServer: ''),
      throwsA(
        isA<Exception>().having(
          (error) => error.toString(),
          'message',
          contains('LiveCamRips page failed'),
        ),
      ),
    );
    expect(episodePageCursors[1]?.page, 1);
    expect(episodePageCursors[1]?.hasNext, isTrue);
    expect(episodePageCursors[1]?.failed, isTrue);
  });

  test(
    'refresh adds a new video without duplicating or clearing watched',
    () async {
      db.writeTxnSync(() {
        db.chapters.putSync(
          Chapter(
            id: 10,
            mangaId: 1,
            name: 'Video 1',
            url: '/v/1',
            extensionId: '1',
            isRead: true,
          )..manga.value = manga,
        );
      });
      episodePageCursors[1] = (
        page: 2,
        cursor: null,
        hasNext: false,
        partial: false,
        pagesDone: 2,
        pagesTotal: 2,
        failed: false,
      );
      episodePageRequest =
          ({
            required url,
            required page,
            cursor,
            required source,
            required proxyServer,
            cancelToken,
          }) async {
            return MEpisodePage(
              episodes: [_video('1'), _video('9')],
              hasNextPage: true,
              cursor: '2',
            );
          };

      final container = ProviderContainer(
        overrides: [
          getDetailProvider.overrideWith(
            (ref, args) async => MManga(name: 'Album', link: '/album'),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(
        updateMangaDetailProvider(
          mangaId: 1,
          isInit: false,
          showToast: false,
        ).future,
      );

      final stored = await chapterRepository.getAllByMangaIds([1]);
      expect(stored.map((c) => c.url).toSet(), {'/v/1', '/v/9'});
      final watched = stored.firstWhere((c) => c.url == '/v/1');
      expect(watched.isRead, isTrue);
      expect(episodePageCursors[1]?.page, 2);
      expect(episodePageCursors[1]?.hasNext, isFalse);
    },
  );

  test(
    'leaving the page cancels a slow next page and writes nothing',
    () async {
      episodePageCursors[1] = (
        page: 1,
        cursor: '2',
        hasNext: true,
        partial: true,
        pagesDone: 1,
        pagesTotal: 3,
        failed: false,
      );
      final started = Completer<void>();
      episodePageRequest =
          ({
            required url,
            required page,
            cursor,
            required source,
            required proxyServer,
            cancelToken,
          }) async {
            started.complete();
            final token = cancelToken ?? IsolateCancelToken();
            while (!token.isCancelled) {
              await Future<void>.delayed(const Duration(milliseconds: 10));
            }
            throw const IsolateCallCancelled();
          };

      final loading = loadNextEpisodePage(
        manga: manga,
        source: source,
        proxyServer: '',
      );
      await started.future;
      cancelEpisodePageLoad(1);
      expect(await loading, isFalse);
      expect(await chapterRepository.getAllByMangaIds([1]), isEmpty);
      expect(episodePageCursors[1]?.page, 1);
      expect(episodePageLoads.containsKey(1), isFalse);
    },
  );

  test('a second scroll tick does not start the same page twice', () async {
    episodePageCursors[1] = (
      page: 1,
      cursor: '2',
      hasNext: true,
      partial: false,
      pagesDone: 1,
      pagesTotal: 2,
      failed: false,
    );
    var calls = 0;
    final release = Completer<void>();
    episodePageRequest =
        ({
          required url,
          required page,
          cursor,
          required source,
          required proxyServer,
          cancelToken,
        }) async {
          calls++;
          await release.future;
          return MEpisodePage(episodes: [_video('3')], hasNextPage: false);
        };

    final first = loadNextEpisodePage(
      manga: manga,
      source: source,
      proxyServer: '',
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final second = loadNextEpisodePage(
      manga: manga,
      source: source,
      proxyServer: '',
    );
    expect(await second, isFalse);
    expect(calls, 1);
    release.complete();
    await first;
    expect(calls, 1);
  });

  test('episode paging keeps a user slot while auto-cover fills run', () async {
    final scheduler = IsolatePoolScheduler(poolSize: 4, backgroundLimit: 2);
    await scheduler.acquire(IsolateCallPriority.background);
    await scheduler.acquire(IsolateCallPriority.background);
    var episodeStarted = false;
    final episode = scheduler.acquire(IsolateCallPriority.user).then((_) {
      episodeStarted = true;
    });
    await episode;
    expect(episodeStarted, isTrue);
    scheduler.release(IsolateCallPriority.user);
    scheduler.release(IsolateCallPriority.background);
    scheduler.release(IsolateCallPriority.background);

    var coverLoads = 0;
    final fetcher = MissingCoverFetcher(
      loadCover: (source, link, token) async {
        coverLoads++;
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return 'https://cdn.example$link.jpg';
      },
    );
    fetcher.coverFor(
      source,
      MManga(name: 'A', link: '/a'),
      onCover: (_, _) {},
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(coverLoads, 1);
    expect(fetcher.cached(source, '/a'), 'https://cdn.example/a.jpg');
  });
}
