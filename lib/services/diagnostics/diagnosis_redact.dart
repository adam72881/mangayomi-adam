/// Removes secrets and personal data from a diagnosis report.
///
/// Redaction is always on. A report is meant to be copied or shared, so
/// cookies, tokens, passwords, credentials, sensitive query values, and
/// email addresses must not leave the device in clear text.
String redactDiagnosis(String input) {
  var text = input;
  text = text.replaceAllMapped(
    _headerSecret,
    (match) => '${match[1]}: <redacted>',
  );
  text = text.replaceAllMapped(_assignmentSecret, (match) {
    return '${match[1]}=<redacted>';
  });
  text = text.replaceAllMapped(_querySecret, (match) {
    return '${match[1]}<redacted>';
  });
  text = text.replaceAll(_email, '<redacted-email>');
  text = text.replaceAll(_bearer, 'Bearer <redacted>');
  return text;
}

final _headerSecret = RegExp(
  r'\b(cookie|set-cookie|authorization|proxy-authorization|x-api-key|x-auth-token)\s*:\s*[^\n]+',
  caseSensitive: false,
);

final _assignmentSecret = RegExp(
  r'''["']?\b(password|passwd|pwd|token|access_token|refresh_token|api[_-]?key|secret|credential|cf_clearance|session|sid)\b["']?\s*[:=]\s*["']?([^\s&;,"']+)["']?''',
  caseSensitive: false,
);

final _querySecret = RegExp(
  r'([?&](?:token|access_token|refresh_token|id_token|sig|signature|key|api_key|apikey|auth|password|session|sid|expires|secret)=)[^&\s]+',
  caseSensitive: false,
);

final _email = RegExp(
  r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}',
  caseSensitive: false,
);

final _bearer = RegExp(r'Bearer\s+[A-Za-z0-9._\-]+', caseSensitive: false);
