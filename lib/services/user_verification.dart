/// Error text an extension throws when the site needs the reader.
bool needsUserVerification(Object error) {
  return error.toString().toUpperCase().contains('NEEDS_USER_VERIFICATION');
}

/// Optional URL after the marker: `NEEDS_USER_VERIFICATION https://...`
String? verificationUrlFromError(Object error, {String? fallback}) {
  final text = error.toString();
  final match = RegExp(
    r'NEEDS_USER_VERIFICATION\s+(https?://\S+)',
    caseSensitive: false,
  ).firstMatch(text);
  final found = match?.group(1)?.trim();
  if (found != null && found.isNotEmpty) return found;
  final base = fallback?.trim() ?? '';
  return base.isEmpty ? null : base;
}
