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

void clearForumSession(int sourceId) {
  forumPageCache.clearSource(sourceId);
  forumPageCursors.removeWhere((key, _) => key.startsWith('$sourceId|'));
}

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
    final cached = forumPageCache.get(
      sourceId: sourceId,
      url: url,
      page: page,
      cursor: cursor,
    );
    if (cached != null) return cached;
  }
  final session = forumPageCache.sessionRevision(sourceId);
  final loaded = await loader(
    url: url,
    page: page,
    cursor: cursor,
    source: source,
    proxyServer: proxyServer,
  );
  // Una risposta avviata prima di Accedi/Esci non appartiene alla nuova sessione.
  if (loaded == null || session != forumPageCache.sessionRevision(sourceId)) {
    return null;
  }
  forumPageCache.set(
    sourceId: sourceId,
    url: url,
    page: page,
    cursor: cursor,
    value: loaded,
  );
  // La prima richiesta può restituire l'ultima pagina: non equivale al salto alla prima.
  final actual = loaded.page;
  if (actual != null &&
      actual > 0 &&
      (cursor == null || cursor == '' || cursor == '$actual')) {
    forumPageCache.set(
      sourceId: sourceId,
      url: url,
      page: actual,
      cursor: '$actual',
      value: loaded,
    );
  }
  forumPageCursors['$sourceId|$url'] = ForumPageCursor(
    page: loaded.page ?? page,
    cursor: loaded.cursor,
    hasNext: loaded.hasNextPage,
    totalPages: loaded.totalPages,
  );
  return loaded;
}

typedef ForumRequest = ({int page, String? cursor});

// Un numero esplicito come cursore distingue il salto alla pagina 1
// dall'apertura iniziale, anche per le estensioni anteriori alla 139.
ForumRequest forumJump(int page) => (page: page, cursor: '$page');

ForumRequest? forumContinuation(MForumPage loaded, ForumRequest requested) {
  if (!loaded.hasNextPage) return null;
  final current = loaded.page ?? requested.page;
  final token = loaded.cursor?.trim();
  final numeric = int.tryParse(token ?? '');
  if (token != null && token.isNotEmpty && token == requested.cursor) {
    return null;
  }
  final next = numeric != null && numeric != current ? numeric : current + 1;
  if (next < 1 || (loaded.totalPages != null && next > loaded.totalPages!)) {
    return null;
  }
  return (page: next, cursor: token == '' ? null : token);
}

String? forumCursorForPage({
  required int page,
  required ForumPageCursor? previous,
}) {
  if (previous == null || !previous.hasNext) return null;
  final numeric = int.tryParse(previous.cursor ?? '');
  if (numeric == page || (numeric == null && previous.page + 1 == page)) {
    return previous.cursor;
  }
  return null;
}
