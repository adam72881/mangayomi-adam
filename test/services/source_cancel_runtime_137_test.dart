// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/isolate_service.dart'
    show completeIsolateReply;
import 'package:mangayomi/services/http/cookie_jar.dart';
import 'package:mangayomi/services/http/cookie_domain.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/source_login_store.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  test('139: una risposta incompatibile termina la richiesta e permette di riprovare', () async {
    final fuoriFormato = Completer<String>();
    final fallimento = expectLater(fuoriFormato.future, throwsFormatException);
    completeIsolateReply(fuoriFormato, {'success': true, 'data': 10});
    await fallimento;
    final opzionale = Completer<String?>();
    completeIsolateReply(opzionale, {'success': true, 'data': null});
    expect(await opzionale.future, isNull);
    final annullata = Completer<bool>()..complete(false);
    completeIsolateReply(annullata, {'success': true, 'data': true});
    expect(await annullata.future, isFalse);
  });

  test(
    '139: identità del browser separata e cancellazioni visibili al worker',
    () async {
      final dir = await Directory.systemTemp.createTemp('jar-worker-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/cookies.json');
      final first = CookieJar(file: file);
      final reader = CookieJar(file: file);
      final origin = Uri.parse('https://uno.example/');
      final other = Uri.parse('https://altro.example/');
      first.rememberBrowser(origin, 'Browser uno');
      first.rememberBrowser(other, 'Browser due');
      first.mergeSetCookie(origin, 'flag=1; Path=/; Secure');
      final before = first.revision;
      first.mergeSetCookie(origin, 'flag=1; Path=/; Secure');
      expect(first.revision, before);
      await first.save();
      await reader.load();
      expect(reader.browserAgent(origin), 'Browser uno');
      expect(reader.browserAgent(other), 'Browser due');
      expect(reader.browserAgent(Uri.parse('https://terzo.example')), isNull);
      first.clearHost(origin.host);
      await first.save();
      await reader.reloadFromDisk();
      expect(reader.browserAgent(origin), isNull);
      expect(reader.cookieHeader(origin), isEmpty);
      expect(reader.browserAgent(other), 'Browser due');
    },
  );

  group('detail read does not cancel the source call', () {
    late Directory directory;
    late Isar db;
    late PathProviderPlatform previousPaths;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final previous = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        await Isar.initializeIsarCore(download: true);
      } finally {
        HttpOverrides.global = previous;
      }
    });

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('detail-read-');
      previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      db = await Isar.open(
        [
          MangaSchema,
          ChapterSchema,
          SettingsSchema,
          SourceSchema,
          UpdateSchema,
          HistorySchema,
          DownloadSchema,
        ],
        directory: directory.path,
        name: 'detail_read',
      );
      app.isar = db;
      db.writeTxnSync(() {
        db.settings.putSync(Settings());
        db.sources.putSync(
          Source(
            id: 1,
            name: 'Gofile',
            lang: 'en',
            isAdded: true,
            sourceCode: 'class DefaultExtension {}',
          ),
        );
        db.mangas.putSync(
          Manga(
            id: 1,
            name: 'Album',
            sourceId: 1,
            source: 'Gofile',
            lang: 'en',
            link: '/album',
            author: '',
            artist: '',
            genre: [],
            imageUrl: '',
            status: Status.unknown,
            description: '',
            favorite: false,
          ),
        );
      });
    });

    tearDown(() async {
      await db.close(deleteFromDisk: true);
      await directory.delete(recursive: true);
      PathProviderPlatform.instance = previousPaths;
    });

    test(
      'ref.read of a slow detail refresh completes instead of cancelling',
      () async {
        final container = ProviderContainer(
          overrides: [
            getDetailProvider.overrideWith((ref, args) async {
              await Future<void>.delayed(const Duration(milliseconds: 300));
              return MManga(
                name: 'Album',
                link: '/album',
                description: 'Loaded',
                chapters: [MChapter(name: 'Episode 1', url: '/e/1')],
              );
            }),
          ],
        );
        addTearDown(container.dispose);

        final refresh = container.read(
          updateMangaDetailProvider(
            mangaId: 1,
            isInit: false,
            showToast: false,
          ).future,
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await refresh.timeout(const Duration(seconds: 5));

        final stored = await chapterRepository.getAllByMangaIds([1]);
        expect(stored.map((chapter) => chapter.url), contains('/e/1'));
        expect(db.mangas.getSync(1)?.description, 'Loaded');
      },
    );
  });

  test(
    'a host future that finishes after dispose does not call into QuickJS',
    () async {
      final runtime = getJavascriptRuntime();
      final pending = Completer<String>();
      runtime.onMessage('later', (_) => pending.future);
      final evaluated = runtime.evaluate('''
      globalThis.result = "waiting";
      sendMessage("later", "null").then((value) => { globalThis.result = value; });
      "started";
    ''');
      expect(evaluated.isError, isFalse, reason: evaluated.stringResult);

      runtime.markDead();
      runtime.dispose();
      pending.complete('late');
      await pending.future;
      await runtime.waitForPendingHostFutures();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final next = getJavascriptRuntime();
      addTearDown(next.dispose);
      final again = next.evaluate('1 + 1');
      expect(again.isError, isFalse);
      expect(again.stringResult, '2');
    },
  );

  test('concurrent session reads do not deadlock', () async {
    final memory = <String, String>{};
    final store = SourceLoginStore(
      write: (key, value) async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        memory[key] = value;
      },
      read: (key) async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return memory[key];
      },
      delete: (key) async => memory.remove(key),
    );
    await store.saveSession(3, const SourceLoginSession(cookies: 'sid=1'));
    final reads = await Future.wait([
      for (var i = 0; i < 8; i++) store.readSession(3),
    ]).timeout(const Duration(seconds: 2));
    expect(reads.every((session) => session?.cookies == 'sid=1'), isTrue);
  });

  test('a worker jar reloads clearance saved by the solver isolate', () async {
    final directory = await Directory.systemTemp.createTemp('cf-jar-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/cookie_jar.json');
    final solver = CookieJar(file: file);
    await solver.load();
    solver.mergeNameValues(Uri.parse('https://www.iwara.tv/'), [
      'cf_clearance=solved; Domain=iwara.tv; Path=/',
    ]);
    solver.cloudflareUserAgent =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/131.0.0.0';
    await solver.save();

    final worker = CookieJar(file: file);
    await worker.load();
    expect(
      worker.cookieHeader(Uri.parse('https://api.iwara.tv/videos')),
      contains('cf_clearance=solved'),
    );

    final stale = CookieJar(file: File('${directory.path}/missing.json'));
    await stale.load();
    expect(
      stale.cookieHeader(Uri.parse('https://api.iwara.tv/videos')),
      isEmpty,
    );
    stale.file = file;
    await stale.reloadFromDisk();
    expect(
      stale.cookieHeader(Uri.parse('https://api.iwara.tv/videos')),
      contains('cf_clearance=solved'),
    );
    expect(stale.cloudflareUserAgent, contains('Chrome/131'));

    await worker.reloadFromDisk();
    expect(
      worker.cookieHeader(Uri.parse('https://api.iwara.tv/videos')),
      contains('cf_clearance=solved'),
    );
    expect(worker.cloudflareUserAgent, contains('Chrome/131'));
    expect(
      cloudflareSolveUrl(
        'https://api.iwara.tv/videos',
        sourceBaseUrl: 'https://www.iwara.tv',
      ),
      'https://www.iwara.tv/',
    );
  });

  test('clearance retry replaces a desktop extension User-Agent', () {
    final request =
        http.Request('GET', Uri.parse('https://api.iwara.tv/videos'))
          ..headers[HttpHeaders.userAgentHeader] =
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/131.0.0.0';
    applyStoredRequestHeaders(
      request,
      cookieHeaders: const {HttpHeaders.cookieHeader: 'cf_clearance=solved'},
      userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)',
      useDefaultUserAgent: true,
    );
    expect(
      request.headers[HttpHeaders.userAgentHeader],
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)',
    );
    expect(
      request.headers[HttpHeaders.cookieHeader],
      contains('cf_clearance=solved'),
    );
  });

  test(
    'a short HTTP timeout waits while a Cloudflare solve is running',
    () async {
      cloudflareSolvesInFlight = 1;
      addTearDown(() => cloudflareSolvesInFlight = 0);
      final send = Future<http.StreamedResponse>.delayed(
        const Duration(milliseconds: 80),
        () => http.StreamedResponse(const Stream.empty(), 200),
      );
      final response = await sendAllowingCloudflareSolve(
        send,
        const Duration(milliseconds: 20),
      );
      expect(response.statusCode, 200);
    },
  );
}
