import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

/// Finds the episode whose URL matches [videoUrl], or stores one so the
/// existing player and video history use the same URL key as episodes.
///
/// The extension must return the same URL in the post and in the episode
/// list / `getVideoList` `originalUrl`.
Future<Chapter> chapterForForumVideo({
  required Manga manga,
  required String videoUrl,
  String? title,
  String? episodeId,
  String? thumbnailUrl,
  String? dateUpload,
}) async {
  final mangaId = manga.id;
  if (mangaId == null) {
    throw StateError('La discussione non è ancora stata salvata.');
  }
  final exact = chapterRepository.findByUrlAndMangaId(videoUrl, mangaId);
  if (exact != null) return exact..manga.value = manga;

  final existing = await chapterRepository.getAllByMangaIds([mangaId]);
  final key = videoUrl.getUrlWithoutDomain;
  for (final chapter in existing) {
    final url = chapter.url?.trim() ?? '';
    if (url.isEmpty) continue;
    final sameId =
        (episodeId ?? '').isNotEmpty && chapter.extensionId == episodeId;
    final relative =
        Uri.tryParse(url)?.hasAuthority == false ||
        Uri.tryParse(videoUrl)?.hasAuthority == false;
    if (sameId ||
        url == videoUrl ||
        (relative && url.getUrlWithoutDomain == key)) {
      return chapter..manga.value = manga;
    }
  }

  final now = DateTime.now().millisecondsSinceEpoch;
  final chapter = Chapter(
    name: (title ?? '').trim().isEmpty ? videoUrl : title,
    url: videoUrl,
    dateUpload: dateUpload ?? now.toString(),
    extensionId: episodeId,
    thumbnailUrl: thumbnailUrl,
    scanlator: '',
    mangaId: mangaId,
    updatedAt: now,
    kind: 'video',
    mediaType: 'video',
  )..manga.value = manga;
  // Riga e collegamento Isar devono essere scritti nella stessa transazione.
  await chapterRepository.putAllAndSaveLinks([chapter]);
  return chapter;
}
