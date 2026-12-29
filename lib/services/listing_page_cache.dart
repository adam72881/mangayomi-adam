import 'package:mangayomi/eval/model/m_pages.dart';

/// Short-lived listing cache so going back to a source page is instant.
class ListingPageCache {
  ListingPageCache({this.ttl = const Duration(minutes: 3)});

  final Duration ttl;
  final Map<String, ({DateTime at, MPages pages})> _pages = {};

  MPages? get(String key) {
    final hit = _pages[key];
    if (hit == null) return null;
    if (DateTime.now().difference(hit.at) > ttl) {
      _pages.remove(key);
      return null;
    }
    return hit.pages;
  }

  void set(String key, MPages pages) {
    _pages[key] = (at: DateTime.now(), pages: pages);
  }

  void clearSource(int? sourceId) {
    if (sourceId == null) return;
    _pages.removeWhere((key, _) => key.startsWith('$sourceId|'));
  }

  void clear() => _pages.clear();

  int get length => _pages.length;
}

final listingPageCache = ListingPageCache();

/// When true, the next listing read skips the cache. Pull-to-refresh sets this.
bool bypassListingCache = false;
