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
