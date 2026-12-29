import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/utils/episode_identity.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

void main() {
  final recognition = ChapterRecognition();
  String? titleKey(Chapter chapter) => recognition.chapterIdentityKey(
    'Album',
    chapter.name ?? '',
    chapter.scanlator ?? '',
  );

  Chapter row({
    required String name,
    required String url,
    String? extensionId,
    String? kind,
  }) => Chapter(
    mangaId: 1,
    name: name,
    url: url,
    extensionId: extensionId,
    kind: kind,
  );

  test('folders with different ids stay separate even when titles share a year', () {
    final mare = row(
      name: '2025 Mare',
      url: '/folder/mare',
      extensionId: 'folder-mare',
      kind: 'folder',
    );
    final lago = row(
      name: '2025 Lago',
      url: '/folder/lago',
      extensionId: 'folder-lago',
      kind: 'folder',
    );
    expect(chaptersAreSameEpisode(mare, lago, titleKey: titleKey), isFalse);
  });

  test('two Video 1 rows with different stable ids do not merge', () {
    final first = row(name: 'Video 1', url: '/v/a', extensionId: 'sc:a');
    final second = row(name: 'Video 1', url: '/v/b', extensionId: 'sc:b');
    expect(chaptersAreSameEpisode(first, second, titleKey: titleKey), isFalse);
    expect(
      matchStoredEpisode([first], extensionId: 'sc:b', url: '/v/a'),
      isNull,
    );
  });

  test('a URL match migrates only a row that has no id yet', () {
    final legacy = row(name: 'Video 1', url: '/v/a');
    expect(
      matchStoredEpisode([legacy], extensionId: 'sc:a', url: '/v/a'),
      same(legacy),
    );
  });

  test('numbered chapters without ids still match by title number', () {
    final first = row(name: 'Episode 3', url: '/old/3');
    final second = row(name: 'Episodio 3', url: '/new/3');
    expect(chaptersAreSameEpisode(first, second, titleKey: titleKey), isTrue);
  });
}
