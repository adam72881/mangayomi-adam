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

/// Vivo soltanto durante il controllo aperto dalla persona. Su iPhone la
/// cronologia può non cambiare quando termina il caricamento della pagina.
class VerificationBrowser {
  VerificationBrowser(Uri source) : _origin = source.origin;

  final String _origin;
  String _agent = '';
  Future<void>? _pending;

  void pageLoaded(Uri? page, Future<Object?> Function() read) {
    if (page == null ||
        page.scheme != 'https' ||
        page.host.isEmpty ||
        page.userInfo.isNotEmpty ||
        page.origin != _origin ||
        _agent.isNotEmpty ||
        _pending != null) {
      return;
    }
    _pending = _capture(read).whenComplete(() => _pending = null);
  }

  Future<void> _capture(Future<Object?> Function() read) async {
    try {
      final value = await read().timeout(const Duration(seconds: 1));
      if (value is String &&
          value.length <= 1024 &&
          !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
        _agent = value.trim();
      }
    } catch (_) {
      // La pagina può essere stata chiusa. Non inventare un'identità.
    }
  }

  Future<String> finish() async {
    await _pending;
    return _agent;
  }
}
