import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/main_view/widgets/mobile_bottom_navigation.dart';
import 'package:mangayomi/modules/main_view/widgets/nav_destination_builders.dart';
import 'package:mangayomi/modules/manga/detail/manga_detail_main.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Writes real widget renders for Adam. Not a golden assertion: the PNGs
/// are the deliverable, saved under the agent store.
void main() {
  late Directory dir;
  late Isar db;
  late int mangaId;

  setUpAll(() async {
    await _loadAppFonts();
    await Isar.initializeIsarCore(download: true);
    dir = await Directory.systemTemp.createTemp('mangayomi-detail-shot-');
    db = await StorageProvider().initDB(dir.path);
    app.isar = db;

    final cover = await _solidPng(const Color(0xFF3D5A80), 240, 360);
    final thumbs = <String>[
      await _solidPng(const Color(0xFF1B4965), 320, 180),
      await _solidPng(const Color(0xFF2A9D8F), 320, 180),
      await _solidPng(const Color(0xFFE9C46A), 320, 180),
      await _solidPng(const Color(0xFF264653), 320, 180),
      await _solidPng(const Color(0xFFF4A261), 320, 180),
      await _solidPng(const Color(0xFF6D597A), 320, 180),
      await _solidPng(const Color(0xFF1D3557), 320, 180),
      await _solidPng(const Color(0xFFBC6C25), 320, 180),
    ];

    final source = Source(
      id: 41,
      name: 'Filester',
      lang: 'it',
      baseUrl: 'https://filester.example',
      isAdded: true,
      isActive: true,
      itemType: ItemType.anime,
    );
    final manga = Manga(
      source: 'Filester',
      author: 'Studio Nord',
      artist: '',
      genre: const ['Drammatico', 'Avventura'],
      imageUrl: cover,
      lang: 'it',
      link: '/serie/notti-bianche',
      name: 'Notti bianche',
      status: Status.ongoing,
      description:
          'Una serie di otto episodi usata per la schermata di dettaglio.',
      sourceId: 41,
      favorite: true,
      itemType: ItemType.anime,
    );

    const titles = [
      'Episodio 8 · Il ritorno',
      'Episodio 7 · La lettera',
      'Episodio 6 · Mezzanotte al porto',
      'Episodio 5 · Due biglietti',
      'Episodio 4 · La stanza chiusa',
      'Episodio 3 · Pioggia sul vetro',
      'Episodio 2 · Il primo treno',
      'Episodio 1 · Arrivo',
    ];
    const sizes = [
      '186 MB',
      '172 MB',
      '201 MB',
      '164 MB',
      '190 MB',
      '158 MB',
      '177 MB',
      '149 MB',
    ];
    const durations = [
      '24:10',
      '23:48',
      '25:02',
      '22:15',
      '24:40',
      '23:05',
      '24:18',
      '21:56',
    ];

    await db.writeTxn(() async {
      await db.sources.put(source);
      await db.mangas.put(manga);
      mangaId = manga.id!;
      final now = DateTime.utc(2026, 12, 20).millisecondsSinceEpoch;
      for (var i = 0; i < titles.length; i++) {
        final chapter = Chapter(
          mangaId: manga.id,
          name: titles[i],
          url: '/ep/${8 - i}',
          scanlator: 'Filester',
          downloadSize: sizes[i],
          duration: durations[i],
          thumbnailUrl: thumbs[i],
          dateUpload: '${now - i * 86400000}',
          isRead: i == 7,
          // The newest episode is partly watched so the progress bar is on screen.
          lastPageRead: i == 0 ? '${8 * 60 * 1000}' : (i == 7 ? '1' : ''),
        );
        await db.chapters.put(chapter);
        chapter.manga.value = manga;
        await chapter.manga.save();
      }
    });
  });

  tearDownAll(() async {
    try {
      await db.close(deleteFromDisk: true).timeout(const Duration(seconds: 3));
    } catch (_) {}
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  testWidgets('renders the entry detail page in Elenco and Copertine', (
    tester,
  ) async {
    _iphone(tester);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    await tester.pumpWidget(_detailApp(mangaId));
    await _settleDetail(tester);

    expect(find.text('Cerca in questa voce'), findsOneWidget);
    expect(find.text('Notti bianche'), findsWidgets);
    expect(find.textContaining('Non guardato'), findsWidgets);
    expect(find.byTooltip('Copertine'), findsOneWidget);
    expect(find.text('Episodio 8 · Il ritorno'), findsOneWidget);
    await _save(tester, 'detail-A-elenco.png');

    await tester.tap(find.byTooltip('Copertine'));
    await _settle(tester);
    expect(find.byTooltip('Elenco'), findsOneWidget);
    expect(find.text('24:10 · 186 MB'), findsOneWidget);

    await _save(tester, 'detail-B-copertine.png');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('renders the iOS bottom navigation bar', (tester) async {
    _iphone(tester);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (context, state) => const SizedBox())],
    );
    addTearDown(router.dispose);
    final builders = NavDestinationBuilders();
    const destinations = [
      '/AnimeLibrary',
      NavGroup.activity,
      '/browse',
      '/more',
    ];

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('it'),
          theme: _lightTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RepaintBoundary(
            key: const Key('shot'),
            child: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: const ColoredBox(color: Color(0xFFF7F4EF)),
                bottomNavigationBar: MainMobileBottomNavigation(
                  isLongPressed: false,
                  location: '/AnimeLibrary',
                  currentIndex: 0,
                  dest: destinations,
                  route: router,
                  ref: ref,
                  useFloatingNav: false,
                  buildNavigationWidgetsMobile:
                      builders.buildNavigationWidgetsMobile,
                  onDestinationSelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('Anime'), findsOneWidget);
    expect(find.text('Attività'), findsOneWidget);
    expect(find.text('Sfoglia'), findsOneWidget);
    expect(find.text('Altro'), findsOneWidget);
    await _save(tester, 'navbar.png');
    await tester.pumpWidget(const SizedBox());
  });
}

void _iphone(WidgetTester tester) {
  tester.view.physicalSize = const Size(393 * 3, 852 * 3);
  tester.view.devicePixelRatio = 3;
  tester.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
  tester.view.viewPadding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
  addTearDown(tester.view.reset);
}

ThemeData _lightTheme() => buildShioriTheme(
  brightness: Brightness.light,
  colors: FlexColor.schemesList[2].light,
  tintSurfaces: false,
  blendLevel: 10,
  density: ShioriDensity.phone,
);

Widget _detailApp(int mangaId) {
  return ProviderScope(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('it'),
      theme: _lightTheme(),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: RepaintBoundary(
        key: const Key('shot'),
        child: MangaReaderDetail(mangaId: mangaId),
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _settleDetail(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _save(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('shot')),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  });
  // File IO does not complete in the widget-test fake async zone.
  await tester.runAsync(() async {
    final dir = Directory('/tmp/mangayomi-shots');
    await dir.create(recursive: true);
    await File('${dir.path}/$name').writeAsBytes(bytes!, flush: true);
  });
}

Future<void> _loadAppFonts() async {
  Future<void> load(String family, String path) async {
    final bytes = await File(path).readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }

  await load(
    'packages/shiori/Figtree',
    '/workspace/packages/shiori/assets/fonts/Figtree/Figtree-Variable.ttf',
  );
  const symbols =
      '/workspace/build/unit_test_assets/packages/material_symbols_icons/lib/fonts/MaterialSymbolsRounded.ttf';
  await load('MaterialSymbolsRounded', symbols);
  await load('packages/material_symbols_icons/MaterialSymbolsRounded', symbols);
}

Future<String> _solidPng(Color color, int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = color,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return 'data:image/png;base64,${base64Encode(data!.buffer.asUint8List())}';
}
