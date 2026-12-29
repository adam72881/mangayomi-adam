import 'package:mangayomi/models/chapter.dart';

const _folderKinds = {'folder', 'album', 'category', 'profile'};

/// Folder, album, category, and profile rows open their own detail page.
bool isFolderChapter(Chapter chapter) {
  final kind = (chapter.kind ?? '').trim().toLowerCase();
  return _folderKinds.contains(kind);
}

/// Legacy Gofile rows stored a save action as a chapter URL.
bool isLegacySaveChapter(Chapter chapter) {
  final url = (chapter.url ?? '').trim();
  return url.toLowerCase().startsWith('save:');
}

/// Rows that must not be watched, resumed, shuffled, or downloaded.
bool isPlayableChapter(Chapter chapter) =>
    !isFolderChapter(chapter) && !isLegacySaveChapter(chapter);

/// A stable extension id, or a folder/save row, is an explicit identity.
/// Title numbers must not decide that two such rows are the same item.
bool hasExplicitEpisodeIdentity({
  String? extensionId,
  String? kind,
  String? url,
}) {
  if ((extensionId ?? '').trim().isNotEmpty) return true;
  final normalizedKind = (kind ?? '').trim().toLowerCase();
  if (_folderKinds.contains(normalizedKind)) return true;
  return (url ?? '').trim().toLowerCase().startsWith('save:');
}

bool chapterHasExplicitIdentity(Chapter chapter) => hasExplicitEpisodeIdentity(
  extensionId: chapter.extensionId,
  kind: chapter.kind,
  url: chapter.url,
);
