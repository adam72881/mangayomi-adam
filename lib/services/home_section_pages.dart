import 'package:mangayomi/eval/model/m_home_section.dart';
import 'package:mangayomi/eval/model/m_manga.dart';

/// One browse section plus the page already loaded from getSection.
class HomeSectionState {
  HomeSectionState({
    required this.section,
    this.page = 1,
    this.loading = false,
  });

  MHomeSection section;
  int page;
  bool loading;

  String get id => section.id;
  bool get hasNextPage => section.hasNextPage;
  List<MManga> get items => section.items;
}

/// Appends [next] items that are not already in [current], matching by link.
MHomeSection appendSectionPage(MHomeSection current, MHomeSection next) {
  final seen = <String>{
    for (final item in current.items)
      if ((item.link ?? '').trim().isNotEmpty) item.link!.trim(),
  };
  final items = [...current.items];
  for (final item in next.items) {
    final link = (item.link ?? '').trim();
    if (link.isNotEmpty && !seen.add(link)) continue;
    items.add(item);
  }
  return MHomeSection(
    id: current.id,
    title: next.title.isNotEmpty ? next.title : current.title,
    layout: next.layout.isNotEmpty ? next.layout : current.layout,
    icon: (next.icon ?? '').isNotEmpty ? next.icon : current.icon,
    items: items,
    hasNextPage: next.hasNextPage,
  );
}
