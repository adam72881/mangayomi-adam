import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

/// Sanitized title used by downloads written before chapter ids were part of
/// the file name. Two titles can collapse to this same string.
String legacyDownloadStem(Chapter chapter) =>
    (chapter.name ?? '').replaceForbiddenCharacters(' ').trim();

/// File and folder stem for one download. The chapter id keeps identical or
/// equally sanitized titles from sharing a path.
String downloadStem(Chapter chapter) {
  final legacy = legacyDownloadStem(chapter);
  final id = chapter.id;
  if (id == null) return legacy;
  return '$legacy [$id]';
}

String legacyChapterDirectoryName(Chapter chapter) {
  final scanlator = (chapter.scanlator ?? '').isNotEmpty
      ? '${chapter.scanlator!.replaceForbiddenCharacters('_')}_'
      : '';
  return scanlator + (chapter.name ?? '').replaceForbiddenCharacters('_').trim();
}

String chapterDirectoryName(Chapter chapter) {
  final legacy = legacyChapterDirectoryName(chapter);
  final id = chapter.id;
  if (id == null) return legacy;
  return '$legacy [$id]';
}

/// True when no other chapter of the same entry uses this legacy stem.
bool legacyDownloadOwnedBy(
  Chapter chapter,
  Iterable<Chapter> siblings,
) {
  final stem = legacyDownloadStem(chapter);
  final directory = legacyChapterDirectoryName(chapter);
  for (final other in siblings) {
    if (other.id == chapter.id) continue;
    if (legacyDownloadStem(other) == stem) return false;
    if (legacyChapterDirectoryName(other) == directory) return false;
  }
  return true;
}
