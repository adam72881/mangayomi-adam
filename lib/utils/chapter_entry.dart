import 'package:mangayomi/models/chapter.dart';

const simpcitySourceId = 9284011652;

// La destinazione è fissa: una discussione non può selezionare una sorgente
// arbitraria, passare credenziali o cambiare l'host del servizio.
String? gofileForumPath(int? sourceId, String url) {
  if (sourceId != simpcitySourceId) return null;
  final match = RegExp(
    r'^https://gofile\.io/d/([A-Za-z0-9][A-Za-z0-9_-]{0,127})/?$',
  ).firstMatch(url);
  return match == null ? null : '/d/${match[1]}';
}

// A parità di istante l'ID locale dipende dal momento di inserimento, non
// dalla posizione nel messaggio. Usa la numerazione di pagina dell'estensione.
final _forumNumber = RegExp(r'^Video (\d+) · Pagina (\d+) · ');
(int, int) forumOrderKey(Chapter row) {
  final match = _forumNumber.firstMatch(row.name ?? '');
  if (match == null) return (0, 0);
  return (int.tryParse(match[2]!) ?? 0, int.tryParse(match[1]!) ?? 0);
}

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
