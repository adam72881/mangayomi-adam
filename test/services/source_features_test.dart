import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/episode_pages.dart';
import 'package:mangayomi/services/extension_preferences_service.dart';
import 'package:mangayomi/services/missing_cover_fetcher.dart';
import 'package:mangayomi/services/source_error_message.dart';
import 'package:mangayomi/services/source_login_store.dart';

void main() {
  test('141: indicazione 98T mirata, cancellata al ritorno in automatico', () {
    const id = 115;
    const link = 'https://example.test/meta/Porn/jstrm%3Atest.json';
    const msg = 'Solo catalogo. Seleziona Automatico.';
    expect(changesAsianPlayback(asianSourceId, 'asian_98t_playback'), isTrue);
    expect(changesAsianPlayback(asianSourceId, 'asian_stremio_local'), isTrue);
    expect(changesAsianPlayback(1, 'asian_98t_playback'), isFalse);
    expect(changesAsianPlayback(asianSourceId, 'asian_translation'), isFalse);
    final detail = MManga.fromJson({
      'emptyEpisodesMessage': msg,
      'chapters': [],
    });
    rememberEpisodeAvailability(
      id,
      asianSourceId,
      link,
      detail.emptyEpisodesMessage,
      empty: true,
    );
    expect(episodeAvailability(id, asianSourceId, link), msg);
    expect(episodeAvailability(id, 1, link), isNull);
    expect(episodeAvailability(id, asianSourceId, '$link?other'), isNull);
    rememberEpisodeAvailability(
      id,
      asianSourceId,
      link,
      'magnet:?dati',
      empty: true,
    );
    expect(
      episodeAvailability(id, asianSourceId, link),
      isNot(contains('magnet')),
    );
    rememberEpisodeAvailability(id, asianSourceId, link, null, empty: false);
    expect(episodeAvailability(id, asianSourceId, link), isNull);
  });

  test('141: distinguere un blocco HTTP da un controllo interattivo', () {
    const message =
        'Stripchat: richiesta bloccata (HTTP 403, Cloudflare 1010).';
    final info = describeSourceError(
      'Exception: Error: $message\n    at checkedGet (<eval>:182:20)',
    );
    expect(info.reason, message);
    expect(info.detail, contains('checkedGet'));
    expect(
      describeSourceError('Cloudflare timeout').reason,
      contains('attesa'),
    );
  });

  test('classifies source failures without dropping the detail', () {
    final login = describeSourceError(
      Exception('NOT_LOGGED_IN'),
      sourceName: 'AnimeWorld',
    );
    expect(login.reason, contains('AnimeWorld'));
    expect(login.reason, contains('sessione scaduta'));

    final blocked = describeSourceError(
      'Cloudflare verification required',
      sourceName: 'AnimeWorld',
    );
    expect(blocked.reason, contains('Cloudflare'));
    expect(blocked.detail, contains('Cloudflare'));

    final offline = describeSourceError(
      'SocketException: Failed host lookup',
      sourceName: 'AnimeWorld',
    );
    expect(offline.reason, contains('connessione non riuscita'));
  });

  test('recognizes expired video failures', () {
    expect(isExpiredVideoFailure('HTTP 403'), isTrue);
    expect(isExpiredVideoFailure('404 Not Found'), isTrue);
    expect(isExpiredVideoFailure('410 Gone'), isTrue);
    expect(isExpiredVideoFailure('connection timeout'), isTrue);
    expect(isExpiredVideoFailure('decoder failed'), isFalse);
  });

  test('fills a missing cover once and reuses the cache', () async {
    var loads = 0;
    final fetcher = MissingCoverFetcher(
      loadCover: (source, link, _) async {
        loads++;
        return 'https://cdn.example/$link.jpg';
      },
    );
    final source = Source()
      ..id = 7
      ..name = 'Example';
    final manga = MManga(name: 'Title', link: '/title');
    final seen = <String>[];

    expect(
      fetcher.coverFor(source, manga, onCover: (_, url) => seen.add(url)),
      isNull,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(loads, 1);
    expect(seen, ['https://cdn.example//title.jpg']);
    expect(
      fetcher.coverFor(source, manga, onCover: (_, url) => seen.add(url)),
      'https://cdn.example//title.jpg',
    );
    expect(loads, 1);
  });

  test('login session parsing keeps cookies and headers', () {
    final session = SourceLoginSession.fromLoginResult({
      'cookies': {'sid': 'abc'},
      'headers': {'Authorization': 'Bearer t'},
      'tokens': {'X-Token': 'z'},
    });
    expect(session.cookies, 'sid=abc');
    expect(session.headers['Authorization'], 'Bearer t');
    expect(session.headers['X-Token'], 'z');
  });

  test('login session is attached without dropping source cookies', () {
    final request = http.Request('GET', Uri.parse('https://source.example/a'))
      ..headers['cookie'] = 'pref=1';
    applyLoginSession(
      request,
      const SourceLoginSession(
        cookies: 'sid=abc; pref=ignored',
        headers: {'Authorization': 'Bearer t'},
      ),
    );
    expect(request.headers['cookie'], 'pref=1; sid=abc');
    expect(request.headers['Authorization'], 'Bearer t');
  });

  test('secure login store round-trips through the injected storage', () async {
    final memory = <String, String>{};
    final store = SourceLoginStore(
      write: (key, value) async => memory[key] = value,
      read: (key) async => memory[key],
      delete: (key) async => memory.remove(key),
    );
    await store.saveCredentials(3, {'username': 'ada', 'password': 'secret'});
    await store.saveSession(3, const SourceLoginSession(cookies: 'sid=abc'));
    expect(await store.readCredentials(3), {
      'username': 'ada',
      'password': 'secret',
    });
    expect((await store.readSession(3))!.cookies, 'sid=abc');
    await store.clear(3);
    expect(await store.readCredentials(3), isNull);
    expect(memory, isEmpty);
  });
}
