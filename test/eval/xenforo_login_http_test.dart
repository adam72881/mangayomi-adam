// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/rhttp/src/model/header.dart';
import 'package:mangayomi/services/http/rhttp/src/model/settings.dart';

void main() {
  test('rhttp keeps every Set-Cookie instead of the last one', () {
    final folded = foldHttpHeaders([
      ('set-cookie', 'xf_csrf=aaa; Path=/'),
      ('set-cookie', 'xf_session=bbb; Path=/; HttpOnly'),
      ('set-cookie', 'xf_user=ccc; Path=/'),
      ('location', '/'),
    ]);
    expect(folded['set-cookie'], contains('xf_csrf=aaa'));
    expect(folded['set-cookie'], contains('xf_session=bbb'));
    expect(folded['set-cookie'], contains('xf_user=ccc'));
    expect(folded['location'], '/');
  });

  test('followRedirects false disables rhttp redirects', () {
    expect(
      redirectSettingsFor({'followRedirects': false}),
      const RedirectSettings.noRedirects(),
    );
    expect(
      redirectSettingsFor({'maxRedirects': 3}),
      const RedirectSettings.limited(3),
    );
    expect(redirectSettingsFor({'followRedirects': true}), isNull);
  });

  test('XenForo login POST returns 303 and every session cookie', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.method == 'POST' && request.uri.path == '/login/login') {
        request.response.statusCode = 303;
        request.response.headers.set('location', '/');
        request.response.headers.add('set-cookie', 'xf_csrf=aaa; Path=/');
        request.response.headers.add(
          'set-cookie',
          'xf_session=bbb; Path=/; HttpOnly',
        );
        request.response.headers.add('set-cookie', 'xf_user=ccc; Path=/');
        await request.response.close();
        return;
      }
      if (request.method == 'GET' && request.uri.path == '/') {
        final cookie = request.headers.value('cookie') ?? '';
        final loggedIn =
            cookie.contains('xf_session=bbb') && cookie.contains('xf_user=ccc');
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          loggedIn
              ? '<html data-logged-in="true">ok</html>'
              : '<html data-logged-in="false">no</html>',
        );
        await request.response.close();
        return;
      }
      request.response.statusCode = 404;
      await request.response.close();
    });

    final base = 'http://${server.address.address}:${server.port}';
    final runtime = getJavascriptRuntime();
    addTearDown(runtime.dispose);
    JsHttpClient(runtime).init();
    final evaluated = await runtime.evaluateAsync('''
      (async () => {
        const client = new Client({
          followRedirects: false,
          useDartHttpClient: true
        });
        const login = await client.post(
          "$base/login/login",
          {"Content-Type": "application/x-www-form-urlencoded"},
          "login=ada&password=secret",
          9000,
          { retry: false }
        );
        const raw = login.headers["set-cookie"] || login.headers["Set-Cookie"] || "";
        const cookies = String(raw);
        const header = ["xf_csrf", "xf_session", "xf_user"]
          .map((name) => {
            const match = cookies.match(new RegExp(name + "=([^;,\\\\s]+)"));
            return match ? name + "=" + match[1] : "";
          })
          .filter(Boolean)
          .join("; ");
        const home = await client.get("$base/", { Cookie: header }, 9000, { retry: false });
        return JSON.stringify({
          status: login.statusCode,
          location: login.headers.location || login.headers.Location,
          cookies: cookies,
          home: home.body
        });
      })()
    ''');
    final result = await runtime.handlePromise(evaluated);
    expect(result.isError, isFalse, reason: result.stringResult);
    final payload = jsonDecode(result.stringResult) as Map<String, dynamic>;
    expect(payload['status'], 303);
    expect(payload['location'], '/');
    expect(payload['cookies'], contains('xf_csrf=aaa'));
    expect(payload['cookies'], contains('xf_session=bbb'));
    expect(payload['cookies'], contains('xf_user=ccc'));
    expect(payload['home'], contains('data-logged-in="true"'));
  });
}
