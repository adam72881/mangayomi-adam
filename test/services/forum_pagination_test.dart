import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/forum/forum_page_cache.dart';
import 'package:mangayomi/services/forum/forum_posts.dart';

void main() {
  setUp(() {
    forumPageCache.clearSource(7);
    forumPageCursors.clear();
  });

  test('caches a page per extension and reuses it', () async {
    var loads = 0;
    Future<MForumPage?> loader({
      required String url,
      required int page,
      String? cursor,
      required Source source,
      required String proxyServer,
    }) async {
      loads++;
      return MForumPage(
        posts: [MForumPost(id: 'p$page', text: 'n')],
        hasNextPage: page < 2,
        cursor: '$page',
        page: page,
        totalPages: 2,
      );
    }

    final source = Source()
      ..id = 7
      ..name = 'Forum';
    final first = await loadForumPage(
      sourceId: 7,
      url: '/t/1',
      page: 1,
      source: source,
      proxyServer: '',
      loader: loader,
    );
    final again = await loadForumPage(
      sourceId: 7,
      url: '/t/1',
      page: 1,
      source: source,
      proxyServer: '',
      loader: loader,
    );
    expect(first!.posts.single.id, 'p1');
    expect(again!.cursor, '1');
    expect(loads, 1);
    expect(forumPageCursors['7|/t/1']!.hasNext, isTrue);
  });

  test('page 1 never sends a cursor; the next page sends the previous one', () {
    expect(forumCursorForPage(page: 1, previous: null), isNull);
    expect(
      forumCursorForPage(
        page: 2,
        previous: const ForumPageCursor(page: 1, cursor: 'abc', hasNext: true),
      ),
      'abc',
    );
  });

  test('cache is isolated per extension', () {
    forumPageCache.set(
      sourceId: 1,
      url: '/t/1',
      page: 1,
      value: MForumPage(posts: [MForumPost(id: 'a')]),
    );
    expect(forumPageCache.get(sourceId: 2, url: '/t/1', page: 1), isNull);
    expect(forumPageCache.get(sourceId: 1, url: '/t/1', page: 1), isNotNull);
  });
}
