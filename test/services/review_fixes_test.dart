import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/modules/browse/extension/user_verification_prompt.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_redact.dart';
import 'package:mangayomi/services/episode_pages.dart';
import 'package:mangayomi/services/saved_source_filters.dart';
import 'package:mangayomi/services/sensitive_preferences.dart';
import 'package:mangayomi/services/source_preference_visibility.dart';

void main() {
  test('cancelled request ids are remembered and unknown ids stay safe', () {
    cancelExtensionHttp('review-cancel');
    expect(extensionHttpCancelled('review-cancel'), isTrue);
    expect(extensionHttpCancelled('other'), isFalse);
    cancelExtensionHttp('');
  });

  test('HEAD and PUT keep retry options after the timeout', () {
    final head = parseHttpBridgeCall('HEAD', [
      null,
      null,
      'https://example.test/h',
      {'Accept': 'text/plain'},
      1500,
      {'retry': false, 'requestId': 'head-1'},
    ]);
    expect(head.retry, isFalse);
    expect(head.requestId, 'head-1');
    expect(head.timeout, const Duration(milliseconds: 1500));

    final put = parseHttpBridgeCall('PUT', [
      null,
      null,
      'https://example.test/p',
      {'Content-Type': 'application/json'},
      {'a': 1},
      2000,
      {'retry': true},
    ]);
    expect(put.retry, isTrue);
    expect(put.body, {'a': 1});
  });

  test('map bodies are JSON or form encoded', () {
    expect(
      encodeHttpBody({'q': 'a b'}, {'Content-Type': 'application/json'}),
      '{"q":"a b"}',
    );
    expect(
      encodeHttpBody(
        {'q': 'a b'},
        {'Content-Type': 'application/x-www-form-urlencoded'},
      ),
      'q=a+b',
    );
    expect(encodeHttpBody('raw', null), 'raw');
    final legacy = prepareHttpBody({'action': 'favorite'}, {});
    expect(legacy.body, 'action=favorite');
    expect(
      legacy.headers?[HttpHeaders.contentTypeHeader],
      'application/x-www-form-urlencoded',
    );
    final nested = prepareHttpBody({'q': 'a', 'n': 1}, {});
    expect(nested.body, '{"q":"a","n":1}');
    expect(nested.headers?[HttpHeaders.contentTypeHeader], 'application/json');
  });

  test('cover cache folder is the cover directory', () {
    expect(coverCacheFolderName, 'cacheimagecover');
    expect(coverCacheFolderName, isNot('cacheimagemanga'));
  });

  test('api key preferences are sensitive and export keeps saved values', () {
    final declared = SourcePreference(
      key: 'quality',
      editTextPreference: EditTextPreference(value: '720'),
    );
    final stored = SourcePreference(
      key: 'quality',
      editTextPreference: EditTextPreference(value: '1080'),
    );
    final exported = preferencesForExport([declared], [stored]);
    expect(exported.single.editTextPreference?.value, '1080');

    final flagged = SourcePreference(key: 'note', sensitive: true);
    final merged = preferencesForExport(
      [flagged],
      [SourcePreference(key: 'note')],
    );
    expect(merged.single.sensitive, isTrue);

    expect(
      preferenceIsSensitive(
        SourcePreference(
          key: 'api_key',
          editTextPreference: EditTextPreference(value: 'secret'),
        ),
      ),
      isTrue,
    );
    expect(
      preferenceIsSensitive(
        SourcePreference(
          key: 'api-key',
          editTextPreference: EditTextPreference(value: 'secret'),
        ),
      ),
      isTrue,
    );
  });

  test('a saved episode cursor past page 1 is not reset', () {
    expect(episodeCursorMayResetToFirstPage(null), isTrue);
    expect(episodeCursorMayResetToFirstPage(1), isTrue);
    expect(episodeCursorMayResetToFirstPage(3), isFalse);
    expect(
      episodeCursorShouldAdoptFirstPage(
        isInit: true,
        savedPage: 4,
        savedHasNext: false,
      ),
      isFalse,
    );
    expect(
      episodeCursorShouldAdoptFirstPage(
        isInit: false,
        savedPage: 4,
        savedHasNext: false,
      ),
      isTrue,
    );
  });

  test('diagnosis redacts a JSON access token', () {
    final report = redactDiagnosis('{"access_token": "sekrit", "ok": true}');
    expect(report, isNot(contains('sekrit')));
    expect(report, contains('access_token'));
  });

  test('saved sort filters restore by option name', () {
    final saved = SortFilter(
      'sort',
      'Ordine',
      SortState(1, true, 'SortState'),
      [
        SelectFilterOption('Titolo', 'title', 'SelectOption'),
        SelectFilterOption('Data', 'date', 'SelectOption'),
      ],
      'SortFilter',
    );
    final fresh = SortFilter(
      'sort',
      'Ordine',
      SortState(0, false, 'SortState'),
      [
        SelectFilterOption('Data', 'uploaded', 'SelectOption'),
        SelectFilterOption('Titolo', 'name', 'SelectOption'),
      ],
      'SortFilter',
    );
    final restored = mergeSavedFilterList([fresh], [saved]);
    expect((restored.single as SortFilter).state.index, 0);
    expect((restored.single as SortFilter).state.ascending, isTrue);
  });

  test('verification cookies merge and unchanged cookies do not count', () {
    expect(
      mergeCookieHeaders('sid=old; theme=dark', 'sid=new; cf=1'),
      'sid=new; theme=dark; cf=1',
    );
    expect(verificationCookiesChanged('sid=old', 'sid=old'), isFalse);
    expect(verificationCookiesChanged('sid=old', 'sid=new'), isTrue);
    expect(verificationCookiesChanged('', ''), isFalse);
  });

  test('download header copies do not mutate the shared map', () {
    final shared = {'Referer': 'https://example.test'};
    final page = Map<String, String>.from(shared)..['X-Page'] = '1';
    expect(shared.containsKey('X-Page'), isFalse);
    expect(page['X-Page'], '1');
  });

  test('storage usage source clears the cover folder', () {
    final source = File(
      'lib/modules/more/data_and_storage/providers/storage_usage.dart',
    ).readAsStringSync();
    expect(source, contains('coverCacheFolderName'));
    expect(source.contains("getCacheDirectory('cacheimagemanga')"), isTrue);
    final coverClear = source.substring(source.indexOf('clearCoverCache'));
    expect(coverClear, contains('coverCacheFolderName'));
    expect(coverClear, isNot(contains('cacheimagemanga')));
  });
}
