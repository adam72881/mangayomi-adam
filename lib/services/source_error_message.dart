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

  if (lower.contains('not_logged_in') ||
      lower.contains('login expired') ||
      lower.contains('not logged in')) {
    return SourceErrorMessage(
      reason: '$subject needs you to log in again.',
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
  return lower.contains('not_logged_in') || lower.contains('not logged in');
}
