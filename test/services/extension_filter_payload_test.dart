import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/browse_listing_state.dart';
import 'package:mangayomi/services/extension_cache.dart';
import 'package:mangayomi/services/saved_source_filters.dart';

/// PMVHaven's getFilterList, as published in src/pmvhaven.js. Every entry is a
/// SelectFilter, and search reads `values[state].value`.
List<dynamic> pmvHavenFilters() => fromJsonFilterValuesToList([
  {'type_name': 'HeaderFilter', 'name': 'Senza testo'},
  {
    'type_name': 'SelectFilter',
    'name': 'Tipo',
    'state': 0,
    'values': [
      {'type_name': 'SelectOption', 'name': 'Video', 'value': 'video'},
      {'type_name': 'SelectOption', 'name': 'Playlist', 'value': 'playlist'},
      {
        'type_name': 'SelectOption',
        'name': 'Il mio profilo',
        'value': 'profile',
      },
    ],
  },
  {
    'type_name': 'SelectFilter',
    'name': 'Ordine',
    'state': 0,
    'values': [
      {'type_name': 'SelectOption', 'name': 'Predefinito', 'value': ''},
      {'type_name': 'SelectOption', 'name': 'Più visti', 'value': '-views'},
    ],
  },
  {
    'type_name': 'SelectFilter',
    'name': 'Asiatiche',
    'state': 0,
    'values': [
      {'type_name': 'SelectOption', 'name': 'Nessuna', 'value': ''},
      {'type_name': 'SelectOption', 'name': 'Giapponese', 'value': 'ja'},
    ],
  },
]);

const _recorder = '''
class DefaultExtension {
  constructor() {
    this.seen = [];
  }
  getFilterList() {
    return [
      { type_name: "HeaderFilter", name: "All" },
      { type_name: "SelectFilter", name: "Tipo", state: 0, values: [
        { type_name: "SelectOption", name: "Video", value: "video" },
        { type_name: "SelectOption", name: "Playlist", value: "playlist" }
      ]},
      { type_name: "CheckBox", name: "HD", value: "hd", state: false },
      { type_name: "TriState", name: "Action", value: "action", state: 0 },
      { type_name: "TextFilter", name: "Studio", state: "" },
      { type_name: "SortFilter", name: "Ordine", state: { type_name: "SortState", index: 0, ascending: false }, values: [
        { type_name: "SelectOption", name: "Data", value: "date" }
      ]},
      { type_name: "GroupFilter", name: "Generi", state: [
        { type_name: "CheckBox", name: "Drama", value: "drama", state: false }
      ]}
    ];
  }
  async search(query, page, filters) {
    this.seen.push({ page: page, query: query, filters: filters });
    return { list: [], hasNextPage: page < 2 };
  }
}
''';

Source _source(String code) => Source(
  id: 42,
  name: 'Filter probe',
  lang: 'it',
  baseUrl: 'https://example.test',
  sourceCode: code,
)..sourceCodeLanguage = SourceCodeLanguage.javascript;

void main() {
  const gofilePath = String.fromEnvironment('GOFILE_SOURCE');
  if (gofilePath.isNotEmpty) {
    test(
      'Gofile: riapri, Feed, pagina successiva e Reset con QuickJS',
      () async {
        final source = _source('''${File(gofilePath).readAsStringSync()}
const testPrefs = new Map();
SharedPreferences.prototype.getString = (k, d) => testPrefs.get(k) || d;
SharedPreferences.prototype.setString = (k, v) => testPrefs.set(k, v);
let feedCalls = 0;
Client.prototype.get = async function (url) {
  if (url === BK_CATALOG + '/categories') {
    return { statusCode: 200, body: '<main><a href="/category/monti">Monti 12 albums</a></main>' };
  }
  if (url !== GOFILE_FEED_URL) throw new Error('Richiesta inattesa');
  feedCalls++;
  const posts = Array.from({length: 3000}, (_, i) => {
    const link = 'https://gofile.io/d/Viaggio' + i;
    return { gofile_links: [link], gofile_titles: { [link]: 'Alpi ' + i }, text: 'z'.repeat(540) };
  });
  return { statusCode: 200, body: JSON.stringify({ posts }) };
};
''');
        extensionCache.clear(source.id!);
        addTearDown(() => extensionCache.clear(source.id!));
        final service = JsExtensionService(source);
        addTearDown(service.dispose);
        SelectFilter field(List<dynamic> list, String name) =>
            list.whereType<SelectFilter>().singleWhere((f) => f.name == name);
        void choose(List<dynamic> list, String name, String value) {
          final f = field(list, name);
          final index = f.values.indexWhere((v) => v.value == value);
          expect(index, greaterThanOrEqualTo(0));
          f.state = index;
        }

        final draft = (await service.getFilterListAsync()).filters;
        choose(draft, 'Categoria Bunkr Search', 'monti');
        choose(draft, 'Consigliati', 'it');
        choose(draft, 'Cosa cerco', 'gofile-feed');
        final refreshed = await service.getFilterListAsync(
          context: {'filters': copySourceFilters(draft)},
        );
        final initial = copySourceFilters(refreshed.filters);
        final selection = mergeSavedFilterList(refreshed.filters, draft);
        expect(listingFiltersActive(selection, initial), isTrue);
        final page = await service.search('', 1, selection);
        expect(page.list, hasLength(25));
        expect(page.list.first.name, 'Alpi 0');
        expect(page.hasNextPage, isTrue);
        final second = await service.search('', 2, selection);
        expect(second.list.first.name, 'Alpi 25');
        final matching = await service.search('alpi 2999', 1, selection);
        expect(matching.list.single.name, 'Alpi 2999');
        expect(service.runtime.evaluate('feedCalls').stringResult, '1');

        final reset = copySourceFilters(initial);
        final mode = field(reset, 'Cosa cerco');
        expect(mode.values[mode.state].value, 'all');
        expect(field(reset, 'Categoria Bunkr Search').state, 0);
        expect(field(reset, 'Consigliati').state, 0);
        expect(listingFiltersActive(reset, initial), isFalse);
      },
    );
  }

  test(
    '139: un errore durante la lettura dei filtri non rilancia il metodo',
    () async {
      final service = JsExtensionService(
        _source('''
      class DefaultExtension extends MProvider {
        async getFilterList() {
          this.letture = (this.letture || 0) + 1;
          throw new Error('Categorie non disponibili');
        }
      }
    '''),
      );
      addTearDown(service.dispose);
      await expectLater(
        service.getFilterListAsync(),
        throwsA(
          predicate(
            (errore) => errore.toString().contains('Categorie non disponibili'),
          ),
        ),
      );
      expect(service.runtime.evaluate('extention.letture').stringResult, '1');
    },
  );

  test(
    '139: una copertina mancante non carica i video della discussione',
    () async {
      final service = JsExtensionService(
        _source('''
      class DefaultExtension extends MProvider {
        async getForumPosts() { return { posts: [] }; }
        async getDetail() { throw new Error('Caricamento non richiesto'); }
      }
    '''),
      );
      addTearDown(service.dispose);
      expect(await service.browseCover('/discussione/1'), isNull);
    },
  );

  test(
    '139: aprire, cambiare o chiudere il foglio non cambia la ricerca attiva',
    () {
      final original = pmvHavenFilters();
      final active = copySourceFilters(original);
      final draft = copySourceFilters(active);
      (draft[1] as SelectFilter).state = 2;
      expect((active[1] as SelectFilter).state, 0);
      final result = mergeSavedFilterList(copySourceFilters(original), draft);
      expect(listingFiltersActive(result, original), isTrue);
      expect((result[1] as SelectFilter).state, 2);
      expect((original[1] as SelectFilter).state, 0);
      expect(
        listingFiltersActive(copySourceFilters(original), original),
        isFalse,
      );
    },
  );

  test(
    'PMVHaven keeps the chosen select values through the search payload',
    () {
      final defaults = pmvHavenFilters();
      final chosen = fromJsonFilterValuesToList(
        jsonDecode(jsonEncode(filterValuesListToJson(defaults))) as List,
      );
      (chosen[1] as SelectFilter).state = 1;
      (chosen[2] as SelectFilter).state = 1;
      (chosen[3] as SelectFilter).state = 1;

      expect(listingFiltersActive(chosen, defaults), isTrue);

      final revived = reviveFilterList(
        jsonDecode(jsonEncode(filterValuesListToJson(chosen))) as List,
      )!;
      expect((revived[1] as SelectFilter).state, 1);
      expect((revived[2] as SelectFilter).state, 1);
      expect((revived[3] as SelectFilter).state, 1);

      final runtime = getJavascriptRuntime();
      addTearDown(runtime.dispose);
      runtime.evaluate('''
      function filterValue(filters, name) {
        if (!filters || !filters.length) return "";
        for (var i = 0; i < filters.length; i++) {
          var f = filters[i];
          if (!f || f.type_name !== "SelectFilter" || f.name !== name) continue;
          var opt = f.values && f.values[f.state];
          return opt && opt.value != null ? String(opt.value) : "";
        }
        return "";
      }
    ''');
      final payload = jsonEncode(filterValuesListToJson(revived));
      String read(String name) => runtime
          .evaluate('filterValue($payload, ${jsonEncode(name)})')
          .stringResult;
      expect(read('Tipo'), 'playlist');
      expect(read('Ordine'), '-views');
      expect(read('Asiatiche'), 'ja');
    },
  );

  test(
    'a fake extension receives every filter type on page 1 and page 2',
    () async {
      final service = JsExtensionService(_source(_recorder));
      addTearDown(() {
        try {
          service.dispose();
        } catch (_) {}
      });
      final filters = service.getFilterList().filters;
      (filters[1] as SelectFilter).state = 1;
      (filters[2] as CheckBoxFilter).state = true;
      (filters[3] as TriStateFilter).state = 2;
      (filters[4] as TextFilter).state = 'Kyoto';
      (filters[5] as SortFilter).state
        ..index = 0
        ..ascending = true;
      ((filters[6] as GroupFilter).state[0] as CheckBoxFilter).state = true;

      final sent = reviveFilterList(
        jsonDecode(jsonEncode(filterValuesListToJson(filters))) as List,
      )!;
      await service.search('', 1, sent);
      await service.search('', 2, sent);

      final seen = jsonDecode(
        service.runtime.evaluate('JSON.stringify(extention.seen)').stringResult,
      ) as List;
      expect(seen, hasLength(2));
      for (final call in seen) {
        final map = call as Map;
        final payload = map['filters'] as List;
        expect(payload[1]['state'], 1);
        expect(payload[1]['values'][1]['value'], 'playlist');
        expect(payload[2]['state'], isTrue);
        expect(payload[3]['state'], 2);
        expect(payload[4]['state'], 'Kyoto');
        expect(payload[5]['state']['index'], 0);
        expect(payload[5]['state']['ascending'], isTrue);
        expect(payload[6]['state'][0]['state'], isTrue);
      }
      expect(seen[0]['page'], 1);
      expect(seen[1]['page'], 2);
    },
  );

  test('PMVHaven filter view keeps the applied values on page 1, page 2, and reopen', () async {
    final service = JsExtensionService(
      _source('''
class DefaultExtension {
  constructor() { this.seen = []; }
  getFilterList() {
    return [
      { type_name: "SelectFilter", name: "Tipo", state: 0, values: [
        { type_name: "SelectOption", name: "Video", value: "video" },
        { type_name: "SelectOption", name: "Playlist", value: "playlist" }
      ]}
    ];
  }
  async search(query, page, filters) {
    this.seen.push({ page: page, filters: filters });
    return { list: [], hasNextPage: page < 2 };
  }
}
'''),
    );
    addTearDown(() {
      try {
        service.dispose();
      } catch (_) {}
    });

    // Apply in the filter view.
    final applied = service.getFilterList().filters;
    (applied.single as SelectFilter).state = 1;
    final page1 = reviveFilterList(
      jsonDecode(jsonEncode(filterValuesListToJson(applied))) as List,
    )!;
    await service.search('', 1, page1);

    // Scroll loads the next page with the same selection.
    final page2 = reviveFilterList(
      jsonDecode(jsonEncode(filterValuesListToJson(applied))) as List,
    )!;
    await service.search('', 2, page2);

    // Reopening the sheet refreshes the defaults, then puts the selection back.
    final reopened = mergeSavedFilterList(
      service.getFilterList().filters,
      applied,
    );
    expect((reopened.single as SelectFilter).state, 1);

    final seen = jsonDecode(
      service.runtime.evaluate('JSON.stringify(extention.seen)').stringResult,
    ) as List;
    expect(seen, hasLength(2));
    expect(seen[0]['page'], 1);
    expect(seen[1]['page'], 2);
    for (final call in seen) {
      expect(call['filters'][0]['state'], 1);
      expect(call['filters'][0]['values'][1]['value'], 'playlist');
    }
    // The sheet shows the same selection the search calls received.
    expect(
      (applied.single as SelectFilter).state,
      (reopened.single as SelectFilter).state,
    );
  });

  test('a new filter restarts paging after the previous list ended', () {
    final listing = BrowseListingState()
      ..hasNextPage = false
      ..page = 4
      ..loadingMore = true;
    listing.resetForNewQuery();
    expect(listing.page, 1);
    expect(listing.hasNextPage, isTrue);
    expect(listing.loadingMore, isFalse);
    expect(listing.loadMoreError, isNull);
  });

  test('a failed next page keeps the cursor and can be retried', () {
    final listing = BrowseListingState()..page = 1;
    listing.beginLoadMore();
    listing.failLoadMore('PMVHaven non risponde');
    expect(listing.loadingMore, isFalse);
    expect(listing.page, 1);
    expect(listing.nextPage, 2);
    expect(listing.loadMoreError, 'PMVHaven non risponde');
    listing.beginLoadMore();
    listing.finishLoadMore(hasNextPage: true);
    expect(listing.page, 2);
    expect(listing.loadMoreError, isNull);
  });
}
