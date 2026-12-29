import 'package:mangayomi/eval/model/m_forum_post.dart';

/// In-memory cache of forum pages, isolated per extension.
class ForumPageCache {
  ForumPageCache({this.limit = 80});

  final int limit;
  final Map<String, MForumPage> _pages = {};
  final List<String> _order = [];

  static String key({
    required int sourceId,
    required String url,
    required int page,
  }) => '$sourceId|$url|$page';

  MForumPage? get({
    required int sourceId,
    required String url,
    required int page,
  }) => _pages[key(sourceId: sourceId, url: url, page: page)];

  void set({
    required int sourceId,
    required String url,
    required int page,
    required MForumPage value,
  }) {
    final id = key(sourceId: sourceId, url: url, page: page);
    _pages[id] = value;
    _order.remove(id);
    _order.add(id);
    while (_order.length > limit) {
      final oldest = _order.removeAt(0);
      _pages.remove(oldest);
    }
  }

  void clearThread({required int sourceId, required String url}) {
    final prefix = '$sourceId|$url|';
    _order.removeWhere((id) {
      if (!id.startsWith(prefix)) return false;
      _pages.remove(id);
      return true;
    });
  }

  void clearSource(int sourceId) {
    final prefix = '$sourceId|';
    _order.removeWhere((id) {
      if (!id.startsWith(prefix)) return false;
      _pages.remove(id);
      return true;
    });
  }

  int get length => _pages.length;
}

final forumPageCache = ForumPageCache();
