import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

// Solo un tocco esplicito carica la cartella. L'account del forum, le sue
// intestazioni e il percorso del messaggio non passano a Gofile.
Future<bool> openForumFolder(
  BuildContext context,
  Manga parent,
  String url,
) async {
  final path = gofileForumPath(parent.sourceId, url);
  if (path == null) return false;
  final target = getSource('it', 'Gofile', gofileSourceId, installedOnly: true);
  if (target == null ||
      target.id != gofileSourceId ||
      target.itemType != ItemType.anime ||
      target.baseUrl != 'https://gofile.io') {
    botToast('Installa l’estensione Gofile per aprire questa cartella.');
    return true;
  }
  await _showFolder(
    context,
    link: path,
    name: path.startsWith('/bk/')
        ? 'Album Bunkr'
        : path.startsWith('/pd/')
        ? 'Pixeldrain'
        : 'Cartella Gofile',
    source: target.name,
    lang: target.lang,
    sourceId: target.id,
    itemType: target.itemType,
  );
  return true;
}

Future<void> openFolderChapter(
  BuildContext context,
  Chapter chapter, {
  Manga? parent,
}) async {
  final link = chapter.url?.trim() ?? '';
  if (link.isEmpty) return;
  final manga = parent ?? chapter.manga.value;
  if (manga == null) return;
  if (isMediaForum(manga.sourceId)) {
    if (!await openForumFolder(context, manga, link) && context.mounted) {
      botToast('Collegamento alla cartella non valido.');
    }
    return;
  }
  await _showFolder(
    context,
    link: link,
    name: chapter.name,
    imageUrl: chapter.thumbnailUrl,
    source: manga.source,
    lang: manga.lang,
    sourceId: manga.sourceId,
    itemType: manga.itemType,
  );
}

Future<void> _showFolder(
  BuildContext context, {
  required String link,
  String? name,
  String? imageUrl,
  String? source,
  String? lang,
  int? sourceId,
  required ItemType itemType,
}) async {
  final existing = sourceId == null
      ? mangaRepository.findByLinkAndItemType(link, itemType)
      : mangaRepository.findInSource(sourceId, link, itemType);
  final folder =
      existing ??
      Manga(
        name: name,
        link: link,
        imageUrl: imageUrl,
        source: source,
        lang: lang,
        sourceId: sourceId,
        itemType: itemType,
        author: '',
        artist: '',
        genre: const [],
        status: Status.unknown,
        description: '',
        favorite: false,
      );
  if (existing == null) {
    await mangaRepository.save(folder);
  }
  if (!context.mounted || folder.id == null) return;
  await context.push('/manga-reader/detail', extra: folder.id);
}
