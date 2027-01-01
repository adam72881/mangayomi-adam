import 'package:mangayomi/models/chapter.dart';

const simpcitySourceId = 9284011652;
const socialMediaGirlsSourceId = 9284011658;

// L'estensione non può abilitare da sé le azioni riservate ai forum.
bool isMediaForum(int? sourceId) =>
    sourceId == simpcitySourceId || sourceId == socialMediaGirlsSourceId;

// La destinazione è fissa: una discussione non può selezionare una sorgente
// arbitraria, passare credenziali o cambiare l'host del servizio.
final _gofileFolder = RegExp(
  r'^https://gofile\.io/d/([A-Za-z0-9][A-Za-z0-9_-]{0,127})/?$',
);
const _bunkrDomain =
    r'bunkr\.(?:by|si|fi|cr|pk|ws|site|sx|black|ac|ci|ps|ph|ru)';
final _bunkrHost = RegExp(
  '^$_bunkrDomain'
  r'$',
);
final _bunkrAlbum = RegExp(
  '^https://$_bunkrDomain'
  r'/a/([A-Za-z0-9_-]{1,128})/?$',
);
bool isForumBunkrHost(String host) => _bunkrHost.hasMatch(host);
final _pixeldrainContent = RegExp(
  r'^https://pixeldrain\.com/([ul])/([A-Za-z0-9]{1,128})/?$',
);

String? gofileForumPath(int? sourceId, String url) {
  if (!isMediaForum(sourceId) || url.length > 180) return null;
  final gofile = _gofileFolder.firstMatch(url);
  if (gofile != null) return '/d/${gofile[1]}';
  // I codici sono gli stessi usati da Gofile nella libreria. Non trasferire
  // alla seconda estensione host, opzioni o sessione della discussione.
  final album = _bunkrAlbum.firstMatch(url);
  if (album != null) return '/bk/bk~a~${album[1]}';
  final pixel = _pixeldrainContent.firstMatch(url);
  if (pixel != null) return '/pd/pd~${pixel[1] == 'l' ? 'l' : 'f'}~${pixel[2]}';
  return null;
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
