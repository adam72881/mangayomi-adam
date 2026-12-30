import 'dart:async';

import 'package:mangayomi/modules/manga/detail/episode_watch_progress.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/manga/detail/widgets/missing_chapters_label.dart';
import 'package:mangayomi/modules/manga/detail/widgets/chapter_selection_reset_scope.dart';
import 'package:mangayomi/modules/manga/detail/widgets/chapter_quick_filters.dart';
import 'package:mangayomi/services/entry_cover_view_store.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/library/library_screen.dart';
import 'package:mangayomi/modules/library/providers/library_filter_provider.dart';
import 'package:mangayomi/modules/library/providers/local_archive.dart';
import 'package:mangayomi/modules/manga/detail/chapter_bulk_actions.dart';
import 'package:mangayomi/modules/manga/detail/detail_overflow_actions.dart';
import 'package:mangayomi/modules/manga/detail/providers/isar_providers.dart';
import 'package:mangayomi/modules/manga/detail/providers/state_providers.dart';
import 'package:mangayomi/modules/manga/detail/tv/tv_anime_detail_view.dart';
import 'package:mangayomi/modules/manga/detail/widgets/chapter_filter_sort_bottom_sheet.dart';
import 'package:mangayomi/modules/manga/detail/widgets/detail_app_bar.dart';
import 'package:mangayomi/modules/manga/detail/widgets/detail_banner.dart';
import 'package:mangayomi/modules/manga/detail/widgets/manga_info_header.dart';
import 'package:mangayomi/modules/manga/detail/widgets/split_chapters_dialog.dart';
import 'package:mangayomi/modules/manga/detail/widgets/chapter_list_tile_widget.dart';
import 'package:mangayomi/modules/manga/download/providers/download_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/services/episode_pages.dart';
import 'package:mangayomi/services/episode_page_store.dart';
import 'package:mangayomi/services/source_error_message.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:mangayomi/modules/widgets/bottom_select_bar.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/riverpod.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:mangayomi/modules/manga/detail/widgets/read_action.dart';
import 'package:mangayomi/modules/more/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_discussion_controller.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_discussion_view.dart';
import 'package:mangayomi/services/forum/forum_entry_store.dart';
import 'package:mangayomi/services/forum/forum_history_store.dart';

class MangaDetailView extends ConsumerStatefulWidget {
  final Widget? titleDescription;
  final List<Color>? backButtonColors;
  final Widget? action;
  final Manga? manga;
  final bool sourceExist;
  final Function(bool) checkForUpdate;
  final ItemType itemType;

  const MangaDetailView({
    super.key,
    this.titleDescription,
    this.backButtonColors,
    this.action,
    required this.sourceExist,
    required this.manga,
    required this.checkForUpdate,
    required this.itemType,
  });

  @override
  ConsumerState<MangaDetailView> createState() => _MangaDetailViewState();
}

class _MangaDetailViewState extends ConsumerState<MangaDetailView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  String _entryQuery = '';
  bool _episodeLoadPaused = false;
  bool _episodeCurrent = false;
  bool _episodeRestored = false;
  final _autoTimer = EpisodeAutoTimer();

  bool get _foreground {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  bool get _canContinue =>
      mounted &&
      _episodeRestored &&
      _episodeCurrent &&
      _foreground &&
      !_discussionTab &&
      widget.sourceExist &&
      !isTv;

  void _scheduleEpisodes() {
    final id = widget.manga?.id;
    if (id == null) return;
    _autoTimer.update(
      state: episodePageStore.get(id),
      visible: _canContinue,
      paused: _episodeLoadPaused || episodeRefreshErrors.containsKey(id),
      busy:
          episodePageLoads.containsKey(id) ||
          episodeRefreshLoads.containsKey(id),
      load: () => _loadMoreEpisodes(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _scheduleEpisodes();
    } else {
      _autoTimer.cancel();
    }
  }

  void _onProgress() {
    if (!mounted || episodeProgressRevision.value.$1 != widget.manga?.id) {
      return;
    }
    setState(() {});
  }

  Future<void> _restoreEpisodes() async {
    final manga = widget.manga;
    final id = manga?.id;
    if (manga == null ||
        id == null ||
        !widget.sourceExist ||
        manga.lang == null ||
        manga.source == null) {
      return;
    }
    // Solo le estensioni JavaScript possono offrire un cursore di episodi.
    // Una scheda locale o non più installata non deve aprire questo archivio.
    final source = getSource(
      manga.lang!,
      manga.source!,
      manga.sourceId,
      installedOnly: true,
    );
    if (source?.sourceCodeLanguage != SourceCodeLanguage.javascript) return;
    try {
      await restoreEpisodePage(id, manga: manga);
    } catch (_) {
      if (mounted) {
        botToast('Impossibile leggere il punto di ripresa delle pagine.');
      }
      return;
    }
    if (mounted && widget.manga?.id == id) {
      setState(() => _episodeRestored = true);
    }
  }

  @override
  void didUpdateWidget(MangaDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.manga?.id != widget.manga?.id ||
        oldWidget.sourceExist != widget.sourceExist ||
        oldWidget.manga?.favorite != widget.manga?.favorite) {
      _autoTimer.cancel();
      _episodeRestored = false;
      _restoreEpisodes();
    }
  }

  bool _coverView = false;
  bool _hasDiscussion = false;
  bool _discussionTab = false;
  final _forumController = ForumDiscussionController();
  late final ScrollController _discussionScrollController;
  List<Chapter> _visibleChapters = const [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    episodeProgressRevision.addListener(_onProgress);
    final mangaId = widget.manga?.id;
    if (mangaId != null) {
      _restoreEpisodes();
      _coverView = entryCoverViewStore.coverView(mangaId);
      entryCoverViewStore.load().then((_) {
        if (!mounted) return;
        final saved = entryCoverViewStore.coverView(mangaId);
        if (saved != _coverView) setState(() => _coverView = saved);
      });
      _hasDiscussion = forumEntryStore.hasDiscussion(mangaId);
      forumEntryStore.load().then((_) {
        if (!mounted) return;
        final saved = forumEntryStore.hasDiscussion(mangaId);
        if (saved != _hasDiscussion) setState(() => _hasDiscussion = saved);
      });
      _forumController.addListener(() {
        if (mounted) setState(() {});
      });
    }
    _discussionScrollController = ScrollController();
    _scrollController = ScrollController()
      ..addListener(() {
        ref.read(offetProvider.notifier).state = _scrollController.offset;
        final position = _scrollController.position;
        if (!_episodeLoadPaused &&
            episodePageStore.get(widget.manga!.id!)?.autoContinue != true &&
            position.pixels >= position.maxScrollExtent - 400) {
          _loadMoreEpisodes();
        }
      });
  }

  @override
  void dispose() {
    _autoTimer.cancel();
    episodeProgressRevision.removeListener(_onProgress);
    WidgetsBinding.instance.removeObserver(this);
    if (!isTv) cancelEpisodePageLoad(widget.manga?.id);
    _scrollController.dispose();
    _discussionScrollController.dispose();
    _forumController.dispose();
    _listController.dispose();
    super.dispose();
  }

  /// One-time notice (per screen open) when some chapters have no
  /// detectable number — sort/dedup can't place them reliably.
  void _notifyUnrecognizedChapterNumbers() {
    if (_shownUnrecognizedNotice) return;
    final count = widget.manga!.unrecognizedChapterNumberCount();
    if (count == 0) return;
    _shownUnrecognizedNotice = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final l10n = l10nLocalizations(context)!;
      botToast(l10n.unrecognized_chapter_numbers(count), second: 5);
    });
  }

  final offetProvider = StateProvider(() => 0.0);
  bool _shownUnrecognizedNotice = false;
  late final ScrollController _scrollController;

  /// Lets "Current chapter" scroll a list of a thousand chapters to the one
  /// being read, without laying out everything in between.
  final _listController = ListController();

  /// Scrolls to [chapter] in [chapters], or does nothing when it is not in
  /// the list as filtered now.
  void _jumpTo(List<Chapter> chapters, Chapter chapter) {
    final index = chapters.indexWhere((c) => c.id == chapter.id);
    if (index < 0) return;
    _listController.animateToItem(
      // The header is the list's first item.
      index: index + 1,
      scrollController: _scrollController,
      alignment: 0.3,
      duration: (_) => ShioriMotion.of(context, ShioriMotion.enter),
      curve: (_) => ShioriMotion.enterCurve,
    );
  }

  late final isLocalArchive = widget.manga!.isLocalArchive ?? false;

  /// The detail overflow actions, shared by the popup menu off-TV and the
  /// centred TV menu.
  Future<void> _onDetailOverflow(int value) {
    if (value == 7) {
      _openRandomEpisode();
      return Future.value();
    }
    return handleDetailOverflowAction(
      value: value,
      context: context,
      ref: ref,
      manga: widget.manga!,
      isLocalArchive: isLocalArchive,
      checkForUpdate: widget.checkForUpdate,
    );
  }

  void _openRandomEpisode() {
    final chapters = [
      for (final chapter in _visibleChapters)
        if (isPlayableChapter(chapter)) chapter,
    ];
    if (chapters.isEmpty) return;
    final pick =
        chapters[DateTime.now().millisecondsSinceEpoch % chapters.length];
    pick.pushToReaderView(context, ignoreIsRead: true);
  }

  Future<void> _selectDetailTab(bool discussion) async {
    final manga = widget.manga;
    if (manga?.id == null) return;
    await forumHistoryStore.load();
    final key = forumThreadKey(
      sourceId: manga!.sourceId ?? 0,
      url: manga.link ?? '',
    );
    final current = forumHistoryStore.get(key);
    if (_discussionTab) {
      if (_discussionScrollController.hasClients) {
        await forumHistoryStore.put(
          key,
          current.copyWith(
            discussionScroll: _discussionScrollController.offset,
          ),
        );
      }
    } else if (_scrollController.hasClients) {
      await forumHistoryStore.put(
        key,
        current.copyWith(videoScroll: _scrollController.offset),
      );
    }
    if (!mounted) return;
    setState(() => _discussionTab = discussion);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final saved = forumHistoryStore.get(key);
      if (!discussion &&
          _scrollController.hasClients &&
          saved.videoScroll > 0) {
        _scrollController.jumpTo(saved.videoScroll);
      }
    });
  }

  Future<void> _toggleCoverView() async {
    final mangaId = widget.manga?.id;
    if (mangaId == null) return;
    final next = !_coverView;
    setState(() => _coverView = next);
    await entryCoverViewStore.setCoverView(mangaId, next);
  }

  @override
  Widget build(BuildContext context) {
    // On Android TV, anime gets a dedicated d-pad split detail (info left,
    // episodes right). Manga/novel and phones/desktop keep the classic detail.
    if (isTv && widget.itemType == ItemType.anime) {
      return TvAnimeDetailView(manga: widget.manga!);
    }
    _episodeCurrent =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    _scheduleEpisodes();
    // Watch all sort/filter providers so the list rebuilds whenever
    // the user changes settings in _showDraggableMenu().
    ref.watch(scanlatorsFilterStateProvider(widget.manga!));
    ref.watch(sortChapterStateProvider(mangaId: widget.manga!.id!));
    ref.watch(chapterFilterUnreadStateProvider(mangaId: widget.manga!.id!));
    ref.watch(chapterFilterBookmarkedStateProvider(mangaId: widget.manga!.id!));
    ref.watch(chapterFilterDownloadedStateProvider(mangaId: widget.manga!.id!));
    final chapters = ref.watch(
      getChaptersStreamProvider(mangaId: widget.manga!.id!),
    );
    return ChapterSelectionResetScope(
      child: chapters.when(
        data: (stored) {
          final paging = episodePageStore.get(widget.manga!.id!);
          List<Chapter> chapters = widget.manga!
              .getSortedFilteredChapters(
                progressive: paging?.autoContinue == true ? stored : null,
                oldestFirst: paging?.oldestFirst ?? false,
              )
              .where((chapter) {
                final query = _entryQuery.trim().toLowerCase();
                if (query.isEmpty) return true;
                return (chapter.name ?? '').toLowerCase().contains(query) ||
                    episodeDurationLabel(chapter)
                        .toLowerCase()
                        .contains(query) ||
                    (chapter.downloadSize ?? '').toLowerCase().contains(
                      query,
                    ) ||
                    (chapter.resolution ?? '').toLowerCase().contains(query);
              })
              .toList();
          chapters = chapters
              .where(
                (chapter) =>
                    !photoOnlyFolderLinks.contains(chapter.url ?? '') &&
                    !isPhotoEntry(
                      kind: chapter.kind,
                      mediaType: chapter.mediaType,
                      url: chapter.url,
                      name: chapter.name,
                    ),
              )
              .toList();
          _visibleChapters = chapters;
          ref.read(chaptersListttStateProvider.notifier).set(chapters);
          if (stored.isEmpty) {
            final item = widget.manga!;
            final photos = albumPhotosFor(item.id, item.sourceId, item.link);
            if (photos.isNotEmpty) return _albumPreview(photos);
          }
          if (paging?.autoContinue != true) _notifyUnrecognizedChapterNumbers();
          return _buildWidget(chapters: chapters);
        },
        error: (Object error, StackTrace stackTrace) {
          return ErrorState(detail: error.toString());
        },
        loading: () {
          return _buildWidget(chapters: widget.manga!.chapters.toList());
        },
      ),
    );
  }

  Future<void> _downloadChaptersWithDestination(
    BuildContext context,
    List<Chapter> chapters,
  ) async {
    final chaptersToDownload = chapters.where((chapter) {
      if (!isPlayableChapter(chapter)) return false;
      final entry = downloadRepository.getByChapterId(chapter.id);
      return entry == null || !entry.isDownload!;
    }).toList();
    if (chaptersToDownload.isEmpty) return;

    for (final chapter in chaptersToDownload) {
      await downloadRepository.enqueue(chapter);
    }
    if (!mounted) return;
    ref.invalidate(processDownloadsProvider());
    ref.read(processDownloadsProvider());
  }

  Future<void> _loadMoreEpisodes({bool force = false}) async {
    final manga = widget.manga;
    if (manga == null || !_canContinue || (_episodeLoadPaused && !force)) {
      return;
    }
    if (episodePageLoads.containsKey(manga.id) ||
        episodeRefreshLoads.containsKey(manga.id) ||
        episodeRefreshErrors.containsKey(manga.id)) {
      return;
    }
    final state = episodePageCursors[manga.id];
    if (state == null || !state.hasNext || (state.failed && !force)) return;
    _autoTimer.cancel();
    final source = getSource(
      manga.lang!,
      manga.source!,
      manga.sourceId,
      installedOnly: true,
    );
    if (source == null) return;
    try {
      await loadNextEpisodePage(
        manga: manga,
        source: source,
        proxyServer: ref.read(androidProxyServerStateProvider),
      );
    } catch (error) {
      // The saved state keeps hasNext so the reader can retry this page.
      if (mounted) {
        botToast(describeSourceError(error, sourceName: manga.source).reason);
      }
    }
    if (mounted) setState(() {});
  }

  Widget _pageBar({required bool automatic}) {
    final id = widget.manga!.id!;
    final state = episodePageCursors[id];
    final error = episodeRefreshErrors[id];
    final busy =
        episodeRefreshLoads.containsKey(id) || episodePageLoads.containsKey(id);
    final count = state?.pagesDone != null && state?.pagesTotal != null
        ? '${state!.pagesDone}/${state.pagesTotal}'
        : '';
    final more = state?.hasNext == true;
    final failed = state?.failed == true;
    final label =
        error ??
        (failed
            ? 'Pagina non caricata'
            : _episodeLoadPaused && more
            ? 'In pausa'
            : automatic && more
            ? 'Caricamento'
            : more && count.isEmpty
            ? 'Elenco parziale'
            : 'Pagine caricate');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              count.isEmpty || error != null ? label : '$label $count',
              style: context.shiori.caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (error != null || failed)
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      if (error != null) {
                        widget.checkForUpdate(true);
                      } else {
                        setState(() => _episodeLoadPaused = false);
                        _loadMoreEpisodes(force: true);
                      }
                    },
              child: const Text('Riprova'),
            )
          else if (more) ...[
            TextButton(
              onPressed: () => setState(() {
                _episodeLoadPaused = !_episodeLoadPaused;
                if (_episodeLoadPaused) _autoTimer.cancel();
              }),
              child: Text(_episodeLoadPaused ? 'Riprendi' : 'Pausa'),
            ),
            if (!automatic && !_episodeLoadPaused)
              TextButton(
                onPressed: busy ? null : () => _loadMoreEpisodes(force: true),
                child: const Text('Continua caricamento'),
              ),
          ],
        ],
      ),
    );
  }

  // Lascia alla lista il caricamento delle sole anteprime visibili.
  Widget _albumPreview(List<String> photos) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        title: Text(
          widget.manga!.name ?? 'Album',
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          itemCount: photos.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  photos.length == 1
                      ? '1 anteprima fotografica'
                      : '${photos.length} anteprime fotografiche',
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Image(
                image: coverProvider(
                  photos[index - 1],
                  maxBytes: 1536 * 1024,
                  cache: false,
                ),
                fit: BoxFit.contain,
                semanticLabel: 'Anteprima $index di ${photos.length}',
                frameBuilder: (context, child, frame, sync) =>
                    frame == null && !sync
                    ? const SizedBox(
                        height: 260,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : child,
                errorBuilder: (context, error, stack) => SizedBox(
                  height: 96,
                  child: Center(
                    child: Text('Anteprima $index non disponibile'),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildWidget({required List<Chapter> chapters}) {
    final progressId = widget.manga!.id!;
    final automatic = episodePageStore.get(progressId)?.autoContinue == true;
    final showProgress =
        episodeRefreshErrors.containsKey(progressId) ||
        (automatic && episodePageCursors[progressId]?.hasNext == true);
    final chapterList = ref.watch(chaptersListStateProvider);
    final current = resumeChapterFor(
      widget.manga!,
      incognito: ref.watch(incognitoModeStateProvider),
    );
    final onJumpToCurrent =
        current != null && chapters.any((c) => c.id == current.id)
        ? () => _jumpTo(chapters, current)
        : null;
    final isLongPressed = ref.watch(isLongPressedStateProvider);
    final mangaId = widget.manga?.id;
    if (mangaId != null && forumEntryStore.hasDiscussion(mangaId)) {
      _hasDiscussion = true;
    }
    return Stack(
      children: [
        DetailBanner(manga: widget.manga!, offsetProvider: offetProvider),
        Scaffold(
          backgroundColor: Colors.transparent,
          extendBodyBehindAppBar: true,
          appBar: DetailAppBar(
            manga: widget.manga!,
            itemType: widget.itemType,
            isLocalArchive: isLocalArchive,
            chapters: chapters,
            offsetProvider: offetProvider,
            onDownload: _downloadChaptersWithDestination,
            onShowFilterMenu: _showDraggableMenu,
            onOverflowAction: _onDetailOverflow,
            coverView: _coverView,
            onToggleCoverView: _toggleCoverView,
            discussionTab: _discussionTab,
            videoOnly: _forumController.videoOnly,
            onForumJumpToPage: () => _forumController.jumpToPage?.call(),
            onForumToggleVideoOnly: () =>
                _forumController.toggleVideoOnly?.call(),
            onForumRefresh: () => _forumController.refresh?.call(),
            onForumTranslatePage: () => _forumController.translatePage?.call(),
          ),
          body: SafeArea(
            child: Row(
              children: [
                if (context.isTablet)
                  SizedBox(
                    width: context.width(0.5),
                    height: context.height(1),
                    child: SingleChildScrollView(
                      child: MangaInfoHeader(
                        manga: widget.manga!,
                        isLocalArchive: isLocalArchive,
                        titleDescription: widget.titleDescription!,
                        action: widget.action!,
                        chapterLength: chapters.length,
                        onJumpToCurrent: onJumpToCurrent,
                      ),
                    ),
                  ),
                Expanded(
                  child: Column(
                    children: [
                      if (_hasDiscussion)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            ShioriSpace.s16,
                            ShioriSpace.s8,
                            ShioriSpace.s16,
                            ShioriSpace.s8,
                          ),
                          child: ShioriSegmentedControl<bool>(
                            selected: _discussionTab,
                            onSelected: _selectDetailTab,
                            segments: [
                              const ShioriSegment(value: false, label: 'Video'),
                              ShioriSegment(
                                value: true,
                                label: 'Discussione',
                                badge: _forumController.hasNewPosts ? 1 : 0,
                              ),
                            ],
                          ),
                        ),
                      if (!_discussionTab)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Column(
                            children: [
                              TextField(
                                decoration: const InputDecoration(
                                  hintText: 'Cerca in questa voce',
                                ),
                                onChanged: (value) =>
                                    setState(() => _entryQuery = value),
                              ),
                            ],
                          ),
                        ),
                      if (!_discussionTab && showProgress)
                        _pageBar(automatic: automatic),
                      Expanded(
                        child: _discussionTab
                            ? ForumDiscussionView(
                                manga: widget.manga!,
                                controller: _forumController,
                                scrollController: _discussionScrollController,
                              )
                            : Scrollbar(
                                interactive: true,
                                thickness: 12,
                                radius: const Radius.circular(ShioriShape.card),
                                controller: _scrollController,
                                child: CustomScrollView(
                                  controller: _scrollController,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  slivers: [
                                    SliverPadding(
                                      padding: const EdgeInsets.only(
                                        top: 0,
                                        bottom: 60,
                                      ),
                                      sliver: SuperSliverList.builder(
                                        listController: _listController,
                                        itemCount:
                                            chapters.length +
                                            1 +
                                            (!showProgress &&
                                                    _showEpisodePageFooter(
                                                      episodePageCursors[widget
                                                          .manga!
                                                          .id],
                                                    )
                                                ? 1
                                                : 0),
                                        itemBuilder: (context, index) {
                                          final l10n = l10nLocalizations(
                                            context,
                                          )!;
                                          int finalIndex = index - 1;
                                          final chapterSlots = chapters.length;
                                          if (index == chapterSlots + 1) {
                                            return _pageBar(
                                              automatic: automatic,
                                            );
                                          }
                                          if (index == 0) {
                                            return context.isTablet
                                                ? Column(
                                                    children: [
                                                      Padding(
                                                        padding:
                                                            const EdgeInsets.all(
                                                              ShioriSpace.s8,
                                                            ),
                                                        child: Row(
                                                          mainAxisAlignment:
                                                              isLocalArchive
                                                              ? MainAxisAlignment
                                                                    .spaceBetween
                                                              : MainAxisAlignment
                                                                    .start,
                                                          children: [
                                                            Container(
                                                              height:
                                                                  chapters
                                                                      .isEmpty
                                                                  ? context
                                                                        .height(
                                                                          1,
                                                                        )
                                                                  : null,
                                                              color: context
                                                                  .shiori
                                                                  .color
                                                                  .ink0,
                                                              child: Padding(
                                                                padding: const EdgeInsets.symmetric(
                                                                  horizontal:
                                                                      ShioriSpace
                                                                          .s8,
                                                                ),
                                                                child: Column(
                                                                  crossAxisAlignment:
                                                                      CrossAxisAlignment
                                                                          .start,
                                                                  mainAxisSize:
                                                                      MainAxisSize
                                                                          .min,
                                                                  children: [
                                                                    Text(
                                                                      widget.manga!.itemType !=
                                                                              ItemType.anime
                                                                          ? l10n.n_chapters(
                                                                              chapters.length,
                                                                            )
                                                                          : l10n.n_episodes(
                                                                              chapters.length,
                                                                            ),
                                                                      style: context
                                                                          .shiori
                                                                          .text
                                                                          .section
                                                                          .copyWith(
                                                                            color:
                                                                                context.shiori.color.fg,
                                                                          ),
                                                                    ),
                                                                    MissingChaptersLabel(
                                                                      manga: widget
                                                                          .manga!,
                                                                    ),
                                                                  ],
                                                                ),
                                                              ),
                                                            ),
                                                            const Spacer(),
                                                            if (onJumpToCurrent !=
                                                                null)
                                                              ShioriButton.quiet(
                                                                icon: Symbols
                                                                    .my_location_rounded,
                                                                label: l10n
                                                                    .current_chapter,
                                                                onPressed:
                                                                    onJumpToCurrent,
                                                              ),
                                                            if (isLocalArchive)
                                                              ShioriButton.secondary(
                                                                icon: Symbols
                                                                    .add_rounded,
                                                                label:
                                                                    widget
                                                                            .manga!
                                                                            .itemType !=
                                                                        ItemType
                                                                            .anime
                                                                    ? l10n.add_chapters
                                                                    : l10n.add_episodes,
                                                                onPressed: () async {
                                                                  final manga =
                                                                      widget
                                                                          .manga;
                                                                  if (manga!
                                                                          .source ==
                                                                      "torrent") {
                                                                    addTorrent(
                                                                      context,
                                                                      manga:
                                                                          manga,
                                                                    );
                                                                  } else {
                                                                    final splitChapters =
                                                                        manga.itemType ==
                                                                            ItemType.novel
                                                                        ? await showSplitChaptersDialog(
                                                                            context,
                                                                          )
                                                                        : true;
                                                                    if (!context
                                                                        .mounted) {
                                                                      return;
                                                                    }
                                                                    await ref.watch(
                                                                      importArchivesFromFileProvider(
                                                                        itemType:
                                                                            manga.itemType,
                                                                        manga,
                                                                        init:
                                                                            false,
                                                                        splitChapters:
                                                                            splitChapters,
                                                                      ).future,
                                                                    );
                                                                  }
                                                                },
                                                              ),
                                                          ],
                                                        ),
                                                      ),
                                                      ChapterQuickFilters(
                                                        manga: widget.manga!,
                                                        onMore:
                                                            _showDraggableMenu,
                                                      ),
                                                    ],
                                                  )
                                                : MangaInfoHeader(
                                                    manga: widget.manga!,
                                                    isLocalArchive:
                                                        isLocalArchive,
                                                    titleDescription: widget
                                                        .titleDescription!,
                                                    action: widget.action!,
                                                    chapterLength:
                                                        chapters.length,
                                                    onJumpToCurrent:
                                                        onJumpToCurrent,
                                                    chapterFilters:
                                                        ChapterQuickFilters(
                                                          manga: widget.manga!,
                                                          onMore:
                                                              _showDraggableMenu,
                                                        ),
                                                  );
                                          }
                                          ChapterListTileWidget tileFor(
                                            int chapterIndex,
                                          ) {
                                            return ChapterListTileWidget(
                                              chapter: chapters[chapterIndex],
                                              manga: widget.manga!,
                                              chapterList: chapterList,
                                              allChapters: chapters,
                                              sourceExist: widget.sourceExist,
                                              coverMode: _coverView,
                                            );
                                          }

                                          return tileFor(finalIndex);
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: Builder(
            builder: (context) {
              final chap = ref.watch(chaptersListStateProvider);
              bool getLength1 = chap.length == 1;
              bool checkFirstBookmarked =
                  chap.isNotEmpty && chap.first.isBookmarked! && getLength1;
              bool checkReadBookmarked =
                  chap.isNotEmpty && chap.first.isRead! && getLength1;
              final l10n = l10nLocalizations(context)!;
              final downloadedIds =
                  ref.watch(downloadedChapterIdsProvider).asData?.value ??
                  const <int>{};
              final isDownloaded = chap
                  .where((c) => downloadedIds.contains(c.id))
                  .toSet();
              return BottomSelectBar(
                isVisible: isLongPressed,
                actions: [
                  BottomSelectButton(
                    tooltip: checkFirstBookmarked
                        ? l10n.remove_bookmark
                        : l10n.bookmark,
                    icon: Icon(
                      checkFirstBookmarked
                          ? Symbols.bookmark_remove_rounded
                          : Symbols.bookmark_add_rounded,
                    ),
                    onPressed: () {
                      final chapters = ref.watch(chaptersListStateProvider);
                      final List<Chapter> updatedChapters = [];
                      final now = DateTime.now().millisecondsSinceEpoch;
                      for (var chapter in chapters) {
                        chapter.isBookmarked = !chapter.isBookmarked!;
                        chapter.updatedAt = now;
                        chapter.manga.value = widget.manga;
                        updatedChapters.add(chapter);
                      }
                      chapterRepository.putAll(updatedChapters);
                      ref
                          .read(isLongPressedStateProvider.notifier)
                          .update(false);
                      ref.read(chaptersListStateProvider.notifier).clear();
                    },
                  ),
                  BottomSelectButton(
                    tooltip: checkReadBookmarked
                        ? l10n.mark_as_unread
                        : l10n.mark_as_read,
                    icon: Icon(
                      checkReadBookmarked
                          ? Symbols.remove_done_rounded
                          : Symbols.done_all_rounded,
                    ),
                    onPressed: () {
                      final chapters = ref.watch(chaptersListStateProvider);
                      final markAsRead = bulkChapterTargetReadState(chapters);
                      final List<Chapter> updatedChapters = [];
                      final now = DateTime.now().millisecondsSinceEpoch;
                      Chapter? highestChapter;
                      int highestNum = -1;
                      final recognition = ChapterRecognition();
                      final mangaTitle = widget.manga!.name ?? '';
                      for (var chapter in chapters) {
                        chapter.isRead = markAsRead;
                        if (!chapter.isRead!) chapter.lastPageRead = "1";
                        chapter.updatedAt = now;
                        chapter.manga.value = widget.manga;
                        updatedChapters.add(chapter);
                        if (chapter.isRead!) {
                          final num = recognition.parseEpisodeNumber(
                            mangaTitle,
                            chapter.name ?? '',
                          );
                          if (num > highestNum) {
                            highestNum = num;
                            highestChapter = chapter;
                          }
                        }
                      }
                      highestChapter?.updateTrackChapterRead(ref);
                      chapterRepository.putAllWithManga(
                        updatedChapters,
                        widget.manga!,
                      );
                      ref
                          .read(isLongPressedStateProvider.notifier)
                          .update(false);
                      ref.read(chaptersListStateProvider.notifier).clear();
                    },
                  ),
                  if (getLength1)
                    BottomSelectButton(
                      tooltip: l10n.mark_below_as_read,
                      icon: const Icon(Symbols.done_rounded),
                      onPressed: () {
                        int index = chapters.indexOf(chap.first);
                        final List<Chapter> updatedChapters = [];
                        final now = DateTime.now().millisecondsSinceEpoch;
                        chapters[index + 1].updateTrackChapterRead(ref);
                        for (var i = index + 1; i < chapters.length; i++) {
                          final chapter = chapters[i];
                          if (!chapter.isRead!) {
                            chapter.isRead = true;
                            chapter.lastPageRead = "1";
                            chapter.updatedAt = now;
                            chapter.manga.value = widget.manga;
                            updatedChapters.add(chapter);
                          }
                        }
                        chapterRepository.putAllWithManga(
                          updatedChapters,
                          widget.manga!,
                        );
                        ref
                            .read(isLongPressedStateProvider.notifier)
                            .update(false);
                        ref.read(chaptersListStateProvider.notifier).clear();
                      },
                    ),
                  // If not local archive and not downloaded, show download button
                  if (!isLocalArchive && isDownloaded.isEmpty && !isTv)
                    BottomSelectButton(
                      tooltip: l10n.download,
                      icon: const Icon(Symbols.download_rounded),
                      onPressed: () async {
                        await _downloadChaptersWithDestination(
                          context,
                          ref.read(chaptersListStateProvider),
                        );
                        ref
                            .read(isLongPressedStateProvider.notifier)
                            .update(false);
                        ref.read(chaptersListStateProvider.notifier).clear();
                      },
                    ),
                  // show delete button if local archive or downloaded
                  if (isLocalArchive || isDownloaded.isNotEmpty)
                    BottomSelectButton(
                      tooltip: l10n.delete,
                      icon: const Icon(Symbols.delete_rounded),
                      onPressed: () {
                        final selectedChapters = ref.watch(
                          chaptersListStateProvider,
                        );
                        final totalChapters = widget.manga!.chapters.length;
                        final isLastChapters =
                            selectedChapters.length == totalChapters;
                        final isAnime = widget.itemType == ItemType.anime;
                        final entryType = isAnime ? l10n.episode : l10n.chapter;
                        final pluralEntryType = isAnime
                            ? l10n.episodes
                            : l10n.chapters;
                        final mediaType = isAnime ? l10n.anime : l10n.manga;
                        final warningMessage = l10n.last_entry_delete_warning(
                          totalChapters,
                          entryType,
                          pluralEntryType,
                          mediaType,
                        );
                        showDialog(
                          context: context,
                          builder: (context) {
                            return ShioriDialog(
                              title: l10n.delete_chapters,
                              content: isLocalArchive && isLastChapters
                                  ? Text(
                                      warningMessage,
                                      style: TextStyle(
                                        color: context
                                            .shiori
                                            .color
                                            .error
                                            .foreground,
                                      ),
                                    )
                                  : null,
                              actions: [
                                ShioriButton.quiet(
                                  label: l10n.cancel,
                                  onPressed: () => Navigator.pop(context),
                                ),
                                ShioriButton(
                                  label: l10n.delete,
                                  destructive: true,
                                  onPressed: () async {
                                    final navigator = Navigator.of(context);
                                    if (isLocalArchive) {
                                      final idsToDelete = selectedChapters
                                          .map((c) => c.id!)
                                          .toList();
                                      await chapterRepository.deleteAll(
                                        idsToDelete,
                                      );
                                    }
                                    for (final chapter in isDownloaded) {
                                      await chapter.deleteDownloadedFiles();
                                    }
                                    if (!mounted) return;
                                    ref
                                        .read(
                                          isLongPressedStateProvider.notifier,
                                        )
                                        .update(false);
                                    ref
                                        .read(
                                          chaptersListStateProvider.notifier,
                                        )
                                        .clear();
                                    navigator.pop();
                                    if (isLocalArchive && isLastChapters) {
                                      navigator.pop();
                                      Future.delayed(
                                        const Duration(milliseconds: 350),
                                        () {
                                          mangaRepository.delete(
                                            widget.manga!.id!,
                                          );
                                        },
                                      );
                                    }
                                  },
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  bool _showEpisodePageFooter(EpisodeProgress? state) {
    if (state == null) return false;
    return state.hasNext ||
        state.partial ||
        state.pagesDone != null ||
        state.pagesTotal != null;
  }

  void _showDraggableMenu() {
    showChapterFilterSortBottomSheet(
      context: context,
      ref: ref,
      manga: widget.manga!,
      itemType: widget.itemType,
      isLocalArchive: isLocalArchive,
      vsync: this,
    );
  }
}
