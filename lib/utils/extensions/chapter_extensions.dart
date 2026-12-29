import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/providers/track_state_providers.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/services/download_storage.dart';
import 'package:mangayomi/services/folder_navigation.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/download_manager/download_isolate_pool.dart';
import 'package:mangayomi/services/download_manager/m_downloader.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:path/path.dart' as p;

extension ChapterExtension on Chapter {
  Future<void> pushToReaderView(
    BuildContext context, {
    bool ignoreIsRead = false,
  }) async {
    if (isFolderChapter(this)) {
      await openFolderChapter(context, this);
      return;
    }
    // Legacy Gofile save rows are not videos.
    if (isLegacySaveChapter(this)) return;
    if (ignoreIsRead || !isRead!) {
      await pushMangaReaderView(context: context, chapter: this);
    } else {
      final filteredChaps = manga.value!.getChapterListForReading();
      bool exist = false;
      for (var filteredChap in filteredChaps) {
        if (filteredChap.toJson().toString() == toJson().toString()) {
          exist = true;
        }
        if (exist && !filteredChap.isRead!) {
          await pushMangaReaderView(context: context, chapter: filteredChap);
          return;
        }
      }
      // Nothing unread after it (the last chapter, all read, or hidden by
      // the filters): open this one again rather than do nothing.
      if (context.mounted) {
        await pushMangaReaderView(context: context, chapter: this);
      }
    }
  }

  void cancelDownloads(int? downloadId) {
    // Cancel via the Isolate pool (new system)
    DownloadIsolatePool.instance.cancelTask('$id');
    DownloadIsolatePool.instance.cancelTask('m3u8_$id');

    // Clean the map for compatibility
    isolateChapsSendPorts.remove('$id');

    downloadRepository.deleteAll([id!, ?downloadId]);
  }

  Future<void> deleteDownloadedFiles() async {
    final download = downloadRepository.getById(id!);
    if (download == null) return;

    final storageProvider = StorageProvider();
    final mangaDir = await storageProvider.getMangaMainDirectory(this);
    if (mangaDir != null) {
      final siblings = manga.value?.chapters.toList() ?? const <Chapter>[];
      final ownsLegacy = legacyDownloadOwnedBy(this, siblings);
      final stem = downloadStem(this);
      final legacyStem = legacyDownloadStem(this);
      final uniqueDir = Directory(
        p.join(mangaDir.path, chapterDirectoryName(this)),
      );
      final legacyDir = Directory(
        p.join(mangaDir.path, legacyChapterDirectoryName(this)),
      );
      final entities = <FileSystemEntity>[
        File(p.join(mangaDir.path, '$stem.cbz')),
        File(p.join(mangaDir.path, '$stem.mp4')),
        File(p.join(mangaDir.path, '$stem.html')),
        File(p.join(uniqueDir.path, '$stem.html')),
        uniqueDir,
        if (ownsLegacy) ...[
          File(p.join(mangaDir.path, '$name.cbz')),
          File(p.join(mangaDir.path, '$legacyStem.cbz')),
          File(p.join(mangaDir.path, '$legacyStem.mp4')),
          File(p.join(mangaDir.path, '$name.html')),
          File(p.join(legacyDir.path, '$legacyStem.html')),
          legacyDir,
        ],
      ];
      for (final entity in entities) {
        try {
          if (entity.existsSync()) entity.deleteSync(recursive: true);
        } catch (_) {}
      }
    }

    cancelDownloads(download.id);
  }

  void updateTrackChapterRead(dynamic ref) {
    if (!(ref is WidgetRef || ref is Ref)) return;
    final updateProgressAfterReading = ref.read(
      updateProgressAfterReadingStateProvider,
    );
    if (!updateProgressAfterReading) return;
    final manga = this.manga.value!;
    final chapterNumber = ChapterRecognition().parseEpisodeNumber(
      manga.name!,
      name!,
    );

    final tracks = trackRepository.getAllByMangaIdItemType(
      manga.id!,
      manga.itemType,
    );

    for (var track in tracks) {
      final service = trackRepository.findPreferenceBySyncId(track.syncId);
      if (!(service == null || chapterNumber <= (track.lastChapterRead ?? 0))) {
        if (track.status != TrackStatus.completed) {
          final isFirstRead = (track.lastChapterRead ?? 0) == 0;
          track.lastChapterRead = chapterNumber;
          if (track.lastChapterRead == track.totalChapter &&
              (track.totalChapter ?? 0) > 0) {
            track.status = TrackStatus.completed;
            track.finishedReadingDate = DateTime.now().millisecondsSinceEpoch;
          } else {
            track.status = manga.itemType == ItemType.manga
                ? TrackStatus.reading
                : TrackStatus.watching;
            if (isFirstRead) {
              track.startedReadingDate = DateTime.now().millisecondsSinceEpoch;
            }
          }
        }
        // Not on this ref: the reader or player it may belong to can close
        // before the tracker answers.
        ref.read(trackerSyncProvider.notifier).update(track, manga.itemType);
      }
    }
  }
}
