/// Approximate on-device ML Kit translation model sizes, in bytes.
///
/// Google does not publish an exact size per language. Each pack is about
/// 30 MB; the download dialog shows this estimate before the pack is fetched.
const int kTranslationPackBytes = 30 * 1024 * 1024;

int translationPackBytes(String bcpCode) => kTranslationPackBytes;

String formatPackSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
  final mb = kb / 1024;
  if (mb < 10) return '${mb.toStringAsFixed(1)} MB';
  return '${mb.toStringAsFixed(0)} MB';
}

/// Languages offered as a translation target. Italian is first.
const translationLanguages = <(String, String)>[
  ('it', 'Italiano'),
  ('en', 'Inglese'),
  ('es', 'Spagnolo'),
  ('fr', 'Francese'),
  ('de', 'Tedesco'),
  ('pt', 'Portoghese'),
  ('nl', 'Olandese'),
  ('pl', 'Polacco'),
  ('ru', 'Russo'),
  ('ja', 'Giapponese'),
  ('ko', 'Coreano'),
  ('zh', 'Cinese'),
  ('ar', 'Arabo'),
  ('hi', 'Hindi'),
  ('tr', 'Turco'),
  ('sv', 'Svedese'),
  ('cs', 'Ceco'),
  ('ro', 'Romeno'),
  ('uk', 'Ucraino'),
  ('el', 'Greco'),
];

String translationLanguageName(String code) {
  for (final entry in translationLanguages) {
    if (entry.$1 == code) return entry.$2;
  }
  return code;
}
