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
}) async {
  final mangaId = manga.id;
  if (mangaId == null) {
    throw StateError('Forum video needs a stored entry');
  }
  final exact = chapterRepository.findByUrlAndMangaId(videoUrl, mangaId);
  if (exact != null) return exact..manga.value = manga;

  final existing = await chapterRepository.getAllByMangaIds([mangaId]);
  final key = videoUrl.getUrlWithoutDomain;
  for (final chapter in existing) {
    final url = chapter.url?.trim() ?? '';
    if (url.isEmpty) continue;
    if (url == videoUrl || url.getUrlWithoutDomain == key) {
      return chapter..manga.value = manga;
    }
  }

  final now = DateTime.now().millisecondsSinceEpoch;
  final chapter = Chapter(
    name: (title ?? '').trim().isEmpty ? videoUrl : title,
    url: videoUrl,
    dateUpload: now.toString(),
    scanlator: '',
    mangaId: mangaId,
    updatedAt: now,
    kind: 'video',
    mediaType: 'video',
  )..manga.value = manga;
  await chapterRepository.putAllAsync([chapter]);
  await chapter.manga.save();
  return chapter;
}
