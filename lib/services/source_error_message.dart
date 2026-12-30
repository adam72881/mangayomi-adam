/// Turns a source failure into a short reason the reader can act on, while
/// keeping the original text available to copy.
class SourceErrorMessage {
  const SourceErrorMessage({required this.reason, required this.detail});

  final String reason;
  final String detail;
}

SourceErrorMessage describeSourceError(Object error, {String? sourceName}) {
  final detail = error.toString().trim();
  final lower = detail.toLowerCase();
  final subject = (sourceName ?? '').trim().isEmpty
      ? 'Questa fonte'
      : sourceName!.trim();

  if (lower == 'source call cancelled' ||
      lower == 'richiesta alla fonte annullata.') {
    return SourceErrorMessage(
      reason: '$subject: richiesta annullata. Riprova.',
      detail: '',
    );
  }
  if (_isProgrammingError(lower)) {
    return SourceErrorMessage(
      reason: '$subject: errore interno dell\'app.',
      detail: detail,
    );
  }
  if (lower.contains('needs_user_verification')) {
    return SourceErrorMessage(
      reason: '$subject: verifica richiesta dal sito',
      detail: detail,
    );
  }
  if (RegExp(r'(^|[^a-z_])login_failed([^a-z_]|$)').hasMatch(lower)) {
    return SourceErrorMessage(
      reason: 'Nome utente o password errati',
      detail: detail,
    );
  }
  if (lower.contains('not_logged_in') ||
      lower.contains('login expired') ||
      lower.contains('not logged in')) {
    return SourceErrorMessage(
      reason: '$subject: sessione scaduta. Accedi di nuovo.',
      detail: detail,
    );
  }
  if (lower.contains('tempo di attesa scaduto') ||
      lower.contains('timeout') ||
      lower.contains('timed out') ||
      lower.contains('isolate response timeout')) {
    return SourceErrorMessage(
      reason: '$subject: tempo di attesa scaduto. Riprova.',
      detail: detail,
    );
  }
  if (lower.contains('socketexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection refused') ||
      lower.contains('network is unreachable') ||
      lower.contains('connection reset')) {
    return SourceErrorMessage(
      reason: '$subject: connessione non riuscita. Controlla la rete.',
      detail: detail,
    );
  }
  if (RegExp(
    r'cloudflare (?:verification required|browser check)|verifica cloudflare richiesta|cloudflare: .*richiede ancora la verifica',
  ).hasMatch(lower)) {
    return SourceErrorMessage(
      reason: '$subject: il sito richiede una verifica Cloudflare.',
      detail: detail,
    );
  }
  final readable = _readableExtensionMessage(detail);
  if (readable.isNotEmpty) {
    return SourceErrorMessage(reason: readable, detail: detail);
  }
  return SourceErrorMessage(
    reason: '$subject: richiesta non riuscita.',
    detail: detail,
  );
}

/// The text an extension threw, without the Dart `Exception:` prefix.
String _readableExtensionMessage(String detail) {
  // QuickJS aggiunge la posizione delle funzioni su righe separate. Resta
  // disponibile nel dettaglio da copiare, non nella spiegazione breve.
  var text = detail.split(RegExp(r'\r?\n\s*at\s+')).first.trim();
  const prefix = 'Exception:';
  if (text.startsWith(prefix)) text = text.substring(prefix.length).trim();
  // jsExtensionErrorMessage wraps the source text as
  // `Extension "Name" failed while login(...): <reported>`.
  if (text.startsWith('Extension "')) {
    final split = text.indexOf('): ');
    if (split != -1) text = text.substring(split + 3).trim();
  }
  if (text.startsWith('Error:')) text = text.substring('Error:'.length).trim();
  if (text.isEmpty) return '';
  return text;
}

bool _isProgrammingError(String lower) {
  return lower.contains('is not a subtype of type') ||
      lower.contains('typeerror') ||
      lower.contains('casterror') ||
      lower.contains('nosuchmethoderror') ||
      (lower.contains('type ') && lower.contains(' is not a subtype'));
}

bool isExpiredVideoFailure(String error) {
  final lower = error.toLowerCase();
  return lower.contains('403') ||
      lower.contains('404') ||
      lower.contains('410') ||
      lower.contains('timeout') ||
      lower.contains('timed out');
}

bool isNotLoggedInError(Object error) {
  final lower = error.toString().toLowerCase();
  if (lower.contains('login_failed')) return false;
  return lower.contains('not_logged_in') || lower.contains('not logged in');
}
