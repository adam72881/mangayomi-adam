import 'package:mangayomi/eval/model/m_forum_post.dart';

/// In-memory cache of forum pages, isolated per extension.
class ForumPageCache {
  ForumPageCache({this.limit = 80});

  final int limit;
  final Map<String, MForumPage> _pages = {};
  final List<String> _order = [];
  final _sessions = <int, int>{};

  int sessionRevision(int sourceId) => _sessions[sourceId] ?? 0;

  static String key({
    required int sourceId,
    required String url,
    required int page,
    String? cursor,
  }) => '$sourceId|$url|$page|${cursor ?? ''}';

  MForumPage? get({
    required int sourceId,
    required String url,
    required int page,
    String? cursor,
  }) => _pages[key(sourceId: sourceId, url: url, page: page, cursor: cursor)];

  void set({
    required int sourceId,
    required String url,
    required int page,
    String? cursor,
    required MForumPage value,
  }) {
    final id = key(sourceId: sourceId, url: url, page: page, cursor: cursor);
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
    _sessions[sourceId] = sessionRevision(sourceId) + 1;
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
