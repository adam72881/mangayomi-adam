import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/cookie_jar.dart';

void main() {
  test('Esci dal forum: elimina la sessione ma non gli altri siti', () {
    final jar = CookieJar();
    final forum = Uri.parse('https://forums.example.org/');
    final home = Uri.parse('https://example.org/');
    final other = Uri.parse('https://other.example.org/');
    jar.rememberBrowser(forum, 'browser');
    jar.mergeSetCookie(forum, 'test1=one; Path=/');
    jar.mergeSetCookie(forum, 'test2=two; Domain=.example.org; Path=/forum');
    jar.mergeSetCookie(home, 'home=three; Path=/');
    jar.mergeSetCookie(other, 'other=four; Path=/');
    expect(jar.cookieHeader(forum.resolve('/forum')), contains('test2=two'));
    final revision = jar.revision;
    jar.clearBrowserSession(forum.host);
    expect(jar.revision, greaterThan(revision));
    expect(jar.browserAgent(forum), isNull);
    expect(jar.cookieHeader(forum), isEmpty);
    expect(jar.cookieHeader(forum.resolve('/forum')), isEmpty);
    expect(jar.cookieHeader(home), 'home=three');
    expect(jar.cookieHeader(other), 'other=four');
  });

  test('parses Set-Cookie attributes and folded headers', () {
    final parsed = parseSetCookie(
      'sid=abc; Domain=.Example.com; Path=/app; Max-Age=60; Secure; HttpOnly',
      now: DateTime.fromMillisecondsSinceEpoch(1000),
    );
    expect(parsed, isNotNull);
    expect(parsed!.name, 'sid');
    expect(parsed.value, 'abc');
    expect(parsed.domain, 'example.com');
    expect(parsed.path, '/app');
    expect(parsed.expiresMs, 61000);
    expect(parsed.secure, isTrue);
    expect(parsed.httpOnly, isTrue);

    final parts = splitSetCookieHeader(
      'a=1; Expires=Wed, 21 Oct 2015 07:28:00 GMT, b=2; Path=/',
    );
    expect(parts, hasLength(2));
    expect(parts.first, contains('a=1'));
    expect(parts.last, startsWith('b=2'));
  });

  test('merges, replaces, and deletes cookies', () {
    final jar = CookieJar();
    final uri = Uri.parse('https://www.example.com/app/page');
    jar.mergeSetCookie(uri, 'sid=one; Path=/app');
    jar.mergeSetCookie(uri, 'sid=two; Path=/app');
    expect(jar.cookieHeader(uri), 'sid=two');

    jar.mergeSetCookie(uri, 'sid=gone; Path=/app; Max-Age=0');
    expect(jar.cookieHeader(uri), isEmpty);
  });

  test('drops expired cookies and keeps session cookies', () {
    final jar = CookieJar();
    final uri = Uri.parse('https://example.com/');
    final now = DateTime.fromMillisecondsSinceEpoch(10 * 1000);
    jar.mergeSetCookie(uri, 'keep=1', now: now);
    jar.mergeSetCookie(uri, 'temp=2; Max-Age=5', now: now);
    expect(
      jar.cookieHeader(
        uri,
        now: DateTime.fromMillisecondsSinceEpoch(12 * 1000),
      ),
      contains('temp=2'),
    );
    expect(
      jar.cookieHeader(
        uri,
        now: DateTime.fromMillisecondsSinceEpoch(20 * 1000),
      ),
      'keep=1',
    );
  });

  test('honours Domain and Path when sending', () {
    final jar = CookieJar();
    jar.mergeSetCookie(
      Uri.parse('https://example.com/'),
      'root=1; Domain=example.com; Path=/',
    );
    jar.mergeSetCookie(
      Uri.parse('https://example.com/app/x'),
      'app=2; Path=/app',
    );
    expect(
      jar.cookieHeader(Uri.parse('https://www.example.com/app/x')),
      contains('root=1'),
    );
    expect(
      jar.cookieHeader(Uri.parse('https://example.com/app/x')),
      contains('app=2'),
    );
    expect(
      jar.cookieHeader(Uri.parse('https://example.com/other')),
      isNot(contains('app=2')),
    );
    expect(
      jar.cookieHeader(Uri.parse('https://www.example.com/app/x')),
      isNot(contains('app=2')),
    );
  });

  test('survives a restart through the saved file', () async {
    final file = File(
      '${Directory.systemTemp.path}/cookie_jar_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    final jar = CookieJar(file: file);
    await jar.load();
    jar.mergeSetCookie(
      Uri.parse('https://example.com/'),
      'sid=persist; Max-Age=3600',
    );
    await jar.save();

    final reloaded = CookieJar(file: file);
    await reloaded.load();
    expect(
      reloaded.cookieHeader(Uri.parse('https://example.com/')),
      'sid=persist',
    );
    expect(reloaded.sites().single.host, 'example.com');
    expect(reloaded.sites().single.expiresMs, isNotNull);
    await file.delete();
  });
}
