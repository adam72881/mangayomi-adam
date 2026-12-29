import 'package:mangayomi/models/chapter.dart';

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
    if ((chapter.url ?? '').trim() == link) return chapter;
  }
  return null;
}
