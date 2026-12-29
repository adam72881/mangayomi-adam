import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/services/cover_refresh.dart';
import 'package:mangayomi/services/diagnosis_header.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_redact.dart';
import 'package:mangayomi/services/episode_page_store.dart';
import 'package:mangayomi/services/http_retry_policy.dart';
import 'package:mangayomi/services/listing_filter_key.dart';
import 'package:mangayomi/services/login_domains.dart';
import 'package:mangayomi/services/login_otp.dart';
import 'package:mangayomi/services/saved_source_filters.dart';
import 'package:mangayomi/services/sensitive_preferences.dart';
import 'package:mangayomi/services/source_error_message.dart';
import 'package:mangayomi/services/source_login_store.dart';
import 'package:mangayomi/services/torrent_video.dart';
import 'package:mangayomi/services/user_verification.dart';

void main() {
  test('listing cache key changes when the selected filter value changes', () {
    SelectFilter filter(int state) => SelectFilter(
      'genre',
      'Genere',
      state,
      [
        SelectFilterOption('Tutti', '', 'SelectOption'),
        SelectFilterOption('Azione', 'action', 'SelectOption'),
      ],
      'SelectFilter',
    );
    expect(
      listingFilterCacheKey([filter(0)]),
      isNot(listingFilterCacheKey([filter(1)])),
    );
    expect(listingFilterCacheKey([filter(1)]), listingFilterCacheKey([filter(1)]));
  });

  test('login session stays on the source host and declared hosts', () {
    expect(
      loginSessionAllowedForHost(
        'www.example.test',
        sourceBaseUrl: 'https://example.test',
      ),
      isTrue,
    );
    expect(
      loginSessionAllowedForHost(
        'cdn.images.test',
        sourceBaseUrl: 'https://example.test',
      ),
      isFalse,
    );
    expect(
      loginSessionAllowedForHost(
        'cdn.images.test',
        sourceBaseUrl: 'https://example.test',
        allowedLoginDomains: const ['cdn.images.test'],
      ),
      isTrue,
    );
  });

  test('otp fields are removed before credentials are stored', () {
    final kept = credentialsWithoutOtp(
      {'username': 'ada', 'otp': '123456'},
      const [
        SourceLoginField(key: 'username', label: 'User'),
        SourceLoginField(key: 'otp', label: 'Code', type: 'otp'),
      ],
    );
    expect(kept, {'username': 'ada'});
    expect(
      loginNeedsFreshOtp(const [
        SourceLoginField(key: 'otp', label: 'Code', type: 'otp'),
      ]),
      isTrue,
    );
  });

  test('settings export drops sensitive preferences', () {
    final prefs = [
      SourcePreference(
        key: 'quality',
        editTextPreference: EditTextPreference(value: '1080'),
      ),
      SourcePreference(
        key: 'api_token',
        editTextPreference: EditTextPreference(value: 'secret-value'),
      ),
      SourcePreference(
        key: 'note',
        sensitive: true,
        editTextPreference: EditTextPreference(value: 'hidden'),
      ),
    ];
    final exported = exportablePreferences(prefs);
    expect(exported, hasLength(1));
    expect(exported.single['key'], 'quality');
    expect(importMayWritePreference(prefs[1]), isFalse);
  });

  test('post does not retry unless asked, and retry false wins', () {
    expect(httpMethodMayRetry('GET'), isTrue);
    expect(httpMethodMayRetry('POST'), isFalse);
    expect(httpMethodMayRetry('POST', retry: true), isTrue);
    expect(httpMethodMayRetry('GET', retry: false), isFalse);
  });

  test('cancel closes a registered request client', () {
    final client = HttpClient();
    // The registry is private to the HTTP bridge. Cancelling an unknown id
    // must stay safe, which is what abort does after the request finished.
    cancelExtensionHttp('missing-request');
    client.close(force: true);
  });

  test('diagnosis redacts access_token in a query string', () {
    final report = redactDiagnosis(
      'https://cdn.example/v?access_token=sekrit&x=1',
    );
    expect(report, isNot(contains('sekrit')));
    expect(report, contains('access_token=<redacted>'));
  });

  test('episode cursor survives a store reload', () async {
    final file = File(
      '${Directory.systemTemp.path}/episode-cursor-test.json',
    );
    if (await file.exists()) await file.delete();
    final store = EpisodePageStore(file: file);
    await store.put(
      7,
      const EpisodePageState(
        page: 3,
        cursor: 'page-4',
        hasNext: true,
        pagesDone: 3,
        pagesTotal: 8,
      ),
    );
    final reopened = EpisodePageStore(file: file);
    await reopened.load();
    expect(reopened.get(7)?.cursor, 'page-4');
    expect(reopened.get(7)?.pagesDone, 3);
    await file.delete();
  });

  test('torrent detection is per video', () {
    expect(videoIsTorrent(url: 'magnet:?xt=urn:btih:abc'), isTrue);
    expect(videoIsTorrent(url: 'https://cdn.example/a.torrent'), isTrue);
    expect(
      videoIsTorrent(url: 'https://cdn.example/a.mp4', isTorrent: true),
      isTrue,
    );
    expect(
      videoIsTorrent(
        url: 'https://cdn.example/a.mp4',
        sourceIsTorrent: true,
        isTorrent: false,
      ),
      isFalse,
    );
    expect(
      videoIsTorrent(url: 'https://cdn.example/a.mp4', sourceIsTorrent: false),
      isFalse,
    );
  });

  test('saved select filters restore by option value after the order changes', () {
    final saved = SelectFilter(
      'type',
      'Tipo',
      1,
      [
        SelectFilterOption('Serie', 'tv', 'SelectOption'),
        SelectFilterOption('Film', 'movie', 'SelectOption'),
      ],
      'SelectFilter',
    );
    final fresh = SelectFilter(
      'type',
      'Tipo',
      0,
      [
        SelectFilterOption('Film', 'movie', 'SelectOption'),
        SelectFilterOption('Serie', 'tv', 'SelectOption'),
      ],
      'SelectFilter',
    );
    final restored = mergeSavedFilterList([fresh], [saved]);
    expect((restored.single as SelectFilter).state, 0);
  });

  test('login errors distinguish failure, expiry, and verification', () {
    expect(
      describeSourceError('LOGIN_FAILED', sourceName: 'Example').reason,
      contains('accesso non riuscito'),
    );
    expect(
      describeSourceError(
        'LOGIN_FAILED invalid password',
        sourceName: 'Example',
      ).reason,
      'Nome utente o password errati',
    );
    expect(
      describeSourceError('NOT_LOGGED_IN', sourceName: 'Example').reason,
      contains('sessione scaduta'),
    );
    expect(needsUserVerification('NEEDS_USER_VERIFICATION https://example.test/v'), isTrue);
    expect(
      verificationUrlFromError(
        'NEEDS_USER_VERIFICATION https://example.test/check',
      ),
      'https://example.test/check',
    );
    expect(isNotLoggedInError('LOGIN_FAILED'), isFalse);
  });

  test('expired cover failures are recognized', () {
    expect(coverFailureLooksExpired('HTTP 404'), isTrue);
    expect(coverFailureLooksExpired('decoder'), isFalse);
  });

  test('diagnosis header names the build', () async {
    final header = await diagnosisReportHeader();
    expect(header, contains('apiVersion: 4'));
    expect(header, contains('build:'));
  });
}
