import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';

const _photoExtensions = {
  '.jpg',
  '.jpeg',
  '.png',
  '.webp',
  '.gif',
  '.heic',
  '.heif',
  '.bmp',
  '.avif',
};

/// True when the extension marked the item as a photo, or the file name says so.
/// Covers and thumbnails are not items in this list, so they are left alone.
bool isPhotoEntry({
  String? kind,
  String? mediaType,
  String? url,
  String? name,
}) {
  final type = '${mediaType ?? ''} ${kind ?? ''}'.toLowerCase();
  if (type.contains('image') || type.contains('photo')) return true;
  if (type.contains('video') ||
      type.contains('folder') ||
      type.contains('album') ||
      type.contains('category') ||
      type.contains('profile') ||
      type.contains('live')) {
    return false;
  }
  final path = '${url ?? ''} ${name ?? ''}'.toLowerCase().split('?').first;
  for (final ext in _photoExtensions) {
    if (path.endsWith(ext) || path.contains('$ext ')) return true;
  }
  return false;
}

/// Hide a folder before opening it only when the extension already said it
/// contains photos and no videos. Unknown folders stay visible.
bool isKnownPhotoOnlyFolder({String? kind, int? videoCount, int? imageCount}) {
  final folder = kind == 'folder' || kind == 'album' || kind == 'category';
  if (!folder) return false;
  if (videoCount == null) return false;
  return videoCount == 0 && (imageCount ?? 0) > 0;
}

/// Folder pages that turned out to contain only photos after they were opened.
final photoOnlyFolderIds = <int>{};

/// Links of folders that turned out to contain only photos.
final photoOnlyFolderLinks = <String>{};

/// One in-memory pass. No network and no walk into subfolders.
List<MChapter> visibleFolderEntries(List<MChapter> entries) {
  final visible = <MChapter>[];
  for (final entry in entries) {
    if (isPhotoEntry(
      kind: entry.kind,
      mediaType: entry.mediaType,
      url: entry.url,
      name: entry.name,
    )) {
      continue;
    }
    if (isKnownPhotoOnlyFolder(
      kind: entry.kind,
      videoCount: entry.videoCount,
      imageCount: entry.imageCount,
    )) {
      continue;
    }
    visible.add(entry);
  }
  return visible;
}

/// Same cheap pass for a browse list of albums or folders.
List<MManga> visibleBrowseEntries(List<MManga> entries) {
  return [
    for (final entry in entries)
      if (!isKnownPhotoOnlyFolder(
        kind: entry.kind,
        videoCount: entry.videoCount,
        imageCount: entry.imageCount,
      ))
        entry,
  ];
}

// Solo durante la consultazione di un album Bunkr già aperto in Gofile.
// Nessuna foto viene salvata tra episodi, cronologia o download.
const gofileSourceId = 4410982261;
final _albumPhotos = <int, ({String link, List<String> urls})>{};

bool rememberAlbumPhotos(
  int mangaId,
  int? sourceId,
  String? link,
  MManga detail,
) {
  _albumPhotos.remove(mangaId);
  if (sourceId != gofileSourceId ||
      link == null ||
      !link.startsWith('/bk/bk~a~') ||
      detail.kind != 'album' ||
      detail.videoCount != 0 ||
      detail.albumPhotos.isEmpty ||
      (detail.chapters?.isNotEmpty ?? false)) {
    return false;
  }
  if (_albumPhotos.length >= 12) _albumPhotos.remove(_albumPhotos.keys.first);
  _albumPhotos[mangaId] = (link: link, urls: detail.albumPhotos);
  return true;
}

List<String> albumPhotosFor(int? mangaId, int? sourceId, String? link) {
  final entry = _albumPhotos[mangaId];
  if (sourceId != gofileSourceId || entry == null || entry.link != link) {
    return const [];
  }
  return entry.urls;
}

/// Contesto di lettura in memoria. L'album originale resta una voce della
/// sorgente video; non si creano capitoli, segnalibri o voci di cronologia.
class PhotoAlbumChapter extends Chapter {
  PhotoAlbumChapter(Manga parent, int count)
    : super(
        id: null,
        mangaId: parent.id,
        name: '$count foto',
        kind: 'album',
        mediaType: 'image',
      ) {
    manga.value = parent;
  }
}

bool isAlbumFilePage(String link) =>
    RegExp(r'^https://bunkr\.(?:cr|si|fi|ph|ws|site|pk)/f/[a-zA-Z0-9_-]+$')
        .hasMatch(link);
