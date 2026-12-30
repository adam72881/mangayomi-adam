import 'dart:convert';

import 'package:mangayomi/services/secure_storage.dart';

/// Credentials and the session an extension login produced.
///
/// Both live in platform secure storage. They are never written to settings,
/// preferences, or logs.
class SourceLoginStore {
  SourceLoginStore({
    Future<void> Function(String key, String value)? write,
    Future<String?> Function(String key)? read,
    Future<void> Function(String key)? delete,
  }) : _write = write ?? _secureWrite,
       _read = read ?? _secureRead,
       _delete = delete ?? _secureDelete;

  final Future<void> Function(String key, String value) _write;
  final Future<String?> Function(String key) _read;
  final Future<void> Function(String key) _delete;

  final Map<int, SourceLoginSession> _sessions = {};

  static String credentialsKey(int sourceId) => 'source_login_creds_$sourceId';
  static String sessionKey(int sourceId) => 'source_login_session_$sourceId';

  Future<void> saveCredentials(int sourceId, Map<String, String> fields) {
    return _write(credentialsKey(sourceId), jsonEncode(fields));
  }

  Future<Map<String, String>?> readCredentials(int sourceId) async {
    final raw = await _read(credentialsKey(sourceId));
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return decoded.map((key, value) => MapEntry('$key', '$value'));
  }

  Future<void> saveSession(int sourceId, SourceLoginSession session) async {
    _sessions[sourceId] = session;
    await _write(sessionKey(sourceId), jsonEncode(session.toJson()));
  }

  Future<SourceLoginSession?> readSession(int sourceId) async {
    // Storage is the source of truth. Each isolate worker has its own memory
    // cache, so a login on one worker must be visible to the others on the
    // next request, including a worker that was restarted.
    final raw = await _read(sessionKey(sourceId));
    if (raw == null || raw.isEmpty) {
      _sessions.remove(sourceId);
      return null;
    }
    final session = SourceLoginSession.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
    _sessions[sourceId] = session;
    return session;
  }

  SourceLoginSession? cachedSession(int sourceId) => _sessions[sourceId];

  Future<void> clear(int sourceId) async {
    _sessions.remove(sourceId);
    await _delete(credentialsKey(sourceId));
    await _delete(sessionKey(sourceId));
  }
}

class SourceLoginSession {
  const SourceLoginSession({
    this.cookies = '',
    this.headers = const {},
    this.allowedLoginDomains = const [],
    this.sourceBaseUrl,
  });

  final String cookies;
  final Map<String, String> headers;
  final List<String> allowedLoginDomains;
  final String? sourceBaseUrl;

  Map<String, dynamic> toJson() => {
    'cookies': cookies,
    'headers': headers,
    'allowedLoginDomains': allowedLoginDomains,
    if (sourceBaseUrl != null) 'sourceBaseUrl': sourceBaseUrl,
  };

  factory SourceLoginSession.fromJson(Map<String, dynamic> json) {
    final headers = <String, String>{};
    final rawHeaders = json['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((key, value) {
        headers['$key'] = '$value';
      });
    }
    final domains = <String>[];
    final rawDomains = json['allowedLoginDomains'];
    if (rawDomains is List) {
      for (final item in rawDomains) {
        final domain = '$item'.trim();
        if (domain.isNotEmpty) domains.add(domain);
      }
    }
    return SourceLoginSession(
      cookies: json['cookies']?.toString() ?? '',
      headers: headers,
      allowedLoginDomains: domains,
      sourceBaseUrl: json['sourceBaseUrl']?.toString(),
    );
  }

  /// Accepts the object an extension `login` hook returns.
  factory SourceLoginSession.fromLoginResult(Object? result) {
    if (result is! Map) return const SourceLoginSession();
    final headers = <String, String>{};
    final rawHeaders = result['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((key, value) {
        headers['$key'] = '$value';
      });
    }
    final cookies = result['cookies'];
    String cookieHeader = '';
    if (cookies is String) {
      cookieHeader = cookies;
    } else if (cookies is Map) {
      cookieHeader = cookies.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
    }
    final tokens = result['tokens'];
    if (tokens is Map) {
      tokens.forEach((key, value) {
        headers.putIfAbsent('$key', () => '$value');
      });
    }
    final domains = <String>[];
    final rawDomains = result['allowedLoginDomains'];
    if (rawDomains is List) {
      for (final item in rawDomains) {
        final domain = '$item'.trim();
        if (domain.isNotEmpty) domains.add(domain);
      }
    }
    return SourceLoginSession(
      cookies: cookieHeader,
      headers: headers,
      allowedLoginDomains: domains,
    );
  }
}

class SourceLoginField {
  const SourceLoginField({
    required this.key,
    required this.label,
    this.type = 'text',
    this.optional = false,
  });

  final String key;
  final String label;
  final String type;
  final bool optional;

  factory SourceLoginField.fromJson(Map<String, dynamic> json) {
    return SourceLoginField(
      key: json['key']?.toString() ?? '',
      label: json['label']?.toString() ?? json['key']?.toString() ?? '',
      type: json['type']?.toString() ?? 'text',
      optional: json['optional'] == true,
    );
  }
}

Future<void> _secureWrite(String key, String value) =>
    secureStorage.write(key: key, value: value);

Future<String?> _secureRead(String key) => secureStorage.read(key: key);

Future<void> _secureDelete(String key) => secureStorage.delete(key: key);

final sourceLoginStore = SourceLoginStore();
