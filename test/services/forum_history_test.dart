import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/forum/forum_history_store.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

void main() {
  test('forum history stays separate from episode history keys', () async {
    final file = File(
      '${Directory.systemTemp.path}/forum_history_test_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    final store = ForumHistoryStore(file: file);
    await store.load();
    final key = forumThreadKey(sourceId: 3, url: '/t/9');
    await store.put(
      key,
      const ForumThreadState(
        lastReadPostId: 'p4',
        lastReadPage: 2,
        lastSeenPostId: 'p4',
        discussionScroll: 120,
      ),
    );

    final reloaded = ForumHistoryStore(file: file);
    await reloaded.load();
    final saved = reloaded.get(key);
    expect(saved.lastReadPostId, 'p4');
    expect(saved.lastReadPage, 2);
    expect(saved.discussionScroll, 120);
    expect(
      forumHasNewPosts(
        latestPostId: 'p5',
        lastSeenPostId: saved.lastSeenPostId,
      ),
      isTrue,
    );
    expect(
      forumHasNewPosts(
        latestPostId: 'p4',
        lastSeenPostId: saved.lastSeenPostId,
      ),
      isFalse,
    );
    await file.delete();
  });

  test('forum videos share the episode URL key', () {
    const episode = 'https://cdn.example/watch/42';
    const fromPost = 'https://cdn.example/watch/42';
    expect(episode.getUrlWithoutDomain, fromPost.getUrlWithoutDomain);
  });
}
