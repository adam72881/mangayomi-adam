import 'dart:async';
import 'dart:io';

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/browse_screen.dart';
import 'package:mangayomi/modules/browse/extension/extension_screen.dart';
import 'package:mangayomi/modules/browse/sources/sources_screen.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:shiori/shiori.dart';

import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/modules/manga/home/manga_home_screen.dart';
import 'package:mangayomi/services/get_popular.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/listing_page_cache.dart';
import 'package:mangayomi/services/search.dart';

void main() {
  late Directory dir;
  late Isar db;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
    dir = await Directory.systemTemp.createTemp('mangayomi-browse-');
    db = await StorageProvider().initDB(dir.path);
    app.isar = db;
    await db.writeTxn(
      () => db.sources.put(
        Source(
          id: 1,
          name: 'Demo',
          lang: 'en',
          isAdded: true,
          isActive: true,
          itemType: ItemType.manga,
        ),
      ),
    );
  });

  tearDownAll(() async {
    await db.close(deleteFromDisk: true);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a swipe moves from the sources to the extensions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          routerConfig: GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, _) => const BrowseScreen()),
            ],
          ),
          theme: buildShioriTheme(
            brightness: Brightness.dark,
            colors: FlexColor.schemesList[2].dark,
            tintSurfaces: false,
            blendLevel: 10,
            density: ShioriDensity.phone,
          ),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await settle(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(BrowseScreen)),
    )!;

    // Global Search is the app bar's icon; the field that repeated it is
    // gone.
    expect(find.byTooltip(l10n.global_search), findsOneWidget);
    expect(find.byType(SourcesScreen), findsOneWidget);

    await tester.fling(find.byType(SourcesScreen), const Offset(-300, 0), 1000);
    await settle(tester);

    expect(find.byType(ExtensionScreen), findsOneWidget);
    expect(find.byType(SourcesScreen), findsNothing);
  });

  testWidgets('updates media segments live when types are hidden in settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          routerConfig: GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, _) => const BrowseScreen()),
            ],
          ),
          theme: buildShioriTheme(
            brightness: Brightness.dark,
            colors: FlexColor.schemesList[2].dark,
            tintSurfaces: false,
            blendLevel: 10,
            density: ShioriDensity.phone,
          ),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await settle(tester);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(BrowseScreen)),
    );

    var segmented = tester.widget<ShioriSegmentedControl<ItemType>>(
      find.byType(ShioriSegmentedControl<ItemType>),
    );
    expect(segmented.segments.map((s) => s.value).toList(), [
      ItemType.manga,
      ItemType.anime,
      ItemType.novel,
    ]);

    // Disable Manga while BrowseScreen stays mounted.
    container.read(hideItemsStateProvider.notifier).set(['/MangaLibrary']);
    await settle(tester);

    segmented = tester.widget<ShioriSegmentedControl<ItemType>>(
      find.byType(ShioriSegmentedControl<ItemType>),
    );
    expect(segmented.segments.map((s) => s.value).toList(), [
      ItemType.anime,
      ItemType.novel,
    ]);
    expect(segmented.selected, ItemType.anime);

    // Disable Novel as well -> only Anime remains, media switch hides.
    container.read(hideItemsStateProvider.notifier).set([
      '/MangaLibrary',
      '/NovelLibrary',
    ]);
    await settle(tester);

    expect(find.byType(ShioriSegmentedControl<ItemType>), findsNothing);

    // Re-enable all types -> media switch returns with all 3 types.
    container.read(hideItemsStateProvider.notifier).set([]);
    await settle(tester);

    segmented = tester.widget<ShioriSegmentedControl<ItemType>>(
      find.byType(ShioriSegmentedControl<ItemType>),
    );
    expect(segmented.segments.map((s) => s.value).toList(), [
      ItemType.manga,
      ItemType.anime,
      ItemType.novel,
    ]);
  });

  testWidgets(
    'Applica cerca una sola volta anche con il salvataggio sospeso e al ritorno ai valori iniziali',
    (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => bypassListingCache = false);
      final servizio = _FiltriDiProva();
      final source = Source(id: 139, name: 'Prova', lang: 'it', isAdded: true)
        ..sourceCodeLanguage = SourceCodeLanguage.javascript;
      final ricerche = <bool>[];
      final prima = Completer<MPages>();
      final sblocco = Completer<void>();
      final salvataggi = <CheckBoxFilter>[];
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            browseServiceProvider.overrideWithValue(servizio),
            saveBrowseFiltersProvider.overrideWithValue((id, scelte) {
              expect(id, 139);
              salvataggi.add(scelte.single as CheckBoxFilter);
              return sblocco.future;
            }),
            getPopularProvider.overrideWith(
              (ref, args) async => MPages(list: []),
            ),
            searchProvider.overrideWith((ref, args) async {
              expect(args.page, 1);
              ricerche.add((args.filterList.single as CheckBoxFilter).state);
              if (ricerche.length == 1) return prima.future;
              if (ricerche.length == 2) {
                throw Exception('Risposta non disponibile');
              }
              return MPages(list: []);
            }),
          ],
          child: MaterialApp(
            locale: const Locale('it'),
            theme: buildShioriTheme(
              brightness: Brightness.dark,
              colors: FlexColor.schemesList[2].dark,
              tintSurfaces: false,
              blendLevel: 10,
              density: ShioriDensity.phone,
            ),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MangaHomeScreen(source: source),
          ),
        ),
      );
      await settle(tester);
      expect(ricerche, isEmpty);
      Future<void> cambiaScelta({bool reset = false}) async {
        await tester.ensureVisible(find.text('Filtro'));
        await tester.pump();
        await tester.tap(find.text('Filtro'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        final comando = find.text(reset ? 'Reset' : 'Scelta di prova');
        await tester.ensureVisible(comando);
        await tester.pump();
        await tester.tap(comando);
        await tester.pump();
        await tester.ensureVisible(find.text('Applica'));
        await tester.pump();
        await tester.tap(find.text('Applica'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      }

      try {
        await cambiaScelta();
        expect(ricerche, [true]);
        expect(sblocco.isCompleted, isFalse);
        expect(salvataggi.single.state, isTrue);
        await tester.pump(const Duration(milliseconds: 600));
        await cambiaScelta(reset: true);
        expect(ricerche, [true, false]);
        await tester.pump(const Duration(milliseconds: 600));
        // La prima risposta arriva dopo la seconda, senza sostituirne l'errore.
        prima.complete(MPages(list: []));
        await tester.pump();
        expect(find.text('Riprova'), findsOneWidget);
        await tester.tap(find.text('Riprova'));
        await tester.pump();
        await tester.pump();
        expect(ricerche, [true, false, false]);
        expect(servizio.letture, 3);
      } finally {
        sblocco.complete();
        await tester.pump();
      }
      expect(salvataggi.map((scelta) => scelta.state), [true, false]);
      expect(ricerche, [true, false, false]);
      expect(tester.takeException(), isNull);
    },
  );
}

class _FiltriDiProva extends GetIsolateService {
  int letture = 0;
  CheckBoxFilter scelta() =>
      CheckBoxFilter(null, 'Scelta di prova', 'prova', 'CheckBox');

  @override
  Future<T> get<T>({
    String? url,
    int? page,
    String? query,
    List<dynamic>? filterList,
    Source? source,
    String? serviceType,
    String? proxyServer,
    bool? autoUpdateExtensions,
    String? androidProxyServer,
    bool? useLogger,
    Map<String, String>? fields,
    IsolateCallPriority priority = IsolateCallPriority.user,
    IsolateCancelToken? cancelToken,
  }) async {
    if (serviceType == 'getHomeSections') return null as T;
    expect(serviceType, 'browseFilters');
    letture++;
    // Come un'estensione che rimanda la selezione attiva al posto dei default.
    final filtro = scelta();
    if (filterList != null && filterList.isNotEmpty) {
      filtro.state = (filterList.single as CheckBoxFilter).state;
    }
    final BrowseFilters dati = (filters: <dynamic>[filtro], latest: true);
    return dati as T;
  }
}
