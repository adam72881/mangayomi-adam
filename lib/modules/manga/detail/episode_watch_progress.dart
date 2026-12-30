import 'package:mangayomi/models/chapter.dart';

/// Watched fraction for the Copertine progress bar, or null when unknown.
double? episodeWatchFraction(Chapter chapter) {
  if (chapter.isRead == true) return 1;
  final position = int.tryParse(chapter.lastPageRead ?? '');
  if (position == null || position <= 1) return null;
  final durationMs = parseEpisodeDurationMs(
    chapter.duration,
    savedByPlayer: true,
  );
  if (durationMs == null || durationMs <= 0) return null;
  final fraction = position / durationMs;
  if (fraction <= 0) return null;
  return fraction > 1 ? 1 : fraction;
}

/// Episode duration as milliseconds. Accepts `h:mm:ss`, `m:ss`, or a number.
int? parseEpisodeDurationMs(String? raw, {bool savedByPlayer = false}) {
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
  final number = int.tryParse(text);
  if (number == null || number <= 0) return null;
  // Il player salva millisecondi, anche per filmati sotto i dieci secondi.
  // Per le fonti che forniscono solo un piccolo numero restano i secondi.
  return savedByPlayer || number >= 10000 ? number : number * 1000;
}

String episodeDurationLabel(Chapter chapter) {
  final raw = (chapter.duration ?? '').trim();
  if (!RegExp(r'^\d+$').hasMatch(raw)) return raw;
  final value = parseEpisodeDurationMs(
    raw,
    savedByPlayer:
        (int.tryParse(chapter.lastPageRead ?? '') ?? 0) > 0 ||
        chapter.isRead == true,
  );
  if (value == null) return '';
  final seconds = value ~/ 1000;
  String two(int n) => n.toString().padLeft(2, '0');
  final hours = seconds ~/ 3600;
  final minutes = (seconds ~/ 60) % 60;
  return '${hours > 0 ? '$hours:${two(minutes)}' : minutes}:${two(seconds % 60)}';
}
