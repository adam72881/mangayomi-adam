import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/webview/webview.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/source_login.dart';
import 'package:mangayomi/services/source_login_store.dart';
import 'package:mangayomi/services/user_verification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Shows the Italian prompt, opens the page only for this check, and stores
/// the cookies that page set for the source.
Future<bool> promptUserVerification(Source source, Object error) async {
  final context = navigatorKey.currentContext;
  if (context == null || !context.mounted) return false;
  final url = verificationUrlFromError(error, fallback: source.baseUrl);
  if (url == null) return false;
  final accepted = await showShioriConfirm(
    context,
    title: 'Verifica richiesta dal sito',
    message: 'Il sito chiede una verifica. Si apre una pagina solo per questo controllo.',
    confirmLabel: 'Apri',
  );
  if (!accepted || !context.mounted) return false;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          MangaWebView(url: url, title: 'Verifica richiesta dal sito'),
    ),
  );
  final cookies = await CookieManager.instance(
    webViewEnvironment: webViewEnvironment,
  ).getCookies(url: WebUri(url));
  if (cookies.isEmpty || source.id == null) return false;
  final header = cookies
      .map((cookie) => '${cookie.name}=${cookie.value}')
      .join('; ');
  final previous = await sourceLoginStore.readSession(source.id!);
  if (!verificationCookiesChanged(previous?.cookies ?? '', header)) {
    return false;
  }
  await sourceLoginStore.saveSession(
    source.id!,
    SourceLoginSession(
      cookies: mergeCookieHeaders(previous?.cookies ?? '', header),
      headers: previous?.headers ?? const {},
      allowedLoginDomains: previous?.allowedLoginDomains ?? const [],
      sourceBaseUrl: previous?.sourceBaseUrl ?? source.baseUrl,
    ),
  );
  await MClient.setCookie(url, '', null, cookie: header);
  invalidateSourceSession(source.id);
  return true;
}

/// Later cookies win. Names already stored stay unless the new header replaces them.
String mergeCookieHeaders(String previous, String incoming) {
  final values = <String, String>{};
  void add(String header) {
    for (final part in header.split(';')) {
      final trimmed = part.trim();
      final split = trimmed.indexOf('=');
      if (split <= 0) continue;
      values[trimmed.substring(0, split).trim()] = trimmed
          .substring(split + 1)
          .trim();
    }
  }

  add(previous);
  add(incoming);
  return values.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');
}

/// Verification succeeded only when the page set a cookie the session did not have.
bool verificationCookiesChanged(String previous, String incoming) {
  if (incoming.trim().isEmpty) return false;
  Map<String, String> parse(String header) {
    final values = <String, String>{};
    for (final part in header.split(';')) {
      final trimmed = part.trim();
      final split = trimmed.indexOf('=');
      if (split <= 0) continue;
      values[trimmed.substring(0, split).trim()] = trimmed
          .substring(split + 1)
          .trim();
    }
    return values;
  }

  final before = parse(previous);
  final after = parse(incoming);
  if (after.isEmpty) return false;
  for (final entry in after.entries) {
    if (before[entry.key] != entry.value) return true;
  }
  return false;
}
