import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/custom_button.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_format.dart';

/// Category indexes written by [writeMangayomiBackupZip].
const backupCategoryManga = 0;
const backupCategoryCategories = 1;
const backupCategoryChapters = 2;
const backupCategoryTracks = 3;
const backupCategoryHistory = 4;
const backupCategoryUpdates = 5;
const backupCategorySettings = 6;
const backupCategorySourcePrefs = 7;
const backupCategoryTrackPrefs = 8;
const backupCategoryExtensions = 9;
const backupCategoryCustomButtons = 10;

/// Which backup categories a decoded file actually contains.
///
/// New backups record `included`. Older files are judged by the keys they
/// carry. A settings list that is only the old placeholder (`themeIsDark`
/// and nothing else) does not count as settings being present.
class BackupContents {
  BackupContents(this.backup);

  final Map<String, dynamic> backup;

  late final Set<int>? _included = _readIncluded(backup['included']);

  bool has(int category, String key) {
    final included = _included;
    if (included != null) return included.contains(category);
    if (!backup.containsKey(key) || backup[key] == null) return false;
    if (category == backupCategorySettings &&
        _isPlaceholderSettings(backup[key])) {
      return false;
    }
    return true;
  }

  bool get manga => has(backupCategoryManga, 'manga');
  bool get categories => has(backupCategoryCategories, 'categories');
  bool get chapters => has(backupCategoryChapters, 'chapters');
  bool get tracks => has(backupCategoryTracks, 'tracks');
  bool get history => has(backupCategoryHistory, 'history');
  bool get updates => has(backupCategoryUpdates, 'updates');
  bool get settings => has(backupCategorySettings, 'settings');
  bool get sourcePrefs =>
      has(backupCategorySourcePrefs, 'extensions_preferences');
  bool get trackPrefs => has(backupCategoryTrackPrefs, 'trackPreferences');
  bool get extensions => has(backupCategoryExtensions, 'extensions');
  bool get customButtons => has(backupCategoryCustomButtons, 'customButtons');
}

Set<int>? _readIncluded(Object? raw) {
  if (raw is! List) return null;
  return {
    for (final item in raw)
      if (item is num) item.toInt(),
  };
}

bool _isPlaceholderSettings(Object? raw) {
  if (raw is! List || raw.length != 1 || raw.first is! Map) return false;
  final map = Map<String, dynamic>.from(raw.first as Map);
  final meaningful = map.entries.where((entry) {
    final value = entry.value;
    if (value == null) return false;
    if (value is List && value.isEmpty) return false;
    if (value is Map && value.isEmpty) return false;
    if (entry.key == 'themeIsDark') return false;
    if (entry.key == 'id') return false;
    return true;
  });
  return meaningful.isEmpty;
}

/// Parses every present section and checks version and counts.
/// Throws before the caller deletes anything.
void validateMangayomiBackup(Map<String, dynamic> backup) {
  final version = backup['version']?.toString();
  if (version != '1' && version != '2') {
    throw const FormatException('Backup version is missing or unsupported');
  }
  final contents = BackupContents(backup);
  final counts = backup['counts'];
  if (counts != null && counts is! Map) {
    throw const FormatException('Backup counts are not an object');
  }

  void checkList(String key, void Function(Map<String, dynamic> item) parse) {
    if (!backup.containsKey(key) || backup[key] == null) return;
    final raw = backup[key];
    if (raw is! List) {
      throw FormatException('Backup $key is not a list');
    }
    for (final item in raw) {
      if (item is! Map) {
        throw FormatException('Backup $key contains a non-object');
      }
      try {
        parse(Map<String, dynamic>.from(item));
      } catch (error) {
        throw FormatException('Backup $key could not be read: $error');
      }
    }
    if (counts is Map && counts[key] != null) {
      final expected = counts[key];
      if (expected is! num || expected.toInt() != raw.length) {
        throw FormatException('Backup $key count does not match the file');
      }
    }
  }

  if (contents.manga || backup.containsKey('manga')) {
    checkList('manga', (item) {
      Manga.fromJson(item);
      convertToItemType(item);
    });
  }
  if (contents.chapters || backup.containsKey('chapters')) {
    checkList('chapters', Chapter.fromJson);
    checkList('downloads', Download.fromJson);
  }
  if (contents.categories || backup.containsKey('categories')) {
    checkList('categories', (item) {
      Category.fromJson(item);
      convertToItemTypeCategory(item);
    });
  }
  if (contents.tracks || backup.containsKey('tracks')) {
    checkList('tracks', (item) {
      Track.fromJson(item);
      convertToItemType(item);
    });
  }
  if (contents.history || backup.containsKey('history')) {
    checkList('history', (item) {
      History.fromJson(item);
      convertToItemType(item);
    });
  }
  if (contents.updates || backup.containsKey('updates')) {
    checkList('updates', Update.fromJson);
  }
  if (contents.settings) {
    checkList('settings', Settings.fromJson);
  }
  if (contents.extensions || backup.containsKey('extensions')) {
    checkList('extensions', (item) {
      Source.fromJson(item);
      convertToItemType(item);
    });
  }
  if (contents.sourcePrefs || backup.containsKey('extensions_preferences')) {
    checkList('extensions_preferences', SourcePreference.fromJson);
  }
  if (contents.trackPrefs || backup.containsKey('trackPreferences')) {
    checkList('trackPreferences', TrackPreference.fromJson);
  }
  if (contents.customButtons || backup.containsKey('customButtons')) {
    checkList('customButtons', CustomButton.fromJson);
  }
}
