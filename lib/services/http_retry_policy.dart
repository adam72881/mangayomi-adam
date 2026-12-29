/// Whether this HTTP method may be retried after a timeout, 429, or 5xx.
///
/// GET and HEAD retry unless the caller sets retry to false. POST, PUT,
/// PATCH, and DELETE do not retry unless the caller sets retry to true.
bool httpMethodMayRetry(String method, {bool? retry}) {
  if (retry == false) return false;
  if (retry == true) return true;
  final upper = method.toUpperCase();
  return upper == 'GET' || upper == 'HEAD';
}

/// Reads retry and request id from the trailing Client argument.
///
/// A number is the older timeout argument and is left alone by the caller.
({bool? retry, String? requestId, int? timeoutMs}) readHttpCallOptions(
  Object? value,
) {
  if (value is Map) {
    final retry = value['retry'];
    final timeout = value['timeoutMs'] ?? value['timeout'];
    return (
      retry: retry is bool ? retry : null,
      requestId: value['requestId']?.toString(),
      timeoutMs: timeout is num ? timeout.toInt() : null,
    );
  }
  return (retry: null, requestId: null, timeoutMs: null);
}
