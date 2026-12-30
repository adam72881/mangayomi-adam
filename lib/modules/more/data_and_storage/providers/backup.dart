import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_compression.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/custom_button_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/services/backup_password_storage.dart';
import 'package:mangayomi/utils/share.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shiori/shiori.dart';
part 'backup.g.dart';

@riverpod
Future<void> doBackUp(
  Ref ref, {
  required List<int> list,
  required String path,
  required BuildContext? context,
}) async {
  final compression = ref.read(backupCompressionLevelProvider);
  final compressionLevel = compression.clamp(0, 9).toInt();
  try {
    final zipPath = await writeMangayomiBackupZip(
      list: list,
      directory: path,
      compressionLevel: compressionLevel,
    );
    if (context != null && context.mounted) {
      // The share button outlives the dialog this context belongs to, so
      // everything it needs is read before the dialog closes.
      final l10n = context.l10n;
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      Navigator.pop(context);
      botToast(
        "Backup created!",
        tone: ShioriToastTone.success,
        second: 5,
        actions: [
          // The button used to be hidden on Linux, where share_plus throws on
          // a file. shareOrCopy answers there with the backup's path on the
          // clipboard, which is the thing a Linux user wanted from it anyway.
          ShioriToastAction(l10n.share, () {
            shareOrCopy(
              ShareParams(
                files: [XFile(zipPath)],
                subject: p.basename(zipPath),
                title: l10n.share_backup_file,
                sharePositionOrigin: origin,
              ),
            );
          }),
        ],
      );
    }
  } catch (e) {
    if (context?.mounted ?? false) {
      botToast(
        "Backup failed: $e",
        tone: ShioriToastTone.error,
        second: 7,
        maxLines: 3,
      );
    }
    rethrow;
  }
}

Future<String> writeMangayomiBackupZip({
  required List<int> list,
  required String directory,
  int compressionLevel = 6,
  bool encrypt = true,
}) async {
  Map<String, dynamic> datas = {};
  datas.addAll({"version": "2", "included": List<int>.from(list)});
  final historyRows = list.contains(4)
      ? historyRepository.getAll()
      : const <History>[];
  final historyMangaIds = {
    for (final row in historyRows)
      if (row.mangaId != null) row.mangaId!,
  };
  if (list.contains(0) || list.contains(4)) {
    final manga = <Manga>[
      if (list.contains(0)) ...mangaRepository.getFavorites(),
    ];
    final seen = {for (final item in manga) item.id};
    // History for titles that were watched and never added to the library
    // still needs those manga rows, or restore drops the history.
    for (final mangaId in historyMangaIds) {
      if (seen.contains(mangaId)) continue;
      final item = mangaRepository.findById(mangaId);
      if (item == null) continue;
      manga.add(item);
      seen.add(mangaId);
    }
    datas.addAll({"manga": manga.map((e) => e.toJson()).toList()});
  }
  if (list.contains(1)) {
    final res = categoryRepository.getAll().map((e) => e.toJson()).toList();
    datas.addAll({"categories": res});
  }
  if (list.contains(2) || list.contains(4)) {
    final chapters = list.contains(2)
        ? [...chapterRepository.getAll()]
        : [
            for (final row in historyRows)
              if (row.chapterId != null)
                chapterRepository.findByIdSync(row.chapterId!),
          ].whereType<Chapter>().toList();
    if (list.contains(4) && list.contains(2)) {
      final seen = {for (final chapter in chapters) chapter.id};
      for (final row in historyRows) {
        final chapterId = row.chapterId;
        if (chapterId == null || seen.contains(chapterId)) continue;
        final chapter = chapterRepository.findByIdSync(chapterId);
        if (chapter == null) continue;
        chapters.add(chapter);
        seen.add(chapterId);
      }
    }
    datas.addAll({"chapters": chapters.map((e) => e.toJson()).toList()});
    if (list.contains(2)) {
      final res_ = downloadRepository.getAll().map((e) => e.toJson()).toList();
      datas.addAll({"downloads": res_});
    }
  }
  if (list.contains(3)) {
    final res = trackRepository.getAll().map((e) => e.toJson()).toList();
    datas.addAll({"tracks": res});
  }
  if (list.contains(4)) {
    final res = historyRepository.getAll().map((e) => e.toJson()).toList();
    datas.addAll({"history": res});
  }
  if (list.contains(5)) {
    final res = updateRepository.getAll().map((e) => e.toJson()).toList();
    datas.addAll({"updates": res});
  }
  if (list.contains(6)) {
    final res = settingsRepository.getAll().map((e) => e.toJson()).toList();
    datas.addAll({"settings": res});
  }
  if (list.contains(7)) {
    final res = sourcePreferenceRepository
        .getAll()
        .map((e) => e.toJson())
        .toList();
    datas.addAll({"extensions_preferences": res});
  }
  if (list.contains(8)) {
    final res_ = trackRepository
        .getAllPreferences()
        .map((e) => e.toJson())
        .toList();
    datas.addAll({"trackPreferences": res_});
  }
  if (list.contains(9)) {
    final res = sourceRepository.getAll().map((e) => e.toJson()).toList();
    datas.addAll({"extensions": res});
  }
  if (list.contains(10)) {
    final res = customButtonRepository.getAll().map((e) => e.toJson()).toList();
    datas.addAll({"customButtons": res});
  }
  datas['counts'] = {
    for (final key in [
      'manga',
      'categories',
      'chapters',
      'downloads',
      'tracks',
      'history',
      'updates',
      'settings',
      'extensions_preferences',
      'trackPreferences',
      'extensions',
      'customButtons',
    ])
      if (datas[key] is List) key: (datas[key] as List).length,
  };
  String? encryptionPassword;
  if (encrypt &&
      (settingsRepository.currentOrNull?.backupEncryptionEnabled ?? false)) {
    encryptionPassword = await BackupPasswordStorage.get();
    if (encryptionPassword == null) {
      throw Exception(
        'Backup encryption is enabled but no password is set. '
        'Re-enter it in Data and Storage settings.',
      );
    }
    datas.addAll({"backupEncryptionPassword": encryptionPassword});
  }
  final regExp = RegExp(r'[^a-zA-Z0-9 .()\-\s]');
  final name =
      'mangayomi_${DateTime.now().toString().replaceAll(regExp, '_').replaceAll(' ', '_')}';
  final backupFilePath = p.join(directory, "$name.backup.db");
  final file = File(backupFilePath);

  await file.writeAsString(jsonEncode(datas));
  final zipPath = p.join(directory, "$name.backup");
  final zipEncoder = ZipFileEncoder(password: encryptionPassword);
  zipEncoder.create(zipPath, level: compressionLevel);
  await zipEncoder.addFile(file);
  await zipEncoder.close();
  file.delete();
  return zipPath;
}
