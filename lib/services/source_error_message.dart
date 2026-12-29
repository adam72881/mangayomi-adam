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
      ? 'This source'
      : sourceName!.trim();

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
  if (lower.contains('login_failed')) {
    final credentialsRejected =
        lower.contains('password') ||
        lower.contains('credenzial') ||
        lower.contains('invalid login') ||
        lower.contains('incorrect');
    return SourceErrorMessage(
      reason: credentialsRejected
          ? 'Nome utente o password errati'
          : '$subject: accesso non riuscito.',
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
  if (lower.contains('cloudflare')) {
    return SourceErrorMessage(
      reason: '$subject is blocked by a Cloudflare browser check.',
      detail: detail,
    );
  }
  if (lower.contains('timeout') ||
      lower.contains('timed out') ||
      lower.contains('isolate response timeout')) {
    return SourceErrorMessage(
      reason: '$subject took too long to answer.',
      detail: detail,
    );
  }
  if (lower.contains('socketexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection refused') ||
      lower.contains('network is unreachable') ||
      lower.contains('connection reset')) {
    return SourceErrorMessage(
      reason: '$subject could not be reached.',
      detail: detail,
    );
  }
  return SourceErrorMessage(reason: '$subject failed.', detail: detail);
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
