import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/forum/forum_page_cache.dart';
import 'package:mangayomi/services/forum/forum_posts.dart';
import 'package:mangayomi/services/source_login.dart';

void main() {
  test(
    '139: ultima pagina, salto alla prima e cursore inverso non si confondono',
    () async {
      final source = Source()
        ..id = 7
        ..name = 'Forum';
      var calls = 0;
      Future<MForumPage?> load(ForumRequest query) => loadForumPage(
        sourceId: 7,
        url: '/discussione',
        page: query.page,
        cursor: query.cursor,
        source: source,
        proxyServer: '',
        loader:
            ({
              required url,
              required page,
              cursor,
              required source,
              required proxyServer,
            }) async {
              calls++;
              final number = cursor == null ? 3 : int.parse(cursor);
              return MForumPage(
                posts: number == 2 ? [] : [MForumPost(id: '$number')],
                page: number,
                totalPages: 3,
                cursor: '${number - 1}',
                hasNextPage: number > 1,
              );
            },
      );
      const first = (page: 1, cursor: null);
      final newest = (await load(first))!;
      final more = forumContinuation(newest, first)!;
      expect(more, (page: 2, cursor: '2'));
      final empty = (await load(more))!;
      expect(empty.posts, isEmpty);
      expect(forumContinuation(empty, more), forumJump(1));
      final oldest = (await load(forumJump(1)))!;
      expect(oldest.posts.single.id, '1');
      expect(forumContinuation(oldest, forumJump(1)), isNull);
      expect((await load(first))!.page, 3);
      expect((await load(forumJump(3)))!.page, 3);
      expect(calls, 3);
    },
  );

  test(
    '139: mantiene i cursori opachi senza richiamare in ciclo la stessa pagina',
    () {
      final page = MForumPage(
        posts: [],
        page: 4,
        hasNextPage: true,
        cursor: 'abc',
      );
      expect(forumContinuation(page, (page: 4, cursor: 'xyz')), (
        page: 5,
        cursor: 'abc',
      ));
      expect(forumContinuation(page, (page: 4, cursor: 'abc')), isNull);
      expect(
        forumCursorForPage(
          page: 1,
          previous: const ForumPageCursor(page: 2, cursor: '1', hasNext: true),
        ),
        '1',
      );
    },
  );

  setUp(() {
    forumPageCache.clearSource(7);
    forumPageCursors.clear();
  });

  test(
    'Il cambio di sessione elimina i messaggi e ignora le risposte in volo',
    () async {
      final page = MForumPage(
        posts: [MForumPost(id: '1', text: 'Prova')],
        page: 1,
        hasNextPage: true,
      );
      for (final id in [7, 70]) {
        forumPageCache.set(sourceId: id, url: '/t/1', page: 1, value: page);
        forumPageCursors['$id|/t/1'] = const ForumPageCursor(page: 1);
      }
      addTearDown(() => clearForumSession(70));
      final response = Completer<MForumPage?>();
      final pending = loadForumPage(
        sourceId: 7,
        url: '/t/1',
        page: 2,
        source: Source(id: 7),
        proxyServer: '',
        loader: ({
          required url,
          required page,
          cursor,
          required source,
          required proxyServer,
        }) => response.future,
      );
      invalidateSourceSession(7);
      response.complete(page);
      expect(await pending, isNull);
      for (final n in [1, 2]) {
        expect(forumPageCache.get(sourceId: 7, url: '/t/1', page: n), isNull);
      }
      expect(forumPageCursors['7|/t/1'], isNull);
      expect(forumPageCursors['70|/t/1'], isNotNull);
      expect(forumPageCache.get(sourceId: 70, url: '/t/1', page: 1), page);
    },
  );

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
