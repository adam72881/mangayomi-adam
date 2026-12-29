import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

/// Opens a folder, album, category, or profile row on its own detail page.
Future<void> openFolderChapter(BuildContext context, Chapter chapter) async {
  final link = chapter.url?.trim() ?? '';
  if (link.isEmpty) return;
  final manga = chapter.manga.value;
  if (manga == null) return;
  final existing = mangaRepository.findByLinkAndItemType(link, manga.itemType);
  final folder =
      existing ??
      Manga(
        name: chapter.name,
        link: link,
        imageUrl: chapter.thumbnailUrl,
        source: manga.source,
        lang: manga.lang,
        sourceId: manga.sourceId,
        itemType: manga.itemType,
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
