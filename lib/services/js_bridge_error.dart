import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:mangayomi/services/http/cloudflare_challenge.dart';

/// A value the JavaScript bridge can reject with.
///
/// `flutter_qjs` turns a thrown Dart [String] into a JavaScript string, so
/// `error.message` and `error.status` are undefined. A [Map] becomes a plain
/// object. HTTP handlers throw this map, and the `Client` wrapper turns it
/// into an `Error` that still carries `statusCode`, `status`, and `response`.
Map<String, Object?> jsBridgeErrorMap(Object error) {
  final statusCode = statusCodeOf(error);
  final message = messageOf(error);
  return {
    'name': 'Error',
    'message': message,
    'statusCode': ?statusCode,
    'status': ?statusCode,
    if (statusCode != null)
      'response': {
        'statusCode': statusCode,
        'status': statusCode,
        // Comunica il segnale reale alla fonte senza esporre cookie, URL,
        // corpo della pagina o intestazioni private. Un 403 da solo non basta.
        if (error is CloudflareChallengeException && error.indicatedByServer)
          'headers': const {'cf-mitigated': 'challenge'},
      },
  };
}

int? statusCodeOf(Object error) {
  if (error is CloudflareChallengeException) return error.statusCode;
  if (error is http.ClientException) {
    return _statusInText(error.message);
  }
  return _statusInText(error.toString());
}

String messageOf(Object error) {
  if (error is CloudflareChallengeException) return error.message;
  if (error is TimeoutException) {
    return error.message ?? 'Request timed out';
  }
  final text = error.toString().trim();
  if (text.isEmpty) return 'Request failed';
  return text;
}

int? _statusInText(String text) {
  final match = RegExp(
    r'(?:HTTP\s+|statusCode:\s*|status\s+)(\d{3})\b',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}
