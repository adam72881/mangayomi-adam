import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/services/photo_filter.dart';

void main() {
  test('Gofile: anteprime isolate per album, senza episodi o persistenza', () {
    const path = '/bk/bk~a~foto';
    final detail = MManga.fromJson({
      'kind': 'album',
      'videoCount': 0,
      'albumPhotos': [
        'https://static.example/1.png',
        'http://static.example/2.png',
        null,
        'https://static.example/1.png',
        'https://user@static.example/a',
        'https://static.example/3.jpg',
        'file:///tmp/foto',
        42,
      ],
    });
    expect(detail.albumPhotos, [
      'https://static.example/1.png',
      'https://static.example/3.jpg',
    ]);
    expect(detail.toJson().containsKey('albumPhotos'), isFalse);
    expect(rememberAlbumPhotos(22, 88, path, detail), isFalse);
    expect(rememberAlbumPhotos(22, gofileSourceId, path, detail), isTrue);
    expect(albumPhotosFor(22, gofileSourceId, path), detail.albumPhotos);
    expect(albumPhotosFor(22, gofileSourceId, '/d/altro'), isEmpty);
    expect(albumPhotosFor(22, 88, path), isEmpty);
    detail.chapters = [MChapter(url: '/video')];
    expect(rememberAlbumPhotos(22, gofileSourceId, path, detail), isFalse);
    expect(albumPhotosFor(22, gofileSourceId, path), isEmpty);
  });
  test('photos are dropped and videos, folders, and covers stay', () {
    final visible = visibleFolderEntries([
      MChapter(name: 'clip.mp4', url: '/clip.mp4', mediaType: 'video'),
      MChapter(name: 'shot.jpg', url: '/shot.jpg'),
      MChapter(name: 'Album', url: '/album', kind: 'folder', videoCount: 2),
      MChapter(
        name: 'Solo foto',
        url: '/photos',
        kind: 'album',
        videoCount: 0,
        imageCount: 4,
      ),
      MChapter(name: 'Sconosciuta', url: '/maybe', kind: 'folder'),
    ]);
    expect(visible.map((e) => e.name), ['clip.mp4', 'Album', 'Sconosciuta']);
  });

  test('browse hides only albums the extension already marked photo-only', () {
    final visible = visibleBrowseEntries([
      MManga(name: 'Video', kind: 'album', videoCount: 1, imageCount: 3),
      MManga(name: 'Foto', kind: 'album', videoCount: 0, imageCount: 8),
      MManga(name: 'Ignoto', kind: 'folder'),
    ]);
    expect(visible.map((e) => e.name), ['Video', 'Ignoto']);
  });

  test('filtering a folder list stays a cheap in-memory pass', () {
    final entries = [
      for (var i = 0; i < 4000; i++)
        MChapter(
          name: i.isEven ? 'v$i.mp4' : 'p$i.jpg',
          url: i.isEven ? '/v$i.mp4' : '/p$i.jpg',
        ),
    ];
    // Warm the filter once so the timed pass is the in-memory work, not
    // the first call on a cold isolate.
    visibleFolderEntries(entries);
    final before = Stopwatch()..start();
    final copy = List<MChapter>.of(entries);
    before.stop();
    final after = Stopwatch()..start();
    final visible = visibleFolderEntries(entries);
    after.stop();
    expect(visible.length, 2000);
    expect(copy.length, 4000);
    // The filter itself must stay well under a frame budget on this list.
    expect(after.elapsedMicroseconds, lessThan(50000));
    // Record both timings so a regression is visible in the test log.
    // ignore: avoid_print
    print(
      'folder filter: copy ${before.elapsedMicroseconds}us, '
      'filter ${after.elapsedMicroseconds}us, kept ${visible.length}',
    );
  });
}
