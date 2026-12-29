import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/services/extension_cache.dart';
import 'package:mangayomi/services/listing_page_cache.dart';
import 'package:mangayomi/services/source_error_message.dart';
import 'package:mangayomi/services/source_login.dart';
import 'package:mangayomi/services/source_login_store.dart';

void main() {
  test('a worker re-reads the session another isolate saved', () async {
    final memory = <String, String>{};
    SourceLoginStore store() => SourceLoginStore(
      write: (key, value) async => memory[key] = value,
      read: (key) async => memory[key],
      delete: (key) async => memory.remove(key),
    );
    final workerA = store();
    final workerB = store();

    await workerA.saveSession(4, const SourceLoginSession(cookies: 'sid=old'));
    expect((await workerB.readSession(4))!.cookies, 'sid=old');

    await workerA.saveSession(4, const SourceLoginSession(cookies: 'sid=new'));
    expect((await workerB.readSession(4))!.cookies, 'sid=new');

    await workerA.clear(4);
    expect(await workerB.readSession(4), isNull);
  });

  test('login invalidates that source listing cache', () {
    listingPageCache.set('8|popular|1|', MPages(list: [], hasNextPage: false));
    listingPageCache.set('9|popular|1|', MPages(list: [], hasNextPage: false));
    final before = sourceSessionRevision.value;
    invalidateSourceSession(8);
    expect(listingPageCache.get('8|popular|1|'), isNull);
    expect(listingPageCache.get('9|popular|1|'), isNotNull);
    expect(bypassListingCache, isTrue);
    expect(sourceSessionRevision.value, before + 1);
    bypassListingCache = false;
    listingPageCache.clear();
  });

  test('password fields keep surrounding spaces', () {
    const password = SourceLoginField(
      key: 'password',
      label: 'Password',
      type: 'password',
    );
    const username = SourceLoginField(
      key: 'username',
      label: 'Username',
      type: 'text',
    );
    expect(loginFieldValue(password, '  secret  '), '  secret  ');
    expect(loginFieldValue(username, '  ada  '), 'ada');
  });

  test('login drops the extension cache for that source', () {
    extensionCache.set(8, 'listing', 'anonymous');
    extensionCache.set(9, 'listing', 'other');
    invalidateSourceSession(8);
    expect(extensionCache.get(8, 'listing'), isNull);
    expect(extensionCache.get(9, 'listing'), 'other');
    bypassListingCache = false;
    extensionCache.clear(9);
  });

  test('a login error shows the extension text unless it is LOGIN_FAILED', () {
    expect(
      describeSourceError(
        'Exception: Extension "SimpCity" failed while login({}): Error: LOGIN_FAILED',
        sourceName: 'SimpCity',
      ).reason,
      'Nome utente o password errati',
    );
    expect(
      describeSourceError(
        'Exception: Extension "SimpCity" failed while login({}): Error: connessione non riuscita',
        sourceName: 'SimpCity',
      ).reason,
      'connessione non riuscita',
    );
  });
}
