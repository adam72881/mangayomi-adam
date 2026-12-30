import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// One cookie in the persistent per-site jar.
class StoredCookie {
  StoredCookie({
    required this.name,
    required this.value,
    required this.domain,
    required this.path,
    this.hostOnly = true,
    this.expiresMs,
    this.secure = false,
    this.httpOnly = false,
  });

  final String name;
  String value;
  final String domain;
  final String path;
  final bool hostOnly;
  int? expiresMs;
  final bool secure;
  final bool httpOnly;

  bool get isSession => expiresMs == null;

  bool isExpired([DateTime? now]) {
    final expiry = expiresMs;
    if (expiry == null) return false;
    return expiry <= (now ?? DateTime.now()).millisecondsSinceEpoch;
  }

  String get key => '$domain|$path|$name';

  Map<String, dynamic> toJson() => {
    'name': name,
    'value': value,
    'domain': domain,
    'path': path,
    'hostOnly': hostOnly,
    'expiresMs': expiresMs,
    'secure': secure,
    'httpOnly': httpOnly,
  };

  factory StoredCookie.fromJson(Map<String, dynamic> json) {
    return StoredCookie(
      name: json['name']?.toString() ?? '',
      value: json['value']?.toString() ?? '',
      domain: json['domain']?.toString() ?? '',
      path: json['path']?.toString() ?? '/',
      hostOnly: json['hostOnly'] != false,
      expiresMs: (json['expiresMs'] as num?)?.toInt(),
      secure: json['secure'] == true,
      httpOnly: json['httpOnly'] == true,
    );
  }
}

/// Parsed Set-Cookie, before it is merged into the jar.
class ParsedSetCookie {
  ParsedSetCookie({
    required this.name,
    required this.value,
    this.domain,
    this.path,
    this.expiresMs,
    this.maxAgeSeconds,
    this.secure = false,
    this.httpOnly = false,
  });

  final String name;
  final String value;
  final String? domain;
  final String? path;
  final int? expiresMs;
  final int? maxAgeSeconds;
  final bool secure;
  final bool httpOnly;

  bool deletesAt(DateTime now) {
    if (maxAgeSeconds != null && maxAgeSeconds! <= 0) return true;
    if (expiresMs != null && expiresMs! <= now.millisecondsSinceEpoch) {
      return true;
    }
    return false;
  }
}

/// Splits a folded Set-Cookie header. A comma inside Expires is kept.
List<String> splitSetCookieHeader(String header) {
  final parts = <String>[];
  final buffer = StringBuffer();
  for (var i = 0; i < header.length; i++) {
    final char = header[i];
    if (char == ',') {
      final rest = header.substring(i + 1).trimLeft();
      final looksLikeCookie = RegExp(r'^[^\s=;,]+=').hasMatch(rest);
      if (looksLikeCookie) {
        final piece = buffer.toString().trim();
        if (piece.isNotEmpty) parts.add(piece);
        buffer.clear();
        continue;
      }
    }
    buffer.write(char);
  }
  final last = buffer.toString().trim();
  if (last.isNotEmpty) parts.add(last);
  return parts;
}

ParsedSetCookie? parseSetCookie(String raw, {DateTime? now}) {
  final pieces = raw.split(';');
  if (pieces.isEmpty) return null;
  final first = pieces.first.trim();
  final split = first.indexOf('=');
  if (split <= 0) return null;
  final name = first.substring(0, split).trim();
  final value = first.substring(split + 1).trim();
  if (name.isEmpty) return null;

  String? domain;
  String? path;
  int? expiresMs;
  int? maxAgeSeconds;
  var secure = false;
  var httpOnly = false;
  for (final piece in pieces.skip(1)) {
    final trimmed = piece.trim();
    if (trimmed.isEmpty) continue;
    final eq = trimmed.indexOf('=');
    final key = (eq < 0 ? trimmed : trimmed.substring(0, eq))
        .trim()
        .toLowerCase();
    final attr = eq < 0 ? '' : trimmed.substring(eq + 1).trim();
    switch (key) {
      case 'domain':
        domain = attr.startsWith('.') ? attr.substring(1) : attr;
      case 'path':
        path = attr;
      case 'expires':
        expiresMs = _parseHttpDate(attr);
      case 'max-age':
        maxAgeSeconds = int.tryParse(attr);
      case 'secure':
        secure = true;
      case 'httponly':
        httpOnly = true;
    }
  }
  if (maxAgeSeconds != null) {
    expiresMs =
        (now ?? DateTime.now()).millisecondsSinceEpoch + maxAgeSeconds * 1000;
  }
  return ParsedSetCookie(
    name: name,
    value: value,
    domain: domain?.toLowerCase(),
    path: path,
    expiresMs: expiresMs,
    maxAgeSeconds: maxAgeSeconds,
    secure: secure,
    httpOnly: httpOnly,
  );
}

int? _parseHttpDate(String raw) {
  try {
    return HttpDate.parse(raw).millisecondsSinceEpoch;
  } catch (_) {
    return DateTime.tryParse(raw)?.millisecondsSinceEpoch;
  }
}

String defaultCookiePath(Uri uri) {
  final path = uri.path;
  if (path.isEmpty || !path.startsWith('/')) return '/';
  if (path == '/') return '/';
  final slash = path.lastIndexOf('/');
  if (slash <= 0) return '/';
  return path.substring(0, slash);
}

bool domainMatches(String host, String domain, {required bool hostOnly}) {
  final h = host.toLowerCase();
  final d = domain.toLowerCase();
  if (h == d) return true;
  if (hostOnly) return false;
  return h.endsWith('.$d');
}

bool pathMatches(String requestPath, String cookiePath) {
  final req = requestPath.isEmpty ? '/' : requestPath;
  if (req == cookiePath) return true;
  if (!req.startsWith(cookiePath)) return false;
  return cookiePath.endsWith('/') ||
      (req.length > cookiePath.length && req[cookiePath.length] == '/');
}

/// Persistent cookie jar. Session cookies stay until the site replaces them.
class CookieJar {
  CookieJar({this.file});

  File? file;
  final Map<String, StoredCookie> memory = {};
  bool _loaded = false;

  /// User-Agent that solved the last Cloudflare challenge. Clearance is bound
  /// to this value, and each isolate worker must see the solve done on the
  /// main isolate.
  String? cloudflareUserAgent;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    await _readFile(replace: true);
  }

  /// Re-reads cookies another isolate saved after this jar was first loaded.
  /// A Cloudflare solve runs on the main isolate; the worker that retries the
  /// source request must pick up `cf_clearance` before that retry.
  Future<void> reloadFromDisk() async {
    if (!_loaded) {
      await load();
      return;
    }
    await _readFile(replace: false);
  }

  Future<void> _readFile({required bool replace}) async {
    try {
      final target =
          file ?? await _defaultFile().timeout(const Duration(seconds: 2));
      file = target;
      if (!await target.exists()) return;
      final decoded = jsonDecode(await target.readAsString());
      if (decoded is! Map) return;
      final ua = decoded['cloudflareUserAgent'];
      if (ua is String && ua.trim().isNotEmpty) {
        cloudflareUserAgent = ua.trim();
      }
      final list = decoded['cookies'];
      if (list is! List) return;
      if (replace) memory.clear();
      for (final item in list) {
        if (item is! Map) continue;
        final cookie = StoredCookie.fromJson(Map<String, dynamic>.from(item));
        if (cookie.name.isEmpty || cookie.domain.isEmpty) continue;
        memory[cookie.key] = cookie;
      }
    } catch (_) {
      // Tests and early startup may not have a documents directory yet.
    }
  }

  /// Imports legacy `name=value` rows that have no expiry metadata.
  void importLegacy(String host, String header) {
    final domain = host.toLowerCase();
    for (final pair in header.split(';')) {
      final trimmed = pair.trim();
      final split = trimmed.indexOf('=');
      if (split <= 0) continue;
      final cookie = StoredCookie(
        name: trimmed.substring(0, split).trim(),
        value: trimmed.substring(split + 1).trim(),
        domain: domain,
        path: '/',
      );
      memory.putIfAbsent(cookie.key, () => cookie);
    }
  }

  void dropExpired([DateTime? now]) {
    memory.removeWhere((_, cookie) => cookie.isExpired(now));
  }

  void mergeSetCookie(Uri uri, String header, {DateTime? now}) {
    for (final raw in splitSetCookieHeader(header)) {
      final parsed = parseSetCookie(raw, now: now);
      if (parsed == null) continue;
      _mergeParsed(uri, parsed, now: now);
    }
  }

  void mergeNameValues(Uri uri, Iterable<String> pairs) {
    for (final pair in pairs) {
      final parsed = parseSetCookie(pair);
      if (parsed == null) continue;
      _mergeParsed(uri, parsed);
    }
  }

  void _mergeParsed(Uri uri, ParsedSetCookie parsed, {DateTime? now}) {
    final requestHost = uri.host.toLowerCase();
    var domain = (parsed.domain ?? requestHost).toLowerCase();
    var hostOnly = parsed.domain == null;
    if (!hostOnly &&
        requestHost != domain &&
        !requestHost.endsWith('.$domain')) {
      return;
    }
    final path = (parsed.path == null || parsed.path!.isEmpty)
        ? defaultCookiePath(uri)
        : parsed.path!;
    final cookie = StoredCookie(
      name: parsed.name,
      value: parsed.value,
      domain: domain,
      path: path.startsWith('/') ? path : '/$path',
      hostOnly: hostOnly,
      expiresMs: parsed.expiresMs,
      secure: parsed.secure,
      httpOnly: parsed.httpOnly,
    );
    final clock = now ?? DateTime.now();
    if (parsed.deletesAt(clock) || cookie.isExpired(clock)) {
      memory.remove(cookie.key);
      return;
    }
    memory[cookie.key] = cookie;
  }

  String cookieHeader(Uri uri, {DateTime? now}) {
    dropExpired(now);
    final matches = memory.values.where((cookie) {
      if (cookie.secure && uri.scheme != 'https') return false;
      if (!domainMatches(uri.host, cookie.domain, hostOnly: cookie.hostOnly)) {
        return false;
      }
      return pathMatches(uri.path, cookie.path);
    }).toList()..sort((a, b) => b.path.length.compareTo(a.path.length));
    return matches.map((c) => '${c.name}=${c.value}').join('; ');
  }

  List<CookieSiteSummary> sites({DateTime? now}) {
    dropExpired(now);
    final byHost = <String, List<StoredCookie>>{};
    for (final cookie in memory.values) {
      byHost.putIfAbsent(cookie.domain, () => []).add(cookie);
    }
    final result = <CookieSiteSummary>[];
    for (final entry in byHost.entries) {
      int? soonest;
      var sessionOnly = true;
      for (final cookie in entry.value) {
        final expiry = cookie.expiresMs;
        if (expiry == null) continue;
        sessionOnly = false;
        if (soonest == null || expiry < soonest) soonest = expiry;
      }
      result.add(
        CookieSiteSummary(
          host: entry.key,
          cookieCount: entry.value.length,
          expiresMs: sessionOnly ? null : soonest,
        ),
      );
    }
    result.sort((a, b) => a.host.compareTo(b.host));
    return result;
  }

  void clearHost(String host) {
    final needle = host.toLowerCase();
    memory.removeWhere(
      (_, cookie) =>
          cookie.domain == needle ||
          cookie.domain.endsWith('.$needle') ||
          needle.endsWith('.${cookie.domain}'),
    );
  }

  /// Flattened rows for the existing settings cookie list.
  Map<String, String> flattenedByHost() {
    dropExpired();
    final byHost = <String, List<String>>{};
    for (final cookie in memory.values) {
      byHost
          .putIfAbsent(cookie.domain, () => [])
          .add('${cookie.name}=${cookie.value}');
    }
    return {
      for (final entry in byHost.entries) entry.key: entry.value.join('; '),
    };
  }

  Future<void> save() async {
    try {
      final target =
          file ?? await _defaultFile().timeout(const Duration(seconds: 2));
      file = target;
      await target.parent.create(recursive: true);
      await target.writeAsString(
        jsonEncode({
          'cookies': [for (final cookie in memory.values) cookie.toJson()],
          if (cloudflareUserAgent != null && cloudflareUserAgent!.isNotEmpty)
            'cloudflareUserAgent': cloudflareUserAgent,
        }),
      );
    } catch (_) {}
  }

  Future<File> _defaultFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/cookie_jar.json');
  }
}

class CookieSiteSummary {
  const CookieSiteSummary({
    required this.host,
    required this.cookieCount,
    this.expiresMs,
  });

  final String host;
  final int cookieCount;
  final int? expiresMs;
}

final cookieJar = CookieJar();

String? setCookieHeader(Map<String, String> headers) {
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == 'set-cookie') return entry.value;
  }
  return null;
}
