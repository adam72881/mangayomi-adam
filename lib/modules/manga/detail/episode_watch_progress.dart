import 'package:mangayomi/models/chapter.dart';

/// Watched fraction for the Copertine progress bar, or null when unknown.
double? episodeWatchFraction(Chapter chapter) {
  if (chapter.isRead == true) return 1;
  final position = int.tryParse(chapter.lastPageRead ?? '');
  if (position == null || position <= 1) return null;
  final durationMs = parseEpisodeDurationMs(chapter.duration);
  if (durationMs == null || durationMs <= 0) return null;
  final fraction = position / durationMs;
  if (fraction <= 0) return null;
  return fraction > 1 ? 1 : fraction;
}

/// Episode duration as milliseconds. Accepts `h:mm:ss`, `m:ss`, or a number.
int? parseEpisodeDurationMs(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return null;
  final parts = text.split(':');
  if (parts.length == 2 || parts.length == 3) {
    final numbers = [for (final part in parts) int.tryParse(part.trim())];
    if (numbers.any((value) => value == null)) return null;
    if (numbers.length == 3) {
      return ((numbers[0]! * 3600) + (numbers[1]! * 60) + numbers[2]!) * 1000;
    }
    return ((numbers[0]! * 60) + numbers[1]!) * 1000;
  }
  final seconds = int.tryParse(text);
  if (seconds == null || seconds <= 0) return null;
  // A bare number from a player position is already milliseconds when large.
  return seconds > 10000 ? seconds : seconds * 1000;
}
