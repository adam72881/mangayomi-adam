import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/utils/chapter_entry.dart';

/// Primary key for history, watched state, and progress.
///
/// A stable extension id wins. Otherwise the URL key used since 0.9.7 is kept,
/// so existing history still matches the same chapter row.
String episodeIdentityKey({String? extensionId, String? url}) {
  final id = extensionId?.trim() ?? '';
  if (id.isNotEmpty) return 'id:$id';
  final link = url?.trim() ?? '';
  return link;
}

/// Finds the stored chapter for an incoming episode.
///
/// Match the stable id first. If the stored row has no id yet, match the URL
/// so a 0.9.7 library keeps its watched state, then the caller stores the id.
Chapter? matchStoredEpisode(
  Iterable<Chapter> stored, {
  String? extensionId,
  String? url,
}) {
  final id = extensionId?.trim() ?? '';
  if (id.isNotEmpty) {
    for (final chapter in stored) {
      if ((chapter.extensionId ?? '').trim() == id) return chapter;
    }
  }
  final link = url?.trim() ?? '';
  if (link.isEmpty) return null;
  for (final chapter in stored) {
    if ((chapter.url ?? '').trim() != link) continue;
    final storedId = (chapter.extensionId ?? '').trim();
    // URL matching migrates a row that has no id yet. A different non-empty
    // id is a different item, even when the URL was reused.
    if (storedId.isEmpty || storedId == id) return chapter;
  }
  return null;
}

/// Whether two stored rows are the same episode.
///
/// Different non-empty extension ids never merge. A URL match is only for
/// migrating a row that still has no id. Title numbers are ignored when
/// either row has an explicit identity.
bool chaptersAreSameEpisode(
  Chapter a,
  Chapter b, {
  required String? Function(Chapter chapter) titleKey,
}) {
  final idA = (a.extensionId ?? '').trim();
  final idB = (b.extensionId ?? '').trim();
  if (idA.isNotEmpty && idB.isNotEmpty) return idA == idB;

  final urlA = (a.url ?? '').trim();
  final urlB = (b.url ?? '').trim();
  if (urlA.isNotEmpty && urlA == urlB && (idA.isEmpty || idB.isEmpty)) {
    return true;
  }

  if (chapterHasExplicitIdentity(a) || chapterHasExplicitIdentity(b)) {
    return false;
  }
  final keyA = titleKey(a);
  final keyB = titleKey(b);
  return keyA != null && keyA == keyB;
}
