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
import 'package:mangayomi/services/get_filter_list.dart';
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
import 'package:mangayomi/services/supports_latest.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/modules/library/widgets/search_text_form_field.dart';
import 'package:mangayomi/modules/manga/home/widget/home_sections_view.dart';
import 'package:mangayomi/modules/manga/home/widget/manga_home_image_card.dart';
import 'package:mangayomi/modules/manga/home/widget/mangas_card_selector.dart';
import 'package:mangayomi/modules/manga/home/widget/saved_searches_sheet.dart';
import 'package:mangayomi/modules/widgets/cover_grid_skeleton.dart';
import 'package:mangayomi/modules/widgets/gridview_widget.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:marquee/marquee.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:mangayomi/modules/widgets/tv_menu.dart';
import 'package:mangayomi/utils/platform_utils.dart';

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
  late List<dynamic> filters = isLocal
      ? []
      : restoreSourceFilters(source.id ?? 0, getFilterList(source: source));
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

  Future<MPages?> _loadMore() async {
    MPages? mangaRes;
    if (_isLoading) {
      try {
        if (source.isFullData!) {
          await Future.delayed(const Duration(milliseconds: 500));
          _fullDataLength = _fullDataLength + 50;
        } else if (_usesSearch) {
          // Same list the sheet shows. Page 2 must not fall back to defaults.
          mangaRes = await ref.read(
            searchProvider(
              source: source,
              query: _query,
              page: _listing.nextPage,
              filterList: filters,
            ).future,
          );
        } else if (_selectedIndex == 1 && !_isSearch && _query.isEmpty) {
          mangaRes = await ref.read(
            getLatestUpdatesProvider(
              source: source,
              page: _listing.nextPage,
            ).future,
          );
        } else if (_selectedIndex == 0 && !_isSearch && _query.isEmpty) {
          mangaRes = await ref.read(
            getPopularProvider(source: source, page: _listing.nextPage).future,
          );
        }
        if (mangaRes != null && mounted) {
          setState(() {
            _listing.finishLoadMore(hasNextPage: mangaRes!.hasNextPage);
            _isLoading = false;
          });
        }
      } catch (error) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _listing.failLoadMore(
              describeSourceError(error, sourceName: source.name).reason,
            );
          });
        }
      }
    }

    return mangaRes;
  }

  void _beginListing() {
    _listing.resetForNewQuery();
    _isLoading = false;
    _mangaList.clear();
  }

  void _retryLoadMore() {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _listing.beginLoadMore();
    });
    _loadMore().then((value) {
      if (mounted && value != null) {
        setState(() {
          _mangaList.addAll(value.list);
          _requestMissingCovers(value.list);
        });
      }
    });
  }

  List<MHomeSection> _homeSections = [];

  Timer? _filterReload;
  StateSetter? _filterSheetSetState;
  bool _filtersReady = false;
  int _filterEpoch = 0;
  List<dynamic> _defaultFilters = const [];

  /// First paint uses the synchronous list. This then awaits an async
  /// getFilterList so a Promise is not dropped.
  Future<void> _reloadFilters({bool restore = true}) async {
    if (isLocal) return;
    try {
      final fresh = await getIsolateService.get<List<dynamic>>(
        source: source,
        serviceType: 'getFilterListContext',
        filterList: filters,
        proxyServer: ref.read(androidProxyServerStateProvider),
      );
      if (!mounted || fresh.isEmpty) return;
      // A reload that started before Apply must not put the defaults back.
      if (restore && _filterEpoch > 0) return;
      final next = restore
          ? restoreSourceFilters(source.id ?? 0, fresh)
          : mergeSavedFilterList(fresh, filters);
      _defaultFilters = fresh;
      setState(() => filters = next);
      _filterSheetSetState?.call(() {});
    } catch (_) {}
  }

  void _reloadDependentFilters() {
    _filterReload?.cancel();
    _filterReload = Timer(const Duration(milliseconds: 250), () {
      _reloadFilters(restore: false);
    });
  }

  Future<void> _loadHomeSections() async {
    if (isLocal) return;
    try {
      final sections = await getIsolateService.get<List<MHomeSection>?>(
        source: source,
        serviceType: 'getHomeSections',
        proxyServer: ref.read(androidProxyServerStateProvider),
      );
      if (!mounted || sections == null || sections.isEmpty) return;
      setState(() => _homeSections = sections);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _defaultFilters = filters;
    _openOnGenre();
    // The listing starts immediately unless a saved filter or a genre has to
    // be applied first. Waiting on every source blocked the home screen for
    // the isolate timeout.
    final waitForFilters =
        !isLocal &&
        (widget.genre != null || sourceHasSavedFilters(source.id ?? 0));
    _filtersReady = !waitForFilters;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadHomeSections();
      _reloadFilters().whenComplete(() {
        if (mounted && !_filtersReady) setState(() => _filtersReady = true);
      });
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
    _filterReload?.cancel();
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
    if (position.pixels >= position.maxScrollExtent - _prefetchDistance) {
      if (_mangaList.isNotEmpty &&
          _hasNextPage &&
          !_isLoading &&
          !(_getManga?.isLoading ?? false)) {
        setState(() {
          _isLoading = true;
          _listing.beginLoadMore();
        });
        _loadMore().then((value) {
          if (mounted && value != null) {
            setState(() {
              _mangaList.addAll(value.list);
              _requestMissingCovers(value.list);
            });
          }
        });
      }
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
    } else if (_selectedIndex == 1 && !_isSearch && _query.isEmpty) {
      ref.invalidate(getLatestUpdatesProvider(source: source, page: 1));
    } else if (_selectedIndex == 0 && !_isSearch && _query.isEmpty) {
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
  bool get _usesSearch => _isFiltering || (_isSearch && _query.isNotEmpty);
  late final supportsLatest = isLocal
      ? true
      : ref.watch(supportsLatestProvider(source: source));
  late final filterList = isLocal ? [] : getFilterList(source: source);
  Future<void> _onSourceOverflow(int value) async {
    final res = await context.push('/extension_detail', extra: source);
    if (res != null && mounted) setState(() => source = res as Source);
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
                  source.notes != null && source.notes!.isNotEmpty
                      ? SizedBox(
                          height: 20,
                          child: Marquee(
                            text: l10n.extension_notes(source.notes!),
                            style: context.shiori.text.meta,
                            blankSpace: 40.0,
                            velocity: 30.0,
                            pauseAfterRound: const Duration(seconds: 1),
                            startPadding: 10.0,
                          ),
                        )
                      : Container(),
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
                    _mangaList.clear();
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
                    if (filterList.isEmpty && index == 2) {
                      return const SizedBox.shrink();
                    }
                    if (!supportsLatest && index == 1) {
                      return const SizedBox.shrink();
                    }
                    return MangasCardSelector(
                      icon: _types(context)[index].icon,
                      selected: _selectedIndex == index,
                      text: _types(context)[index].title,
                      onPressed: () async {
                        // Switch immediately. Waiting on getFilterList behind a
                        // slow source made Popular / Latest look frozen.
                        if (index != 2) {
                          // Switching Popolari / Recenti resets the listing
                          // filters, as before.
                          missingCoverFetcher.cancelPending();
                          _beginListing();
                          if (source.id != null) {
                            activeListingFilters.remove(source.id!);
                          }
                          setState(() {
                            _selectedIndex = index;
                            _isFiltering = false;
                            _isSearch = false;
                            _query = "";
                            _textEditingController.clear();
                          });
                        }
                        // Inside the filter view, the sheet shows the same
                        // list the catalog was loaded with. Reloading
                        // getFilterList() would show a selection the request
                        // did not send.
                        final keepApplied = index == 2 && _isFiltering;
                        if (!keepApplied) {
                          filters = restoreSourceFilters(
                            source.id ?? 0,
                            getFilterList(source: source),
                          );
                          try {
                            final fresh = await getIsolateService
                                .get<List<dynamic>>(
                                  source: source,
                                  serviceType: 'getFilterListContext',
                                  filterList: filters,
                                  proxyServer: ref.read(
                                    androidProxyServerStateProvider,
                                  ),
                                );
                            if (fresh.isNotEmpty) {
                              _defaultFilters = fresh;
                              filters = restoreSourceFilters(
                                source.id ?? 0,
                                fresh,
                              );
                            }
                          } catch (_) {}
                        }
                        if (!mounted || !context.mounted) return;
                        if (index == 2) {
                          final result = await showShioriSheet<String>(
                            context,
                            title: l10n.filter,
                            builder: (context) => StatefulBuilder(
                              builder: (context, setSheetState) {
                                _filterSheetSetState = setSheetState;
                                return FilterSheetBody(
                                  filters: filters,
                                  onChanged: (values) {
                                    filters = values;
                                    setSheetState(() {});
                                    _reloadDependentFilters();
                                  },
                                  onReset: () => setSheetState(() {
                                    filters = getFilterList(source: source);
                                    _defaultFilters = filters;
                                  }),
                                  onApply: () =>
                                      Navigator.pop(context, 'filter'),
                                  resetLabel: l10n.reset,
                                  applyLabel: l10n.filter,
                                );
                              },
                            ),
                          );
                          _filterSheetSetState = null;
                          if (result == 'filter') {
                            missingCoverFetcher.cancelPending();
                            _beginListing();
                            final defaults = _defaultFilters.isEmpty
                                ? getFilterList(source: source)
                                : _defaultFilters;
                            final active = listingFiltersActive(
                              filters,
                              defaults,
                            );
                            _filterEpoch++;
                            if (mounted) {
                              setState(() {
                                // Apply opens the filter listing and search
                                // receives these filters on every page.
                                _selectedIndex = 2;
                                _isFiltering = active;
                              });
                            }
                            if (source.id != null) {
                              if (active) {
                                activeListingFilters[source.id!] = filters;
                              } else {
                                activeListingFilters.remove(source.id!);
                              }
                              await saveSourceFilters(source.id!, filters);
                            }
                            _getManga = ref.refresh(
                              searchProvider(
                                source: source,
                                query: _query,
                                page: 1,
                                filterList: filters,
                              ),
                            );
                          }
                        }
                      },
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
                      if (_mangaList.isEmpty && data!.list.isNotEmpty) {
                        _mangaList.addAll(visibleBrowseEntries(data.list));
                        _requestMissingCovers(data.list);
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
                        return !(data!.list.isNotEmpty &&
                                (data.hasNextPage || _hasNextPage))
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

                      if (data!.list.isEmpty) {
                        return ShioriEmptyState(
                          icon: Symbols.search_off_rounded,
                          title: l10n.no_result,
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
