import 'package:mangayomi/services/episode_pages.dart';
import 'package:mangayomi/services/episode_page_store.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_post_card.dart';

import 'dart:io';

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
              onJump: () {},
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
