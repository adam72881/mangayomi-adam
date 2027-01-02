import 'package:mangayomi/services/episode_pages.dart';
import 'package:mangayomi/services/forum/forum_video.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/utils/extensions/others.dart' show albumImageRequest;
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/services/episode_page_store.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_discussion_view.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_post_blocks.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_post_card.dart';

import 'dart:async';
import 'dart:io';

import 'package:mangayomi/utils/chapter_entry.dart';

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/episode_watch_progress.dart';
import 'package:mangayomi/modules/manga/detail/widgets/episode_cover_card.dart';
import 'package:mangayomi/services/entry_cover_view_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void main() {
  test(
    '140: miniature solo se visibili, due alla volta e senza duplicati',
    () async {
      final queue = EpisodePreviewQueue();
      final gates = [for (var i = 0; i < 4; i++) Completer<String?>()];
      final calls = <int>[];
      Future<String?> request(int n, {bool active = true}) =>
          queue.get('riga-$n', () => active, () {
            calls.add(n);
            return gates[n].future;
          });
      final first = request(0);
      final second = request(1);
      final duplicate = request(0);
      final hidden = request(2, active: false);
      final last = request(3);
      expect(calls, [0, 1]);
      gates.first.complete('immagine');
      expect(await first, 'immagine');
      expect(await duplicate, 'immagine');
      expect(await hidden, isNull);
      expect(calls, [0, 1, 3]);
      gates[1].completeError(Exception('errore singolo'));
      gates[3].complete('ultima');
      expect(await second, isNull);
      expect(await last, 'ultima');
    },
  );

  test(
    '141: le cartelle esterne accettano solo indirizzi e sorgenti riconosciuti',
    () {
      const link = 'https://gofile.io/d/album-Test_1';
      expect(gofileForumPath(simpcitySourceId, link), '/d/album-Test_1');
      expect(
        gofileForumPath(socialMediaGirlsSourceId, link),
        '/d/album-Test_1',
      );
      expect(gofileForumPath(1, link), isNull);
      for (final id in [simpcitySourceId, socialMediaGirlsSourceId]) {
        expect(
          gofileForumPath(id, 'https://bunkr.pk/a/AlbuM_1'),
          '/bk/bk~a~AlbuM_1',
        );
        expect(
          gofileForumPath(id, 'https://bunkr.cr/a/AlbuM_1/'),
          '/bk/bk~a~AlbuM_1',
        );
        expect(
          gofileForumPath(id, 'https://pixeldrain.com/u/Demo'),
          '/pd/pd~f~Demo',
        );
        expect(
          gofileForumPath(id, 'https://pixeldrain.com/l/Lista'),
          '/pd/pd~l~Lista',
        );
      }
      for (final other in [
        '$link/extra',
        '$link?cookie=privato',
        'https://gofile.io.altro.test/d/aaa',
        'https://nome@gofile.io/d/a',
        'https://gofile.io/d/..',
        'https://bunkr.pk/f/Album',
        'https://bunkr.pk/a/Album?extra=1',
        'https://bunkr.pk.example.org/a/Album',
        'https://bunkr.pk/a/Album~altro',
        'https://pixeldrain.com/u/A#frammento',
        'https://pixeldrain.com/l/A/B',
        '/d/a',
        'http://gofile.io/d/a',
      ]) {
        expect(gofileForumPath(simpcitySourceId, other), isNull);
        expect(gofileForumPath(socialMediaGirlsSourceId, other), isNull);
      }
      final folder = Chapter(
        mangaId: 1,
        name: 'Cartella',
        kind: 'folder',
        url: link,
      );
      expect(isPlayableChapter(folder), isFalse);
    },
  );

  test(
    'Un album apre 42 pagine del lettore in ordine senza creare un episodio',
    () {
      final parent = _manga()
        ..id = 42
        ..source = 'Gofile'
        ..sourceId = gofileSourceId
        ..link = '/bk/bk~a~foo';
      final urls = List.generate(
        42,
        (index) => 'https://bunkr.cr/f/foto$index',
      );
      final session = PhotoAlbumChapter(parent, urls.length);
      expect(session.id, isNull);
      expect(session.manga.value, same(parent));
      final pages = GetChapterPagesModel.album(session, urls);
      expect(pages.uChapDataPreload.map((row) => row.pageUrl!.url), urls);
      expect(
        pages.uChapDataPreload.map((row) => row.index),
        List.generate(42, (i) => i),
      );
      expect(
        pages.uChapDataPreload.every(
          (p) => p.chapter == session && !p.isTransitionPage,
        ),
        isTrue,
      );
      expect(pages.isLocaleList.every((value) => !value), isTrue);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final controller = container.read(
        readerControllerProvider(chapter: session).notifier,
      );
      expect(controller.incognitoMode, isTrue);
      expect(controller.getPageIndex(), 0);
      expect(controller.getChapterBookmarked(), isFalse);
      expect(
        controller.hasNextChapter || controller.hasPreviousChapter,
        isFalse,
      );
      controller.setPageIndex(2, true, pages.pageUrls);
      controller.setHistoryUpdate();
      expect(session.id, isNull);
      expect(parent.itemType, ItemType.anime);
    },
  );

  test('Il collegamento della foto resta limitato al lettore, nessuna sessione inviata', () {
    expect(isAlbumFilePage('https://bunkr.cr/f/foto02'), isTrue);
    expect(isAlbumFilePage('https://bunkr.cr.example.org/f/foto02'), isFalse);
    final result = albumImageRequest(
      PageUrl(
        'https://pubblico.cdn.cr/immagine.png',
        headers: {
          'Cookie': 'esempio',
          'Authorization': 'esempio',
          'Referer': 'https://bunkr.cr/',
        },
      ),
    );
    expect(result.headers, {'Referer': 'https://bunkr.cr/'});
    for (final u in [
      'https://cdn.cr.example/foto.png',
      'http://prova.cdn.cr/x.png',
      'https://prova.cdn.cr/f.mp4',
      'https://user@prova.cdn.cr/f.png',
    ]) {
      expect(() => albumImageRequest(PageUrl(u)), throwsFormatException);
    }
  });

  testWidgets(
    'SocialMediaGirls: due o più foto affiancate con l’ultima piccola e zoom',
    (tester) async {
      const pixel =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAwAAAAICAIAAABChommAAAAFElEQVR4nGNkYGhgIASYCKoY9ooAnOgAkKtzKx4AAAAASUVORK5CYII=';
      for (final count in [2, 3, 8]) {
        final manga = _manga()
          ..sourceId = socialMediaGirlsSourceId
          ..source = null;
        final post = MForumPost.fromJson({
          'id': 'foto-$count',
          'blocks': [
            for (var i = 0; i < count; i++)
              {
                'type': 'photo',
                'url': 'https://example.org/photo/$i',
                'thumbnailUrl': pixel,
              },
          ],
        });
        await tester.pumpWidget(
          _host(
            Center(
              child: SizedBox(
                width: 336,
                child: SingleChildScrollView(
                  child: ForumPostBlocks(
                    manga: manga,
                    post: post,
                    translatedText: null,
                    onOpenLink: (_) {},
                    onOpenVideo: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tiles = find.byType(EpisodeCoverThumbnail);
        expect(tiles, findsNWidgets(count));
        expect(
          tester.getTopLeft(tiles.first).dy,
          tester.getTopLeft(tiles.at(1)).dy,
        );
        expect(tester.getSize(tiles.first).width, lessThan(170));
        expect(
          tester.getSize(tiles.last).width,
          tester.getSize(tiles.first).width,
        );
        await tester.ensureVisible(tiles.last);
        await tester.pumpAndSettle();
        await tester.tap(tiles.last);
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        await tester.tap(find.byTooltip('Chiudi'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    '141: riempimento dalla pagina corta e continuazione solo scorrendo',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var requests = 0;
      var elements = 1;
      var loading = false;
      late StateSetter redraw;
      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 260,
            child: StatefulBuilder(
              builder: (context, update) {
                redraw = update;
                return ForumAutoPages(
                  controller: scroll,
                  enabled: !loading,
                  onNext: () {
                    requests++;
                    update(() => loading = true);
                  },
                  child: ListView.builder(
                    controller: scroll,
                    itemExtent: 75,
                    itemCount: elements,
                    itemBuilder: (_, i) => Text('Messaggio $i'),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, 1);
      expect(find.text('Carica altri messaggi'), findsNothing);
      redraw(() {
        elements = 16;
        loading = false;
      });
      await tester.pumpAndSettle();
      expect(requests, 1);
      scroll.jumpTo(scroll.position.maxScrollExtent - 20);
      await tester.pumpAndSettle();
      expect(requests, 2);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(requests, 2);
    },
  );

  testWidgets(
    '144: dopo la scelta esplicita il video prende il posto della conferma',
    (tester) async {
      const pagina =
          'https://forums.socialmediagirls.com/goto/link-confirmation/';
      const film = 'https://turbo.cr/embed/Prova';
      final post = MForumPost.fromJson({
        'id': '110',
        'author': 'Prova',
        'dateUpload': '1710000000000',
        'blocks': [
          {'type': 'text', 'text': 'Messaggio'},
          {'type': 'link', 'title': 'Conferma sul forum', 'url': pagina},
          {'type': 'link', 'title': 'Sito', 'url': 'https://example.org/'},
        ],
      });
      final media = socialForumMedia(film)!;
      final aggiornato = confirmedSocialForumPost(post, pagina, media);
      expect(post.hasVideo, isFalse);
      expect(aggiornato.videoFor(film)?.episodeId, film);
      expect(aggiornato.blocks.length, post.blocks.length);
      expect(aggiornato.author, post.author);
      expect(aggiornato.dateUpload, post.dateUpload);
      expect(aggiornato.blocks.first.text, 'Messaggio');
      expect(aggiornato.blocks.last.title, 'Sito');
      expect(
        confirmedSocialForumPost(post, 'https://example.org/', media),
        same(post),
      );
      final ambiguo = MForumPost(
        id: '111',
        blocks: [...post.blocks, post.blocks[1]],
      );
      expect(confirmedSocialForumPost(ambiguo, pagina, media), same(ambiguo));
      final aperti = <String>[];
      final link = <String>[];
      await tester.pumpWidget(
        _host(
          SingleChildScrollView(
            child: ForumPostBlocks(
              manga: _manga()
                ..sourceId = socialMediaGirlsSourceId
                ..source = null,
              post: aggiornato,
              translatedText: null,
              onOpenLink: link.add,
              onOpenVideo: aperti.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Conferma sul forum'), findsNothing);
      await tester.tap(find.byIcon(Symbols.play_arrow_rounded));
      expect(aperti, [film]);
      expect(link, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('143: un vecchio link video apre il lettore, una conferma no', (
    tester,
  ) async {
    const film = 'https://turbo.cr/embed/Film';
    const confirm =
        'https://forums.socialmediagirls.com/goto/link-confirmation';
    final videos = <String>[];
    final links = <String>[];
    final post = socialForumPost(
      MForumPost.fromJson({
        'id': '133',
        'blocks': [
          {
            'type': 'link',
            'title': 'Anteprima',
            'url': 'https://turbo.cr/v/Film',
          },
          {'type': 'link', 'title': 'Conferma sul forum', 'url': confirm},
        ],
      }),
    );
    expect(forumPostsWithVideo([post]), hasLength(1));
    expect(post.videoFor(film)?.episodeId, film);
    await tester.pumpWidget(
      _host(
        SingleChildScrollView(
          child: ForumPostBlocks(
            manga: _manga()
              ..sourceId = socialMediaGirlsSourceId
              ..source = null,
            post: post,
            translatedText: null,
            onOpenLink: links.add,
            onOpenVideo: videos.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Symbols.play_arrow_rounded));
    expect(videos, [film]);
    expect(links, isEmpty);
    await tester.ensureVisible(find.text('Conferma sul forum'));
    await tester.tap(find.text('Conferma sul forum'));
    expect(links, [confirm]);
    expect(socialForumConfirmation(Uri.parse(confirm)), isTrue);
    expect(
      socialForumConfirmation(
        Uri.parse('https://altri.example.org/goto/link-confirmation'),
      ),
      isFalse,
    );
    expect(socialForumMedia('https://bunkr.pk/a/Demo')?.type, 'folder');
    expect(
      socialForumMedia('https://gofile.io/d/Demo')?.episodeId,
      'folder:Gofile:d:Demo',
    );
    expect(socialForumMedia('https://bunkr.pk/f/Demo')?.isVideo, isTrue);
    final alias = socialForumMedia('https://www.bunkr.cr/v/ProvaVideo/');
    expect(alias?.isVideo, isTrue);
    expect(alias?.url, 'https://bunkr.cr/f/ProvaVideo');
    expect(alias?.episodeId, alias?.url);
    final album = socialForumMedia('https://www.bunkr.cr:443/a/ProvaAlbum');
    expect(album?.type, 'folder');
    expect(album?.url, 'https://bunkr.cr/a/ProvaAlbum');
    expect(album?.episodeId, 'folder:Bunkr:a:ProvaAlbum');
    for (final other in [
      confirm,
      '$film?token=prova',
      'https://fake.turbo.cr/embed/Film',
      'https://www.bunkr.cr/f/Archivio.zip',
      'https://www.bunkr.cr/i/Immagine',
      'https://www.bunkr.cr/f/Prova?session=demo',
      'https://www.bunkr.cr:8443/a/Prova',
      'https://www.bunkr.cr.example.org/f/Prova',
      'https://www.bunkr.cr@media.example.org/f/Prova',
      'https://www.bunkr.example/f/Prova',
      'https://filester.me/f/Album',
      'https://filester.me/d/archivio.zip',
      'https://gofile.io/d/Demo#segreto',
      'http://turbo.cr/embed/Film',
    ]) {
      expect(socialForumMedia(other), isNull);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('141: album Bunkr e cartella Gofile non avviano un lettore', (
    tester,
  ) async {
    final links = <String>[];
    final rows = MForumPost.fromJson({
      'id': '411',
      'blocks': [
        {
          'type': 'folder',
          'title': 'Album Bunkr',
          'url': 'https://bunkr.pk/a/Demo',
          'thumbnailUrl': 'https://example.org/cover.jpg',
        },
        {
          'type': 'folder',
          'title': 'Cartella Gofile',
          'url': 'https://gofile.io/d/Cartella',
        },
      ],
    });
    await tester.pumpWidget(
      _host(
        SingleChildScrollView(
          child: ForumPostBlocks(
            manga: _manga()
              ..sourceId = socialMediaGirlsSourceId
              ..source = null,
            post: rows,
            translatedText: null,
            onOpenLink: links.add,
            onOpenVideo: (_) => fail('Una cartella non è un video'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(EpisodeCoverThumbnail), findsOneWidget);
    expect(find.byIcon(Symbols.play_arrow_rounded), findsNothing);
    await tester.tap(find.text('Album Bunkr'));
    await tester.ensureVisible(find.text('Cartella Gofile'));
    await tester.tap(find.text('Cartella Gofile'));
    expect(links, ['https://bunkr.pk/a/Demo', 'https://gofile.io/d/Cartella']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('141: tre video, anteprima album salvato e nessuna cella vuota', (
    tester,
  ) async {
    final links = <String>[];
    final videos = <String>[];
    final post = MForumPost.fromJson({
      'id': '800',
      'blocks': [
        {'type': 'quote', 'text': 'Citazione Click to expand…'},
        for (var i = 1; i <= 3; i++)
          {'type': 'video', 'title': 'Video $i · Filester', 'url': '/video/$i'},
        {
          'type': 'link',
          'url': 'https://filester.me/f/Album',
          'title': 'Album Filester',
        },
      ],
    });
    await tester.pumpWidget(
      _host(
        Center(
          child: SizedBox(
            width: 336,
            child: SingleChildScrollView(
              child: ForumPostBlocks(
                manga: _manga()
                  ..sourceId = simpcitySourceId
                  ..source = null,
                post: post,
                translatedText: null,
                onOpenLink: links.add,
                onOpenVideo: videos.add,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Citazione'), findsOneWidget);
    expect(find.byType(EpisodeCoverThumbnail), findsNWidgets(4));
    expect(find.byIcon(Symbols.play_arrow_rounded), findsNWidgets(3));
    for (var i = 1; i <= 3; i++) {
      final label = find.text('Video $i · Filester');
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
    }
    expect(videos, ['/video/1', '/video/2', '/video/3']);
    expect(tester.getSize(find.byType(EpisodeCoverThumbnail).at(2)).width, 336);
    await tester.ensureVisible(find.text('Album Filester'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Album Filester'));
    expect(links, ['https://filester.me/f/Album']);
  });

  testWidgets(
    '141: foto di una pagina salvata, zoom a schermo intero e chiusura',
    (tester) async {
      final manga = _manga()
        ..sourceId = simpcitySourceId
        ..source = null;
      final photo = Chapter(
        mangaId: manga.id,
        name: 'Test',
        url: '/esempio',
        thumbnailUrl: 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAwAAAAICAIAAABChommAAAAFElEQVR4nGNkYGhgIASYCKoY9ooAnOgAkKtzKx4AAAAASUVORK5CYII=',
      );
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                const SizedBox(height: 850),
                SizedBox(
                  width: 320,
                  child: EpisodeCoverThumbnail(
                    chapter: photo,
                    manga: manga,
                    onOpenPhotoLink: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(EpisodeCoverThumbnail));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      await tester.tap(find.byType(Image));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.byTooltip('Chiudi'), findsOneWidget);
      await tester.tap(find.byTooltip('Chiudi'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
    },
  );

  testWidgets(
    '140: foto nella discussione, cartella e video hanno azioni distinte',
    (tester) async {
      final opened = <String>[];
      final manga = _manga()
        ..sourceId = simpcitySourceId
        ..source = null;
      final post = MForumPost.fromJson({
        'id': '7',
        'author': 'Ada',
        'blocks': [
          {'type': 'photo', 'url': 'https://goonbox.cr/img/Demo'},
          {'type': 'photo', 'url': 'https://goonbox.cr/img/Demo2'},
          {
            'type': 'folder',
            'title': 'Apri cartella Gofile',
            'url': 'https://gofile.io/d/Demo',
          },
          {'type': 'video', 'title': 'Primo', 'url': '/video'},
        ],
      });
      await tester.pumpWidget(
        _host(
          SingleChildScrollView(
            child: SizedBox(
              width: 350,
              child: ForumPostCard(
                manga: manga,
                post: post,
                translatedText: null,
                onRetry: () {},
                onOpenLink: opened.add,
                onOpenVideo: opened.add,
                onRestore: () {},
                onTranslate: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Symbols.play_arrow_rounded), findsOneWidget);
      expect(find.byType(EpisodeCoverThumbnail), findsNWidgets(3));
      expect(find.text('Riprova'), findsNWidgets(2));
      expect(
        tester.getSize(find.byType(EpisodeCoverThumbnail).first).height,
        lessThan(112),
      );
      await tester.tap(find.text('Riprova').first);
      await tester.pumpAndSettle();
      final photos = find.byType(EpisodeCoverThumbnail);
      expect(
        tester.getTopLeft(photos.at(0)).dy,
        tester.getTopLeft(photos.at(1)).dy,
      );
      await tester.ensureVisible(find.text('Apri cartella Gofile'));
      await tester.tap(find.text('Apri cartella Gofile'));
      await tester.ensureVisible(find.text('Primo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Primo'));
      expect(opened, ['https://gofile.io/d/Demo', '/video']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '139: un timer solo su scheda visibile, mai con player, pausa o errore',
    (tester) async {
      final timer = EpisodeAutoTimer();
      addTearDown(timer.cancel);
      var calls = 0;
      void plan({
        bool visible = true,
        bool failed = false,
        bool busy = false,
        bool paused = false,
        bool auto = true,
      }) {
        timer.update(
          state: EpisodePageState(
            page: 6,
            hasNext: true,
            autoContinue: auto,
            failed: failed,
            nextDelayMs: 5000,
          ),
          visible: visible,
          paused: paused,
          busy: busy,
          load: () => calls++,
        );
      }

      plan();
      await tester.pump(const Duration(seconds: 4));
      plan();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 1);
      for (final stop in [
        () => plan(visible: false),
        () => plan(failed: true),
        () => plan(busy: true),
        () => plan(paused: true),
        () => plan(auto: false),
        () => timer.cancel(),
      ]) {
        plan();
        await tester.pump(const Duration(seconds: 3));
        stop();
        await tester.pump(const Duration(seconds: 6));
        expect(calls, 1);
      }
      plan();
      await tester.pump(const Duration(seconds: 6));
      expect(calls, 2);
    },
  );

  test('139: un’ora solo fuori libreria, anche dopo una lettura parziale', () {
    const state = EpisodePageState(
      page: 11,
      hasNext: true,
      autoContinue: true,
      startedAt: 1000,
    );
    expect(state.expired(3600999), isFalse);
    expect(state.expired(3601000), isTrue);
    expect(state.expired(3601000, favorite: true), isFalse);
    expect(state.withLibrary(true).expired(3601000), isFalse);
    expect(MEpisodePage.fromJson({'nextDelayMs': -1}).nextDelayMs, 0);
    expect(MEpisodePage.fromJson({'nextDelayMs': 100000}).nextDelayMs, 60000);
  });

  testWidgets(
    '139: anteprime senza immagine e link restano attivi dopo la traduzione',
    (tester) async {
      final opened = <String>[];
      final post = MForumPost(
        id: '1',
        author: 'Ada',
        text: 'Testo',
        blocks: [
          MForumBlock(type: 'text', text: 'Testo'),
          MForumBlock(type: 'video', title: 'Primo', url: '/uno'),
          MForumBlock(type: 'video', title: 'Secondo', url: '/due'),
          MForumBlock(
            type: 'link',
            title: 'Album',
            url: 'https://example.test/album',
          ),
        ],
      );
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 315,
            child: ForumPostCard(
              post: post,
              translatedText: 'Tradotto',
              onRetry: () {},
              onTranslate: () {},
              onOpenVideo: opened.add,
              onOpenLink: opened.add,
              onRestore: () {},
            ),
          ),
        ),
      );
      expect(find.text('Tradotto'), findsOneWidget);
      expect(find.text('Testo'), findsNothing);
      expect(find.byIcon(Symbols.play_arrow_rounded), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Primo')).dy,
        tester.getTopLeft(find.text('Secondo')).dy,
      );
      await tester.tap(find.text('Secondo'));
      await tester.tap(find.text('Album'));
      expect(opened, ['/due', 'https://example.test/album']);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    '139: durata già salvata, video brevi, ore e indicazioni della fonte',
    () {
      String label(String value, {String? position}) => episodeDurationLabel(
        Chapter(
          mangaId: 1,
          name: 'Prova',
          duration: value,
          lastPageRead: position,
        ),
      );
      expect(label('30021'), '0:30');
      expect(label('60021'), '1:00');
      expect(label('3661000'), '1:01:01');
      expect(label('5000', position: '2500'), '0:05');
      expect(label('24 min'), '24 min');
      expect(label('0:22'), '0:22');
      expect(label('22'), '0:22');
      expect(parseEpisodeDurationMs('60021'), 60021);
      expect(
        episodeWatchFraction(
          Chapter(
            mangaId: 1,
            name: 'Corto',
            duration: '5000',
            lastPageRead: '2500',
          ),
        ),
        0.5,
      );
    },
  );
  test('cover view defaults to the list and persists per entry', () async {
    final dir = await Directory.systemTemp.createTemp('cover-view-');
    addTearDown(() => dir.delete(recursive: true));
    final store = EntryCoverViewStore(file: File('${dir.path}/views.json'));
    await store.load();
    expect(store.coverView(7), isFalse);

    await store.setCoverView(7, true);
    final reloaded = EntryCoverViewStore(file: File('${dir.path}/views.json'));
    await reloaded.load();
    expect(reloaded.coverView(7), isTrue);
    expect(reloaded.coverView(8), isFalse);

    await reloaded.setCoverView(7, false);
    final again = EntryCoverViewStore(file: File('${dir.path}/views.json'));
    await again.load();
    expect(again.coverView(7), isFalse);
  });

  test('watch progress uses read state and episode duration', () {
    expect(
      episodeWatchFraction(
        Chapter(mangaId: 1, name: 'A', isRead: true, lastPageRead: '1'),
      ),
      1,
    );
    expect(
      episodeWatchFraction(
        Chapter(
          mangaId: 1,
          name: 'A',
          isRead: false,
          lastPageRead: '30000',
          duration: '1:00',
        ),
      ),
      0.5,
    );
    expect(
      episodeWatchFraction(
        Chapter(mangaId: 1, name: 'A', isRead: false, lastPageRead: '1'),
      ),
      isNull,
    );
  });

  testWidgets('default row uses a 150 by 84 thumbnail and a duration badge', (
    tester,
  ) async {
    final chapter = Chapter(
      mangaId: 1,
      name: 'Episodio molto lungo che deve stare su due righe al massimo',
      duration: '24:10',
      downloadSize: '120 MB',
      scanlator: 'Host',
      dateUpload: '',
      isRead: false,
      lastPageRead: '725000',
    );
    final manga = _manga();
    await tester.pumpWidget(
      _host(
        EpisodeListRow(
          chapter: chapter,
          manga: manga,
          title: chapter.name!,
          sourceExist: false,
        ),
      ),
    );

    final thumb = tester.getSize(find.byType(EpisodeThumbFrame));
    expect(thumb.width, episodeListThumbWidth);
    expect(thumb.height, episodeListThumbHeight);
    expect(find.text('24:10'), findsOneWidget);
    expect(find.text('Host · 120 MB'), findsOneWidget);
    expect(tester.widget<Text>(find.text(chapter.name!)).maxLines, 2);
    expect(find.byIcon(Symbols.image_rounded), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.color, Colors.red);
    expect(bar.value, closeTo(0.5, 0.01));
  });

  test('a failed thumbnail lookup is remembered for the session', () {
    episodeThumbnailMisses
      ..clear()
      ..add('/ep/1');
    expect(episodeThumbnailMisses.contains('/ep/1'), isTrue);
    episodeThumbnailMisses.clear();
  });

  testWidgets('a manga chapter without a thumbnail stays a compact row', (
    tester,
  ) async {
    final chapter = Chapter(
      mangaId: 1,
      name: 'Capitolo 12',
      description: 'Il porto',
      lastPageRead: '8',
      isRead: false,
      itemError: 'unavailable',
      resolution: '720p',
    );
    final manga = Manga(
      name: 'Serie',
      source: 'Demo',
      lang: 'it',
      itemType: ItemType.manga,
      author: '',
      artist: '',
      genre: const [],
      imageUrl: '',
      link: '/serie',
      status: Status.ongoing,
      description: '',
      sourceId: null,
    );
    expect(episodeShowsThumbnail(chapter, manga), isFalse);
    await tester.pumpWidget(
      _host(
        CompactChapterRow(
          chapter: chapter,
          manga: manga,
          title: chapter.name!,
          sourceExist: false,
        ),
      ),
    );
    expect(find.byType(EpisodeThumbFrame), findsNothing);
    expect(find.text('Il porto'), findsOneWidget);
    expect(find.text('720p'), findsOneWidget);
    expect(find.text('Riprova'), findsOneWidget);
    expect(find.text('Episodio non disponibile'), findsOneWidget);
  });

  testWidgets('cover card paints a placeholder before any thumbnail arrives', (
    tester,
  ) async {
    final chapter = Chapter(
      mangaId: 1,
      name: 'Episodio molto lungo che deve stare su due righe al massimo',
      duration: '24:10',
      downloadSize: '120 MB',
      scanlator: 'Host',
      dateUpload: '',
      isRead: false,
      isBookmarked: true,
      lastPageRead: '1',
    );
    final manga = Manga(
      name: 'Serie',
      source: 'Demo',
      lang: 'it',
      itemType: ItemType.anime,
      author: '',
      artist: '',
      genre: const [],
      imageUrl: '',
      link: '/serie',
      status: Status.ongoing,
      description: '',
      sourceId: null,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildShioriTheme(
            brightness: Brightness.light,
            colors: FlexColor.schemesList[2].light,
            tintSurfaces: false,
            blendLevel: 10,
            density: ShioriDensity.phone,
          ),
          home: Scaffold(
            body: EpisodeCoverCard(
              chapter: chapter,
              manga: manga,
              title: chapter.name!,
              sourceExist: false,
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Symbols.image_rounded), findsOneWidget);
    expect(find.text('24:10 · 120 MB'), findsOneWidget);
    expect(find.text(chapter.name!), findsOneWidget);
    expect(find.text('Host'), findsOneWidget);
    final title = tester.widget<Text>(find.text(chapter.name!));
    expect(title.maxLines, 2);
    final image = tester.getSize(find.byType(EpisodeThumbFrame));
    expect(image.height, episodeCoverThumbHeight);
  });
}

Manga _manga() => Manga(
  name: 'Serie',
  source: 'Demo',
  lang: 'it',
  itemType: ItemType.anime,
  author: '',
  artist: '',
  genre: const [],
  imageUrl: '',
  link: '/serie',
  status: Status.ongoing,
  description: '',
  sourceId: null,
);

Widget _host(Widget child) => ProviderScope(
  child: MaterialApp(
    theme: buildShioriTheme(
      brightness: Brightness.light,
      colors: FlexColor.schemesList[2].light,
      tintSurfaces: false,
      blendLevel: 10,
      density: ShioriDensity.phone,
    ),
    home: Scaffold(body: child),
  ),
);
