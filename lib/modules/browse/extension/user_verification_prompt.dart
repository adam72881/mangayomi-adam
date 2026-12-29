import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/webview/webview.dart';
import 'package:mangayomi/services/http/m_client.dart';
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
    message:
        'Il sito chiede una verifica. Si apre una pagina solo per questo controllo.',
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
  if (cookies.isEmpty || source.id == null) return cookies.isNotEmpty;
  final header = cookies
      .map((cookie) => '${cookie.name}=${cookie.value}')
      .join('; ');
  final previous = await sourceLoginStore.readSession(source.id!);
  await sourceLoginStore.saveSession(
    source.id!,
    SourceLoginSession(
      cookies: header,
      headers: previous?.headers ?? const {},
      allowedLoginDomains: previous?.allowedLoginDomains ?? const [],
    ),
  );
  return true;
}
