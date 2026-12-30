import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/modules/browse/widgets/source_code_error_banner.dart';
import 'package:mangayomi/modules/more/settings/browse/providers/browse_state_provider.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/modules/library/providers/library_state_provider.dart';
import 'package:mangayomi/modules/manga/home/providers/state_provider.dart';
import 'package:mangayomi/modules/manga/home/widget/filter_widget.dart';
import 'package:mangayomi/modules/widgets/listview_widget.dart';
import 'package:mangayomi/modules/widgets/progress_center.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/get_latest_updates.dart';
import 'package:mangayomi/eval/model/m_home_section.dart';
import 'package:mangayomi/services/get_popular.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/listing_filters.dart';
import 'package:mangayomi/services/listing_page_cache.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:mangayomi/services/browse_listing_state.dart';
import 'package:mangayomi/services/saved_source_filters.dart';
import 'package:mangayomi/services/source_login.dart';
import 'package:mangayomi/services/missing_cover_fetcher.dart';
import 'package:mangayomi/services/search.dart';
import 'package:mangayomi/services/source_error_message.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/modules/library/widgets/search_text_form_field.dart';
import 'package:mangayomi/modules/manga/home/widget/home_sections_view.dart';
import 'package:mangayomi/modules/manga/home/widget/manga_home_image_card.dart';
import 'package:mangayomi/modules/manga/home/widget/mangas_card_selector.dart';
import 'package:mangayomi/modules/manga/home/widget/saved_searches_sheet.dart';
import 'package:mangayomi/modules/widgets/cover_grid_skeleton.dart';
import 'package:mangayomi/modules/widgets/gridview_widget.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:mangayomi/modules/widgets/tv_menu.dart';
import 'package:mangayomi/utils/platform_utils.dart';

final browseServiceProvider = Provider<GetIsolateService>(
  (ref) => getIsolateService,
);

final saveBrowseFiltersProvider =
    Provider<Future<void> Function(int, List<dynamic>)>(
      (ref) => saveSourceFilters,
    );

class MangaHomeScreen extends ConsumerStatefulWidget {
  final Source source;
  final bool isSearch;
  final bool isLatest;
  final String query;

  /// A genre to browse: picked in the source's filters when it has that one,
  /// searched for as text otherwise.
  final String? genre;
  const MangaHomeScreen({
    required this.source,
    this.query = "",
    this.isSearch = false,
    this.isLatest = false,
    this.genre,
    super.key,
  });

  @override
  ConsumerState<MangaHomeScreen> createState() => _MangaHomeScreenState();
}

class TypeMangaSelector {
  final IconData icon;
  final String title;
  TypeMangaSelector(this.icon, this.title);
}

class _MangaHomeScreenState extends ConsumerState<MangaHomeScreen> {
  bool _isLoading = false;
  final ScrollController _scrollController = ScrollController();
  int _fullDataLength = 50;
  final _listing = BrowseListingState();
  bool get _hasNextPage => _listing.hasNextPage;
  late int _selectedIndex = widget.isLatest
      ? 1
      : widget.isSearch
      ? 2
      : 0;
  late Source source = widget.source;
  late bool isLocal = source.name == "local" && source.lang == "";
  List<dynamic> filters = [];
  int _listingEpoch = 0;
  ProviderSubscription<Future<MPages?>>? _moreSubscription;
  final List<MManga> _mangaList = [];
  late StreamSubscription<List<Manga>> _mangaStreamSub;
  Map<String, Manga> _libraryIndex = {};
  List<TypeMangaSelector> _types(BuildContext context) {
    final l10n = l10nLocalizations(context)!;
    return [
      TypeMangaSelector(Symbols.local_fire_department_rounded, l10n.popular),
      TypeMangaSelector(Symbols.new_releases_rounded, l10n.latest),
      TypeMangaSelector(Symbols.filter_list_rounded, l10n.filter),
    ];
  }

  Future<void> _loadMore() async {
    if (_isLoading || !_hasNextPage) return;
    final generation = _listingEpoch;
    setState(() {
      _isLoading = true;
      _listing.beginLoadMore();
    });
    ProviderSubscription<Future<MPages?>>? subscription;
    try {
      if (source.isFullData == true) {
        _fullDataLength += 50;
        _listing.finishLoadMore(
          hasNextPage: _fullDataLength < _mangaList.length,
        );
        return;
      }
      final page = _listing.nextPage;
      // Una sottoscrizione esplicita permette di annullare anche le pagine
      // successive. Una semplice read() terrebbe vivo il lavoro superato.
      subscription = ref.listenManual<Future<MPages?>>(
        _usesSearch
            ? searchProvider(
                source: source,
                query: _query,
                page: page,
                filterList: filters,
              ).future
            : _selectedIndex == 1
            ? getLatestUpdatesProvider(source: source, page: page).future
            : getPopularProvider(source: source, page: page).future,
        (_, _) {},
      );
      _moreSubscription = subscription;
      final result = await subscription.read();
      if (!mounted || generation != _listingEpoch) return;
      if (result == null) {
        throw StateError('Nessuna risposta dalla fonte. Riprova.');
      }
      final rows = visibleBrowseEntries(result.list);
      _mangaList.addAll(rows);
      _listing.finishLoadMore(hasNextPage: result.hasNextPage);
      _requestMissingCovers(rows);
    } catch (error) {
      if (!mounted || generation != _listingEpoch) return;
      _listing.failLoadMore(
        describeSourceError(error, sourceName: source.name).reason,
      );
    } finally {
      subscription?.close();
      if (mounted && generation == _listingEpoch) {
        _moreSubscription = null;
        setState(() => _isLoading = false);
      }
    }
  }

  void _beginListing() {
    _listingEpoch++;
    _moreSubscription?.close();
    _moreSubscription = null;
    _listing.resetForNewQuery();
    _isLoading = false;
    _fullDataLength = 50;
    _mangaList.clear();
    missingCoverFetcher.cancelPending();
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _retryLoadMore() => unawaited(_loadMore());

  List<MHomeSection> _homeSections = [];

  Timer? _filterReload;
  IsolateCancelToken? _filterRequest;
  IsolateCancelToken? _sectionsRequest;
  bool _filterChecked = false;
  late bool supportsLatest =
      isLocal || (source.supportLatest ?? widget.isLatest);
  bool _filtersReady = false;
  int _filterEpoch = 0;
  List<dynamic> _defaultFilters = const [];
  List<dynamic>? _draft;
  StateSetter? _updateSheet;
  BuildContext? _sheetContext;
  String? _filterError;

  void _stopFilterReload() {
    _filterEpoch++;
    _filterReload?.cancel();
    _filterRequest?.cancel();
    _filterRequest = null;
  }

  Future<void> _reloadFilters({bool initial = false}) async {
    if (isLocal || !mounted) return;
    _stopFilterReload();
    final revision = _filterEpoch;
    final token = _filterRequest = IsolateCancelToken();
    // Chiedi i valori iniziali senza reinviare le scelte della vecchia fonte.
    final snapshot = initial
        ? <dynamic>[]
        : copySourceFilters(_draft ?? filters);
    try {
      final options = await ref
          .read(browseServiceProvider)
          .get<BrowseFilters>(
            source: source,
            serviceType: 'browseFilters',
            filterList: snapshot,
            proxyServer: ref.read(androidProxyServerStateProvider),
            cancelToken: token,
            priority: initial && _filtersReady
                ? IsolateCallPriority.background
                : IsolateCallPriority.user,
          );
      if (!mounted || revision != _filterEpoch) return;
      _filterError = null;
      _filterChecked = true;
      supportsLatest = options.latest;
      final fresh = options.filters;
      if (fresh.isEmpty) return;
      // Alcune estensioni restituiscono la scelta corrente nel campo state.
      // Non farla diventare il nuovo valore di Reset al cambio o alla riapertura.
      if (snapshot.isEmpty ||
          _defaultFilters.isEmpty ||
          !listingFiltersActive(snapshot, _defaultFilters)) {
        _defaultFilters = copySourceFilters(fresh);
      }
      if (initial) {
        final restored = restoreSourceFilters(source.id ?? 0, fresh);
        // Non cambiare la chiave di una ricerca già in corso.
        if (!_usesSearch || !_filtersReady) filters = restored;
      } else if (_draft != null) {
        _draft = snapshot.isEmpty && filters.isEmpty
            ? restoreSourceFilters(source.id ?? 0, fresh)
            : mergeSavedFilterList(fresh, snapshot);
      }
    } catch (error) {
      if (!mounted || revision != _filterEpoch || token.isCancelled) return;
      _filterError = describeSourceError(error, sourceName: source.name).reason;
    } finally {
      if (mounted && revision == _filterEpoch) {
        _filterRequest = null;
        if (initial) {
          _openOnGenre();
          _filtersReady = true;
        }
        setState(() {});
        if (_sheetContext?.mounted == true) _updateSheet?.call(() {});
      }
    }
  }

  void _reloadDependentFilters() {
    _stopFilterReload();
    _filterReload = Timer(const Duration(milliseconds: 250), () {
      if (mounted && _draft != null) unawaited(_reloadFilters());
    });
  }

  Future<void> _selectListing(int index) async {
    if (index != 2) {
      _beginListing();
      activeListingFilters.remove(source.id);
      setState(() {
        _selectedIndex = index;
        _isFiltering = false;
        _isSearch = false;
        _query = '';
        _textEditingController.clear();
      });
      return;
    }
    if (_draft != null) return;
    _draft = copySourceFilters(filters.isNotEmpty ? filters : _defaultFilters);
    _filterError = null;
    unawaited(_reloadFilters());
    final result = await showShioriSheet<String>(
      context,
      title: context.l10n.filter,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          _sheetContext = context;
          _updateSheet = update;
          final values = _draft ?? const [];
          if (values.isEmpty) {
            if (_filterRequest != null) return const ShioriLoading();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_filterError ?? 'Nessun filtro disponibile.'),
                if (_filterError != null)
                  ShioriButton.secondary(
                    label: 'Riprova',
                    onPressed: () {
                      unawaited(_reloadFilters());
                      update(() {});
                    },
                  ),
              ],
            );
          }
          return FilterSheetBody(
            filters: values,
            errorText: _filterError,
            onRetry: () {
              _filterError = null;
              unawaited(_reloadFilters());
              update(() {});
            },
            onChanged: (next) {
              update(() => _draft = next);
              _reloadDependentFilters();
            },
            onReset: () {
              _stopFilterReload();
              update(() {
                _filterError = null;
                _draft = copySourceFilters(_defaultFilters);
              });
            },
            onApply: () {
              _stopFilterReload();
              Navigator.pop(context, 'filter');
            },
            resetLabel: context.l10n.reset,
            applyLabel: 'Applica',
          );
        },
      ),
    );
    _stopFilterReload();
    _sheetContext = null;
    _updateSheet = null;
    final applied = _draft;
    _draft = null;
    if (!mounted || result != 'filter' || applied == null) return;
    _beginListing();
    final snapshot = copySourceFilters(applied);
    setState(() {
      filters = snapshot;
      _selectedIndex = 2;
      _isFiltering = true;
    });
    final id = source.id;
    if (id == null) return;
    if (listingFiltersActive(snapshot, _defaultFilters)) {
      activeListingFilters[id] = snapshot;
    } else {
      activeListingFilters.remove(id);
    }
    // Un solo watch nel build: non fare anche refresh dopo la scrittura.
    unawaited(
      ref.read(saveBrowseFiltersProvider)(id, snapshot).catchError((
        Object error,
      ) {
        recordDiagnosis(
          kind: 'filtri',
          sourceName: source.name,
          message: 'Salvataggio della selezione non riuscito.',
        );
      }),
    );
  }

  Future<void> _loadHomeSections() async {
    if (isLocal) return;
    try {
      _sectionsRequest?.cancel();
      final token = _sectionsRequest = IsolateCancelToken();
      final sections = await ref
          .read(browseServiceProvider)
          .get<List<MHomeSection>?>(
            source: source,
            serviceType: 'getHomeSections',
            cancelToken: token,
            priority: IsolateCallPriority.background,
            proxyServer: ref.read(androidProxyServerStateProvider),
          );
      if (!mounted ||
          token.isCancelled ||
          sections == null ||
          sections.isEmpty) {
        return;
      }
      setState(() => _homeSections = sections);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    // Non eseguire JavaScript sull'isolate della UI durante l'apertura.
    _filtersReady = isLocal || (widget.genre == null && !_usesSearch);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || isLocal) return;
      unawaited(_loadHomeSections());
      unawaited(_reloadFilters(initial: true));
    });
    sourceSessionRevision.addListener(_onSourceSessionChanged);
    _scrollController.addListener(_onScroll);
    _mangaStreamSub = mangaRepository
        .watchBySourceAndLang(source.name, source.lang)
        .listen((mangas) {
          if (mounted) {
            setState(() {
              _libraryIndex = {};
              for (final m in mangas.where(
                (e) => e.sourceId == null || e.sourceId == source.id,
              )) {
                if (m.name == null) continue;
                final existing = _libraryIndex[m.name!];
                // Prefer the record with the lower id (first inserted = real entry).
                // Guards against pre-existing duplicate records in the DB.
                if (existing == null || m.id! < existing.id!) {
                  _libraryIndex[m.name!] = m;
                }
              }
            });
          }
        });
  }

  @override
  void dispose() {
    sourceSessionRevision.removeListener(_onSourceSessionChanged);
    missingCoverFetcher.cancelPending();
    _mangaStreamSub.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _textEditingController.dispose();
    _searchFieldFocus.dispose();
    _postSearchFocus.dispose();
    _stopFilterReload();
    _sectionsRequest?.cancel();
    if (identical(activeListingFilters[source.id], filters)) {
      activeListingFilters.remove(source.id);
    }
    _listingEpoch++;
    _moreSubscription?.close();
    super.dispose();
  }

  /// How far from the end the next page starts loading, so it is there by
  /// the time the reader reaches it. Waiting for the exact end made a fling
  /// stop short of it and left the reader on a "Load more" button.
  static const _prefetchDistance = 600.0;

  void _requestMissingCovers(List<MManga> items) {
    for (final manga in items) {
      final cover = missingCoverFetcher.coverFor(
        widget.source,
        manga,
        onCover: (link, imageUrl) {
          if (!mounted) return;
          setState(() {
            for (final item in _mangaList) {
              if (item.link == link && (item.imageUrl ?? '').trim().isEmpty) {
                item.imageUrl = imageUrl;
              }
            }
          });
        },
      );
      if (cover != null && (manga.imageUrl ?? '').trim().isEmpty) {
        manga.imageUrl = cover;
      }
    }
  }

  void _onScroll() {
    final position = _scrollController.position;
    if (position.extentAfter <= _prefetchDistance &&
        _mangaList.isNotEmpty &&
        _hasNextPage &&
        !_isLoading &&
        _listing.loadMoreError == null &&
        !(_getManga?.isLoading ?? false)) {
      _retryLoadMore();
    }
  }

  Future<void> _promptSaveSearch() async {
    await showSaveSearchPrompt(
      context: context,
      ref: ref,
      source: source,
      query: _query,
    );
  }

  void _showSavedSearches() {
    showSavedSearchesSheet(
      context: context,
      source: source,
      onSelect: _runSavedSearch,
    );
  }

  /// Fetches again whatever the screen shows: a search or filter, the
  /// latest, or the popular list.
  void _onSourceSessionChanged() {
    if (!mounted) return;
    _mangaList.clear();
    _homeSections = [];
    _loadHomeSections();
    _retry();
    setState(() {});
  }

  void _retry() {
    missingCoverFetcher.cancelPending();
    bypassListingCache = true;
    _beginListing();
    if (_usesSearch) {
      ref.invalidate(
        searchProvider(
          source: source,
          query: _query,
          page: 1,
          filterList: filters,
        ),
      );
    } else if (_selectedIndex == 1 && _query.isEmpty) {
      ref.invalidate(getLatestUpdatesProvider(source: source, page: 1));
    } else if (_selectedIndex == 0 && _query.isEmpty) {
      ref.invalidate(getPopularProvider(source: source, page: 1));
    }
  }

  void _openOnGenre() {
    final genre = widget.genre;
    if (genre == null) return;
    _selectedIndex = 2;
    if (selectGenreFilter(filters, genre)) {
      _isFiltering = true;
    } else {
      _isSearch = true;
      _query = genre;
      _textEditingController.text = genre;
    }
  }

  void _runSavedSearch(String query) {
    _beginListing();
    _textEditingController.text = query;
    setState(() {
      _isSearch = true;
      _selectedIndex = 2;
      _query = query;
    });
  }

  late final _textEditingController = TextEditingController(text: widget.query);
  // TV search focus flow: opening search puts focus on the field; submitting
  // hands focus to the next button in the row, so it never reverts to Popular /
  // Latest (which, on revert, would re-select and close the search field).
  final _searchFieldFocus = FocusNode();
  final _postSearchFocus = FocusNode();
  late String _query = widget.query;
  late bool _isSearch = widget.isSearch;
  AsyncValue<MPages?>? _getManga;
  int _length = 0;
  bool _isFiltering = false;

  /// The Filtri / search listing. Page 1 and later pages send [filters].
  bool get _usesSearch =>
      _selectedIndex == 2 || _isFiltering || _query.isNotEmpty;

  Future<void> _onSourceOverflow(int value) async {
    final res = await context.push('/extension_detail', extra: source);
    if (res != null && mounted) {
      setState(() => source = res as Source);
      unawaited(_reloadFilters(initial: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_filtersReady) {
      return const Scaffold(body: ProgressCenter());
    }
    if (_usesSearch) {
      _getManga = ref.watch(
        searchProvider(
          source: source,
          query: _query,
          page: 1,
          filterList: filters,
        ),
      );
    } else if (_selectedIndex == 1 && _query.isEmpty) {
      _getManga = ref.watch(getLatestUpdatesProvider(source: source, page: 1));
    } else if (_selectedIndex == 0 && _query.isEmpty) {
      _getManga = ref.watch(getPopularProvider(source: source, page: 1));
    }
    final l10n = context.l10n;
    final displayType = ref.watch(mangaHomeDisplayTypeStateProvider);
    final displayTypeIcon = switch (displayType) {
      DisplayType.comfortableGrid ||
      DisplayType.compactGrid => Symbols.view_module_rounded,
      _ => Symbols.view_list_rounded,
    };
    return Scaffold(
      appBar: AppBar(
        title: _isSearch
            ? null
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    !isLocal
                        ? "${source.name}"
                        : "${context.l10n.local_source} ${source.itemType.localized(context.l10n)}",
                  ),
                  if (source.notes?.trim().isNotEmpty ?? false)
                    InkWell(
                      onTap: () => showShioriSheet<void>(
                        context,
                        title: source.name ?? '',
                        builder: (context) => Padding(
                          padding: const EdgeInsets.all(ShioriSpace.s16),
                          child: Text(l10n.extension_notes(source.notes!)),
                        ),
                      ),
                      child: Text(
                        [
                          if (source.version?.isNotEmpty == true)
                            'v${source.version}',
                          'Note della fonte',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.shiori.text.meta,
                      ),
                    ),
                ],
              ),
        leading: !_isSearch ? null : Container(),
        actions: [
          _isSearch
              ? SeachFormTextField(
                  onFieldSubmitted: (submit) {
                    _beginListing();
                    setState(() {
                      if (submit.isNotEmpty) {
                        _selectedIndex = 2;

                        _query = submit;
                      } else {
                        _query = '';
                        _isFiltering = false;
                        _selectedIndex = 0;
                      }
                    });
                    // Hand focus to the next button in the row so it never
                    // reverts to Popular / Latest.
                    if (isTv) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _postSearchFocus.requestFocus();
                      });
                    }
                  },
                  onChanged: (value) {},
                  onSuffixPressed: () {
                    _textEditingController.clear();
                    _beginListing();
                    _selectedIndex = 0;
                    _isFiltering = false;
                    _query = "";
                    setState(() {});
                  },
                  onPressed: () {
                    setState(() {
                      if (_textEditingController.text.isEmpty) {
                        _isSearch = false;
                        _query = "";
                        _isFiltering = false;
                        _selectedIndex = 0;
                        _textEditingController.clear();
                        _beginListing();
                      } else {
                        Navigator.pop(context);
                      }
                    });
                  },
                  controller: _textEditingController,
                  focusNode: _searchFieldFocus,
                )
              : IconButton(
                  tooltip: MaterialLocalizations.of(context).searchFieldLabel,
                  splashRadius: 20,
                  onPressed: () {
                    setState(() {
                      _isSearch = true;
                    });
                    // Force focus onto the field so it doesn't revert to the
                    // previously focused pill while the search button unmounts.
                    if (isTv) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _searchFieldFocus.requestFocus();
                      });
                    }
                  },
                  icon: Icon(
                    Symbols.search_rounded,
                    fill: 1,
                    color: context.shiori.color.fgMuted,
                  ),
                ),
          if (isTv)
            IconButton(
              tooltip: context.l10n.change_display_mode,
              focusNode: _postSearchFocus,
              icon: Icon(displayTypeIcon),
              onPressed: () async {
                const order = [
                  DisplayType.comfortableGrid,
                  DisplayType.compactGrid,
                  DisplayType.list,
                ];
                final current = ref.read(mangaHomeDisplayTypeStateProvider);
                final picked = await showTvMenu(
                  context,
                  title: context.l10n.display_mode,
                  options: [
                    TvMenuOption(
                      context.l10n.comfortable_grid,
                      selected: current == DisplayType.comfortableGrid,
                    ),
                    TvMenuOption(
                      context.l10n.compact_grid,
                      selected: current == DisplayType.compactGrid,
                    ),
                    TvMenuOption(
                      context.l10n.list,
                      selected: current == DisplayType.list,
                    ),
                  ],
                );
                if (picked != null) {
                  ref
                      .read(mangaHomeDisplayTypeStateProvider.notifier)
                      .setMangaHomeDisplayType(order[picked]);
                }
              },
            )
          else
            ShioriMenuButton(
              icon: displayTypeIcon,
              tooltip: l10n.display_mode,
              items: [
                for (final (type, label) in [
                  (DisplayType.comfortableGrid, l10n.comfortable_grid),
                  (DisplayType.compactGrid, l10n.compact_grid),
                  (DisplayType.list, l10n.list),
                ])
                  ShioriMenuItem(
                    label: label,
                    checked: displayType == type,
                    onSelected: () => ref
                        .read(mangaHomeDisplayTypeStateProvider.notifier)
                        .setMangaHomeDisplayType(type),
                  ),
                null,
                ShioriMenuItem(
                  label: l10n.save_search,
                  icon: Symbols.bookmark_add_rounded,
                  onSelected: _promptSaveSearch,
                ),
                ShioriMenuItem(
                  label: l10n.saved_searches,
                  icon: Symbols.bookmarks_rounded,
                  onSelected: _showSavedSearches,
                ),
              ],
            ),
          if (!isLocal)
            if (isTv)
              IconButton(
                tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                icon: const Icon(Symbols.more_vert_rounded, fill: 1),
                onPressed: () async {
                  final picked = await showTvMenu(
                    context,
                    title: source.name ?? '',
                    options: [TvMenuOption(context.l10n.settings)],
                  );
                  if (picked != null && mounted) _onSourceOverflow(picked);
                },
              )
            else
              ShioriMenuButton(
                tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                items: [
                  ShioriMenuItem(
                    label: l10n.settings,
                    icon: Symbols.settings_rounded,
                    onSelected: () => _onSourceOverflow(0),
                  ),
                ],
              ),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(AppBar().preferredSize.height * 0.8),
          child: Column(
            children: [
              SizedBox(
                width: context.width(1),
                height: 45,
                child: SuperListView.builder(
                  scrollDirection: Axis.horizontal,
                  shrinkWrap: true,
                  itemCount: 3,
                  itemBuilder: (context, index) {
                    if (index == 2 &&
                        (isLocal ||
                            (_filterChecked &&
                                _defaultFilters.isEmpty &&
                                _filterError == null &&
                                _filterRequest == null))) {
                      return const SizedBox.shrink();
                    }
                    if (!supportsLatest && index == 1) {
                      return const SizedBox.shrink();
                    }
                    return MangasCardSelector(
                      icon: _types(context)[index].icon,
                      selected: _selectedIndex == index,
                      text: _types(context)[index].title,
                      onPressed: () => _selectListing(index),
                    );
                  },
                ),
              ),
              Container(
                color: context.shiori.color.accentInk,
                height: 0.3,
                width: context.width(1),
              ),
            ],
          ),
        ),
      ),
      // In developer mode, what failed in the source's code, on the page.
      body: Column(
        children: [
          SourceCodeErrorBanner(source: source),
          if (_homeSections.isNotEmpty)
            HomeSectionsView(
              key: ValueKey(sourceSessionRevision.value),
              source: source,
              sections: _homeSections,
              filters: filters,
              libraryIndex: _libraryIndex,
              proxyServer: ref.read(androidProxyServerStateProvider),
            ),
          Expanded(
            child: _getManga!.isLoading
                // Fetching a source page is the app's longest routine wait. Lay out
                // the grid the covers will land in rather than a centred spinner;
                // the list mode has no fixed cell shape to stand in for, so it keeps
                // the spinner.
                ? (displayType == DisplayType.list
                      ? const ProgressCenter()
                      : Consumer(
                          builder: (context, ref, child) => CoverGridSkeleton(
                            gridSize: ref.watch(
                              libraryGridSizeStateProvider(
                                itemType: source.itemType,
                              ),
                            ),
                            childAspectRatio:
                                displayType == DisplayType.comfortableGrid
                                ? 0.642
                                : 0.69,
                          ),
                        ))
                : _getManga!.when(
                    data: (data) {
                      if (_listing.page == 1) {
                        _listing.hasNextPage = data!.hasNextPage;
                      } else if (_hasNextPage && !data!.hasNextPage) {
                        _listing.hasNextPage = false;
                      }
                      if (_listing.page == 1 &&
                          _mangaList.isEmpty &&
                          data!.list.isNotEmpty) {
                        final visible = visibleBrowseEntries(data.list);
                        _mangaList.addAll(visible);
                        _requestMissingCovers(visible);
                      }
                      Widget buildProgressIndicator() {
                        if (_listing.loadMoreError != null) {
                          return Padding(
                            padding: const EdgeInsets.all(ShioriSpace.s16),
                            child: Column(
                              children: [
                                Text(
                                  _listing.loadMoreError!,
                                  textAlign: TextAlign.center,
                                  style: context.shiori.text.meta,
                                ),
                                const SizedBox(height: ShioriSpace.s8),
                                ShioriButton.secondary(
                                  label: l10n.retry,
                                  icon: Symbols.refresh_rounded,
                                  onPressed: _retryLoadMore,
                                ),
                              ],
                            ),
                          );
                        }
                        return !_hasNextPage
                            ? Container()
                            : _isLoading
                            ? const Center(
                                child: SizedBox(
                                  height: 100,
                                  width: 200,
                                  child: Center(child: ShioriLoading.inline()),
                                ),
                              )
                            : Padding(
                                padding: const EdgeInsets.all(ShioriSpace.s16),
                                child: Center(
                                  child: ShioriButton.secondary(
                                    label: l10n.load_more,
                                    icon: Symbols.expand_more_rounded,
                                    onPressed: () {
                                      if (!_getManga!.isLoading) {
                                        _retryLoadMore();
                                      }
                                    },
                                  ),
                                ),
                              );
                      }

                      if (_mangaList.isEmpty) {
                        if (_isLoading) return const ProgressCenter();
                        final retry = _listing.loadMoreError;
                        return ShioriEmptyState(
                          icon: Symbols.search_off_rounded,
                          title: l10n.no_result,
                          message:
                              retry ??
                              (_hasNextPage ? l10n.page(_listing.page) : null),
                          actionLabel: _hasNextPage
                              ? (retry == null ? l10n.load_more : l10n.retry)
                              : null,
                          onAction: _hasNextPage ? _retryLoadMore : null,
                          compact: true,
                        );
                      }
                      _length = source.isFullData!
                          ? _fullDataLength
                          : _mangaList.length;
                      _length = (_mangaList.length < _length
                          ? _mangaList.length
                          : _length);
                      final isComfortableGrid =
                          displayType == DisplayType.comfortableGrid;
                      return Padding(
                        padding: const EdgeInsets.only(top: ShioriSpace.s12),
                        child: Column(
                          children: [
                            Flexible(
                              child: displayType == DisplayType.list
                                  ? SuperListViewWidget(
                                      controller: _scrollController,
                                      itemCount: _length + 1,
                                      itemBuilder: (context, index) {
                                        if (index == _length) {
                                          return buildProgressIndicator();
                                        }
                                        return MangaHomeImageCardListTile(
                                          itemType: source.itemType,
                                          manga: _mangaList[index],
                                          source: source,
                                          libraryManga:
                                              _libraryIndex[_mangaList[index]
                                                  .name],
                                        );
                                      },
                                    )
                                  : Consumer(
                                      builder: (context, ref, child) {
                                        final gridSize = ref.watch(
                                          libraryGridSizeStateProvider(
                                            itemType: source.itemType,
                                          ),
                                        );

                                        return GridViewWidget(
                                          gridSize: gridSize,
                                          controller: _scrollController,
                                          itemCount: _length + 1,
                                          childAspectRatio: isComfortableGrid
                                              ? 0.642
                                              : 0.69,
                                          itemBuilder: (context, index) {
                                            if (index == _length) {
                                              return buildProgressIndicator();
                                            }
                                            return MangaHomeImageCard(
                                              autofocus:
                                                  isTv &&
                                                  index == 0 &&
                                                  !_isSearch,
                                              itemType: source.itemType,
                                              manga: _mangaList[index],
                                              source: source,
                                              isComfortableGrid:
                                                  isComfortableGrid,
                                              libraryManga:
                                                  _libraryIndex[_mangaList[index]
                                                      .name],
                                            );
                                          },
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                      );
                    },
                    // Retry with the provider this view reads, or open the
                    // source in the browser, the way past a Cloudflare check.
                    error: (error, stackTrace) => ErrorState(
                      message: describeSourceError(
                        error,
                        sourceName: source.name,
                      ).reason,
                      // The stack too in developer mode, to see where it broke.
                      detail: ref.watch(developerModeStateProvider)
                          ? '$error\n\n$stackTrace'
                          : describeSourceError(
                              error,
                              sourceName: source.name,
                            ).detail,
                      onRetry: _retry,
                    ),
                    loading: () => const ShioriLoading(),
                  ),
          ),
        ],
      ),
    );
  }
}
