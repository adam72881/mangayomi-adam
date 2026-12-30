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

/// Solo indirizzi HTTPS delle origini dichiarate dalla fonte.
String? trustedVerificationUrl(Object error, String? base, String? api) {
  final candidate = Uri.tryParse(
    verificationUrlFromError(error, fallback: base) ?? '',
  );
  if (candidate == null ||
      candidate.scheme != 'https' ||
      candidate.host.isEmpty ||
      candidate.userInfo.isNotEmpty) {
    return null;
  }
  for (final known in [base, api]) {
    final root = Uri.tryParse(known ?? '');
    if (root != null &&
        root.scheme == 'https' &&
        root.host.isNotEmpty &&
        root.origin == candidate.origin) {
      return candidate.toString();
    }
  }
  return null;
}

/// Solo la risposta alla richiesta originale conferma la verifica.
/// Il secondo errore arriva alla schermata, senza riaprire il controllo.
Future<T> afterUserVerification<T>({
  required Future<T> Function() initial,
  required Future<bool> Function(Object) prompt,
  required Future<T> Function() retry,
}) async {
  try {
    return await initial();
  } catch (error) {
    if (!needsUserVerification(error) || !await prompt(error)) rethrow;
    return retry();
  }
}
