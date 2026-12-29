import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/eval/model/m_home_section.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/manga/home/widget/manga_home_image_card.dart';
import 'package:mangayomi/services/home_section_pages.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/missing_cover_fetcher.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:shiori/shiori.dart';

/// Home sections on the extension browse page.
///
/// `carousel` is a horizontal row. `grid` is a vertical grid. Scrolling a
/// section that still has a next page calls `getSection`.
class HomeSectionsView extends StatefulWidget {
  const HomeSectionsView({
    super.key,
    required this.source,
    required this.sections,
    required this.filters,
    required this.libraryIndex,
    required this.proxyServer,
  });

  final Source source;
  final List<MHomeSection> sections;
  final List<dynamic> filters;
  final Map<String, Manga> libraryIndex;
  final String proxyServer;

  @override
  State<HomeSectionsView> createState() => _HomeSectionsViewState();
}

class _HomeSectionsViewState extends State<HomeSectionsView> {
  late List<HomeSectionState> _sections = [
    for (final section in widget.sections) HomeSectionState(section: section),
  ];

  @override
  void initState() {
    super.initState();
    for (final state in _sections) {
      if (state.items.isEmpty) {
        _loadSection(state, refresh: true);
      }
    }
  }

  @override
  void dispose() {
    missingCoverFetcher.cancelPending();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant HomeSectionsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sections != widget.sections) {
      _sections = [
        for (final section in widget.sections) HomeSectionState(section: section),
      ];
    }
  }

  Future<void> _loadSection(HomeSectionState state, {required bool refresh}) async {
    if (state.loading) return;
    if (!refresh && !state.hasNextPage) return;
    setState(() => state.loading = true);
    final page = refresh ? 1 : state.page + 1;
    try {
      final next = await getIsolateService.get<MHomeSection?>(
        source: widget.source,
        serviceType: 'getSection',
        query: state.id,
        page: page,
        filterList: widget.filters,
        proxyServer: widget.proxyServer,
      );
      if (!mounted || next == null) return;
      final visible = MHomeSection(
        id: next.id.isEmpty ? state.id : next.id,
        title: next.title,
        layout: next.layout,
        icon: next.icon,
        hasNextPage: next.hasNextPage,
        items: visibleBrowseEntries(next.items),
      );
      setState(() {
        state.section = refresh
            ? visible
            : appendSectionPage(state.section, visible);
        state.page = page;
      });
    } catch (_) {
      // The section keeps the items it already showed.
    } finally {
      if (mounted) setState(() => state.loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.46,
      ),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.pixels >=
              notification.metrics.maxScrollExtent - 80) {
            for (final state in _sections) {
              if (state.section.layout == 'grid' && state.hasNextPage) {
                _loadSection(state, refresh: false);
              }
            }
          }
          return false;
        },
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final state in _sections) _section(context, state),
          ],
        ),
      ),
    );
  }

  Widget _section(BuildContext context, HomeSectionState state) {
    final section = state.section;
    final grid = section.layout == 'grid';
    return Padding(
      padding: const EdgeInsets.only(bottom: ShioriSpace.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
            child: Row(
              children: [
                if ((section.icon ?? '').trim().isNotEmpty) ...[
                  _icon(section.icon!.trim()),
                  const SizedBox(width: 8),
                ],
                Expanded(child: Text(section.title)),
                IconButton(
                  tooltip: 'Aggiorna sezione',
                  onPressed: state.loading
                      ? null
                      : () => _loadSection(state, refresh: true),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          if (grid)
            _grid(state)
          else
            SizedBox(height: 160, child: _carousel(state)),
          if (state.loading)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Center(child: ShioriLoading.inline()),
            ),
        ],
      ),
    );
  }

  Widget _icon(String icon) {
    if (icon.startsWith('http')) {
      return Image.network(
        icon,
        width: 22,
        height: 22,
        errorBuilder: (_, _, _) => const Icon(Icons.folder, size: 22),
      );
    }
    // shiori: section icon is an emoji from the extension, not app type.
    return Text(icon, style: const TextStyle(fontSize: 18));
  }

  Widget _carousel(HomeSectionState state) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.pixels >=
            notification.metrics.maxScrollExtent - 80) {
          _loadSection(state, refresh: false);
        }
        return false;
      },
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: state.items.length,
        itemBuilder: (context, index) => SizedBox(
          width: 140,
          child: _card(state.items[index]),
        ),
      ),
    );
  }

  Widget _grid(HomeSectionState state) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.pixels >=
            notification.metrics.maxScrollExtent - 80) {
          _loadSection(state, refresh: false);
        }
        return false;
      },
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: 0.62,
          crossAxisSpacing: 6,
          mainAxisSpacing: 6,
        ),
        itemCount: state.items.length,
        itemBuilder: (context, index) => _card(state.items[index]),
      ),
    );
  }

  Widget _card(MManga item) {
    return MangaHomeImageCard(
      manga: item,
      source: widget.source,
      itemType: widget.source.itemType,
      isComfortableGrid: true,
      libraryManga: widget.libraryIndex[item.name],
    );
  }
}
