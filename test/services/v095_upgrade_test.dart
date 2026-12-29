import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/episode_identity.dart';

void main() {
  test('a 0.9.5-style library survives close and reopen', () async {
    await Isar.initializeIsarCore(download: true);
    final dir = await Directory.systemTemp.createTemp('mangayomi-095-');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    var db = await StorageProvider().initDB(dir.path);
    app.isar = db;
    final source = Source(
      id: 7,
      name: 'Filester',
      lang: 'it',
      isAdded: true,
      isActive: true,
      itemType: ItemType.anime,
    );
    final manga = Manga(
      name: 'Notti bianche',
      source: 'Filester',
      lang: 'it',
      sourceId: 7,
      link: '/serie',
      favorite: true,
      itemType: ItemType.anime,
      author: '',
      artist: '',
      genre: const [],
      imageUrl: '',
      description: '',
      status: Status.ongoing,
    );
    late int chapterId;
    await db.writeTxn(() async {
      await db.sources.put(source);
      await db.mangas.put(manga);
      final chapter = Chapter(
        mangaId: manga.id,
        name: 'Episodio 1',
        url: '/ep/1',
        isRead: true,
        lastPageRead: '12000',
      );
      await db.chapters.put(chapter);
      chapter.manga.value = manga;
      await chapter.manga.save();
      chapterId = chapter.id!;
      await db.historys.put(
        History(
          mangaId: manga.id,
          chapterId: chapterId,
          itemType: ItemType.anime,
          date: '1',
        ),
      );
      final settings = await db.settings.get(227) ?? Settings();
      settings.themeIsDark = true;
      await db.settings.put(settings);
    });
    await db.close();

    db = await StorageProvider().initDB(dir.path);
    app.isar = db;
    final storedManga = await db.mangas.where().findFirst();
    final storedChapter = await db.chapters.get(chapterId);
    final storedHistory = await db.historys.where().findFirst();
    final storedSource = await db.sources.get(7);
    final storedSettings = await db.settings.get(227);

    expect(storedManga?.name, 'Notti bianche');
    expect(storedManga?.favorite, isTrue);
    expect(storedChapter?.url, '/ep/1');
    expect(storedChapter?.isRead, isTrue);
    expect(storedChapter?.lastPageRead, '12000');
    expect(storedChapter?.extensionId, isNull);
    expect(storedHistory?.chapterId, chapterId);
    expect(storedSource?.name, 'Filester');
    expect(storedSettings?.themeIsDark, isTrue);
    expect(
      matchStoredEpisode(
        [storedChapter!],
        extensionId: 'stable-1',
        url: '/ep/1',
      )?.id,
      chapterId,
    );
    await db.close();
  });
}
