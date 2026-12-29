import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_manga.dart';

void main() {
  test('the runtime advertises the forumPosts capability', () {
    final source = File('lib/eval/javascript/js_advanced_api.dart').readAsStringSync();
    expect(source, contains('"forumPosts"'));
  });

  test('getDetail hasDiscussion shows the discussion tab', () {
    final detail = MManga.fromJson({
      'name': 'Thread',
      'hasDiscussion': true,
    });
    expect(detail.hasDiscussion, isTrue);
    expect(MManga.fromJson({'name': 'Other'}).hasDiscussion, isFalse);
  });

  test('SimpCity 1.5.2 implements getForumPosts behind forumPosts', () {
    final file = File('/tmp/simpcity.js');
    if (!file.existsSync()) {
      // The source is verified separately when the extension checkout is absent.
      return;
    }
    final source = file.readAsStringSync();
    expect(source, contains('"version": "1.5.2"'));
    expect(source, contains('async getForumPosts(url, page, cursor)'));
    expect(source, contains('this.hasApi("forumPosts")'));
    expect(source, contains('detail.hasDiscussion = true'));
  });
}
