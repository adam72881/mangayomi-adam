import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/forum/forum_page_cache.dart';
import 'package:mangayomi/services/isolate_service.dart';

/// Pagination cursor for one thread, kept in memory while the app runs.
class ForumPageCursor {
  const ForumPageCursor({
    required this.page,
    this.cursor,
    this.hasNext = false,
    this.totalPages,
    this.failed = false,
  });

  final int page;
  final String? cursor;
  final bool hasNext;
  final int? totalPages;
  final bool failed;
}

final forumPageCursors = <String, ForumPageCursor>{};

typedef ForumPageLoader = Future<MForumPage?> Function({
  required String url,
  required int page,
  String? cursor,
  required Source source,
  required String proxyServer,
});

Future<MForumPage?> loadForumPageFromSource({
  required String url,
  required int page,
  String? cursor,
  required Source source,
  required String proxyServer,
}) {
  return getIsolateService.get<MForumPage?>(
    url: url,
    page: page,
    query: cursor,
    source: source,
    serviceType: 'getForumPosts',
    proxyServer: proxyServer,
  );
}

/// Loads one page. A cached page is returned without a network call.
Future<MForumPage?> loadForumPage({
  required int sourceId,
  required String url,
  required int page,
  String? cursor,
  required Source source,
  required String proxyServer,
  bool refresh = false,
  ForumPageLoader loader = loadForumPageFromSource,
}) async {
  if (!refresh) {
    final cached = forumPageCache.get(sourceId: sourceId, url: url, page: page);
    if (cached != null) return cached;
  }
  final loaded = await loader(
    url: url,
    page: page,
    cursor: cursor,
    source: source,
    proxyServer: proxyServer,
  );
  if (loaded == null) return null;
  forumPageCache.set(sourceId: sourceId, url: url, page: page, value: loaded);
  forumPageCursors['$sourceId|$url'] = ForumPageCursor(
    page: loaded.page ?? page,
    cursor: loaded.cursor,
    hasNext: loaded.hasNextPage,
    totalPages: loaded.totalPages,
  );
  return loaded;
}

/// Cursor to send when asking for [page]. Page 1 never sends a cursor.
String? forumCursorForPage({
  required int page,
  required ForumPageCursor? previous,
}) {
  if (page <= 1) return null;
  if (previous == null) return null;
  if (previous.page == page - 1) return previous.cursor;
  return previous.cursor;
}
