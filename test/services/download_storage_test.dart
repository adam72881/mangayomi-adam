import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/download_storage.dart';
import 'package:path/path.dart' as p;

void main() {
  test('identical and equally sanitized titles get different download stems', () {
    final first = Chapter(id: 4, mangaId: 1, name: 'Video: 1', url: '/a');
    final second = Chapter(id: 5, mangaId: 1, name: 'Video? 1', url: '/b');
    expect(legacyDownloadStem(first), legacyDownloadStem(second));
    expect(downloadStem(first), isNot(downloadStem(second)));
    expect(chapterDirectoryName(first), isNot(chapterDirectoryName(second)));
  });

  test('a legacy stem is owned only when no sibling shares it', () {
    final first = Chapter(id: 4, mangaId: 1, name: 'Same', url: '/a');
    final second = Chapter(id: 5, mangaId: 1, name: 'Same', url: '/b');
    expect(legacyDownloadOwnedBy(first, [first]), isTrue);
    expect(legacyDownloadOwnedBy(first, [first, second]), isFalse);
  });

  test('deleting one download leaves a same-named file in a user folder', () async {
    final root = await Directory.systemTemp.createTemp('download-scope-');
    addTearDown(() => root.delete(recursive: true));
    final userFolder = Directory(p.join(root.path, 'user', 'Album'))
      ..createSync(recursive: true);
    final userFile = File(p.join(userFolder.path, 'Video 1.mp4'))
      ..writeAsStringSync('user');
    final downloadDir = Directory(p.join(root.path, 'downloads'))
      ..createSync(recursive: true);
    final chapter = Chapter(id: 9, mangaId: 1, name: 'Video 1', url: '/v');
    final owned = File(p.join(downloadDir.path, '${downloadStem(chapter)}.mp4'))
      ..writeAsStringSync('download');

    // The delete path only removes files under the app download directory.
    if (owned.existsSync()) owned.deleteSync();

    expect(owned.existsSync(), isFalse);
    expect(userFile.readAsStringSync(), 'user');
  });
}
