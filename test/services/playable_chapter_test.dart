import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/services/download_manager/next_downloads.dart';

void main() {
  Chapter row(String kind, String url) =>
      Chapter(id: url.hashCode, mangaId: 1, name: kind, url: url, kind: kind);

  test('folders, albums, categories, profiles, and save rows are not playable', () {
    expect(isPlayableChapter(row('folder', '/d/a')), isFalse);
    expect(isPlayableChapter(row('album', '/a')), isFalse);
    expect(isPlayableChapter(row('category', '/c')), isFalse);
    expect(isPlayableChapter(row('profile', '/p')), isFalse);
    expect(
      isPlayableChapter(Chapter(mangaId: 1, name: 'Salva', url: 'save:abc')),
      isFalse,
    );
    expect(isPlayableChapter(row('video', '/v')), isTrue);
    expect(isFolderChapter(row('folder', '/d/a')), isTrue);
  });

  test('download all skips folder and save rows', () {
    final chapters = [
      row('folder', '/d/a'),
      Chapter(id: 2, mangaId: 1, name: 'Salva', url: 'save:abc'),
      Chapter(id: 3, mangaId: 1, name: 'Video', url: '/v', kind: 'video'),
    ];
    final next = selectNextDownloads(
      chapters,
      count: 10,
      downloads: const [],
    );
    expect(next.map((chapter) => chapter.url), ['/v']);
  });
}
