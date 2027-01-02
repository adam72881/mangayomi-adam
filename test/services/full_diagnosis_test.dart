import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/app_build.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/diagnosis_upload.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_checks.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_envelope.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_probe.dart';
import 'package:mangayomi/services/diagnostics/full_diagnosis.dart';
import 'package:mangayomi/services/preinstall_extension_repo.dart';
import 'package:mangayomi/utils/constant.dart' show defaultUserAgent;

const _repo = String.fromEnvironment('SOURCES_DIR');
const _real = bool.fromEnvironment('CHECK_DIAGNOSIS_PUBLIC');
const _id = 9284011653;
const _target = 'esempio/diagnosi-private';
const _testValue = 'test-locale-non-inviare';
const _script = r'''
class DefaultExtension extends MProvider {
  get supportsLatest() { return true; }
  getHeaders() { return {'User-Agent':'Agente-di-prova', 'cookie':'altra-sessione', 'Referer':'https://livecamrips.to/'}; }
  async getPopular() {
    if (this.source.additionalParams) throw new Error('Dati privati nel motore');
    const browser = new Client();
    const result = await browser.get('https://livecamrips.to/models', {'Cookie':'sessione-privata', 'Authorization':'privato'});
    if (result.headers['set-cookie']) throw new Error('Cookie nel test');
    if (result.statusCode !== 200) throw new Error('Accesso non riuscito');
    const node = new Document(result.body).selectFirst('a');
    return {list:[{name:node.text, link:node.getHref}],hasNextPage:false};
  }
  async getDetail(url) {
    const page = await new Client().get(url);
    if (page.statusCode !== 200) throw new Error('Scheda fallita');
    return {name:'Titolo-riservato',link:url,episodes:[]};
  }
  async getLatestUpdates() {
    const response = await new Client().get('https://livecamrips.to/');
    return {list:[{name:'Titolo-riservato', link:'/pagina'}],hasNextPage:false};
  }
  getFilterList() { return [{type_name:'TextFilter', name:'Anno',state:''}]; }
  async getVideoList() { throw new Error('Il lettore non deve mai essere avviato'); }
}
''';

Source _source([String js = _script]) => Source(
  id: _id,
  isAdded: true,
  isActive: true,
  baseUrl: 'https://livecamrips.to',
  name: 'Nome-privato',
  sourceCodeUrl: probeSources[_id]!.url,
  sourceCode: js,
  itemType: ItemType.anime,
  version: '1.4.3',
)..sourceCodeLanguage = SourceCodeLanguage.javascript;

http.Response _json(Object data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json'},
);
const _publicMetadata = {
  'id': 1516764971,
  'private': false,
  'visibility': 'public',
  'full_name': 'adam72881/mangayomi-adam',
  'default_branch': 'main',
  'permissions': {'push': true},
};
http.Response _info() => _json(_publicMetadata);
http.Response _manualInfo() => _json({
  'private': true,
  'visibility': 'private',
  'full_name': _target,
  'permissions': {'push': true},
});
http.Response _stored(String name) => _json({
  'content': {'path': name},
}, 201);
http.Response _feed(http.Request request) {
  if (request.url.toString() == iosSourceUrl) {
    return _json({
      'apps': [
        {
          'bundleIdentifier': 'com.kodjodevf.mangayomi',
          'versions': [
            {
              'version': appVersionName,
              'buildVersion': '141',
              'size': 1234,
              'downloadURL': 'https://github.com/adam72881/mangayomi-adam/releases/download/ios-0.9.98-141/Mangayomi-0.9.98-141.ipa',
            },
          ],
        },
      ],
    });
  }
  if (request.url.toString() != preinstalledAnimeRepoUrl) {
    throw StateError('Indirizzo inatteso');
  }
  return _json([
    for (final entry in probeSources.entries)
      {
        'id': entry.key,
        'sourceCodeUrl': entry.value.url,
        'sourceCodeLanguage': 1,
        'itemType': 1,
        'version': '1.4.4',
      },
  ]);
}

http.Response _catalog(http.Request request) => http.Response(
  '<a href="https://livecamrips.to/pagina-privata">Titolo-riservato</a>',
  200,
  headers: {
    'content-type': 'text/html; charset=utf-8',
    'set-cookie': 'segreto-di-rete',
  },
);

class _Worker extends ProbeWorker {
  _Worker(this.read);
  final Future<List<CheckPart>> Function(Source) read;
  @override
  Future<List<CheckPart>> run(Source source) => read(source);
}

Future<List<CheckPart>> _probe(
  Source source,
  Future<http.Response> Function(http.Request) reply,
) async {
  final network = DiagnosticHttp(makeClient: () => MockClient(reply));
  return SourceProbe(_id, network).check(source);
}

void main() {
  if (_real) {
    test('Prova esplicita dei cataloghi pubblici, senza invio GitHub', () async {
      final index = jsonDecode(
        File('$_repo/anime_index.json').readAsStringSync(),
      ) as List;
      const selection = String.fromEnvironment('DIAGNOSIS_SOURCES');
      final selected = selection.split(',');
      final sources = <Source>[];
      for (final entry in index) {
        final site = probeSources[entry['id']];
        if (site == null ||
            (selection.isNotEmpty && !selected.contains(site.slug))) {
          continue;
        }
        sources.add(
          Source.fromJson(entry)
            ..isAdded = true
            ..isActive = true
            ..sourceCode = File('$_repo/src/${site.slug}.js')
                .readAsStringSync(),
        );
      }
      final task = FullDiagnosis(
        installed: () => sources,
        uploader: () => _LocalOnly(),
      );
      addTearDown(task.dispose);
      await task.run();
      expect(task.results.length, 4 + sources.length);
      expect(task.packet, isNotNull);
      expect(task.sentTo, isNull);
      for (final result in task.results) {
        final clients = result.parts
            .expand((p) => p.requests)
            .map((r) => r.rust ? 'rhttp' : 'Dart')
            .toSet()
            .join(', ');
        stdout.writeln(
          'ESITO ${result.name} [$clients] ${result.parts.map((p) => p.brief).join(' | ')}',
        );
      }
      expect(task.results[1].principal.state, CheckState.ok);
      expect(sources, isNotEmpty);
    }, timeout: const Timeout(Duration(minutes: 5)));
    return;
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      diagnosisRepoKey: _target,
      diagnosisTokenKey: 'solo-privato',
      publicDiagnosisTokenKey: _testValue,
    });
  });

  if (_repo.isNotEmpty) {
    test('Tutti gli identificativi, i pacchetti e le origini corrispondono all’indice reale', () {
      final rows = jsonDecode(
        File('$_repo/anime_index.json').readAsStringSync(),
      ) as List;
      expect(rows.length, probeSources.length);
      for (final entry in rows) {
        final site = probeSources[entry['id']]!;
        expect(site.name, entry['name']);
        expect(site.url, entry['sourceCodeUrl']);
        expect(site.hosts, contains(Uri.parse(entry['baseUrl']).host));
      }
    });
  }

  test(
    'Il controllo valuta QuickJS e il DOM, non solo i nomi delle funzioni',
    () {
      final check = checkJsEngine();
      expect(check.state, CheckState.ok, reason: check.brief);
    },
  );

  test(
    'Si avvia un worker separato e si arresta una richiesta non ammessa',
    () async {
      final parts = await ProbeWorker().run(
        _source(r'''
      class DefaultExtension extends MProvider {
        get supportsLatest(){return false;}
        async getPopular(){
          await new Client().get('http://example.invalid/dati');
          throw new Error('Operazione esclusa');
        }
      }
    ''')..id = 7311902045,
      );
      expect(
        parts.first.state,
        CheckState.restricted,
        reason: jsonEncode(parts),
      );
      expect(parts.first.requests, isEmpty);
    },
  );

  test('Una sola pressione: filtri, elenco, scheda, recenti, invio cifrato senza cronologia', () async {
    final pages = <http.Request>[];
    final requests = <http.Request>[];
    final feeds = <http.Request>[];
    final source = _source()
      ..additionalParams = 'dati-privati'
      ..headers = 'sessione-privata';
    diagnosisLog.add(
      DiagnosisEvent(kind: 'console', message: 'registro-privato'),
    );
    addTearDown(diagnosisLog.clear);
    final task = FullDiagnosis(
      installed: () => [
        source,
        Source(id: 7, isAdded: true, name: 'altra-app-privata'),
      ],
      network: DiagnosticHttp(
        makeClient: () => MockClient((req) async {
          feeds.add(req);
          return _feed(req);
        }),
      ),
      worker: () => _Worker(
        (s) => _probe(s, (r) async {
          pages.add(r);
          return _catalog(r);
        }),
      ),
      uploader: () => DiagnosisUploader(
        client: MockClient((req) async {
          requests.add(req);
          return req.method == 'GET'
              ? _info()
              : _stored('rapporti/${req.url.pathSegments.last}');
        }),
      ),
    );
    addTearDown(task.dispose);
    await Future.wait([task.run(), task.run()]);
    await task.send();
    expect(feeds.map((r) => r.url.toString()), [
      iosSourceUrl,
      preinstalledAnimeRepoUrl,
    ]);
    expect(task.results.length, 5);
    expect(task.results.last.parts.map((p) => p.step), [
      CheckStep.popular,
      CheckStep.detail,
      CheckStep.latest,
      CheckStep.filters,
    ]);
    expect(
      task.results.last.parts.every((p) => p.state == CheckState.ok),
      isTrue,
      reason: jsonEncode(task.results.last),
    );
    expect(task.results.last.hasUpdate, isTrue);
    expect(task.notProbed, 1);
    expect(pages.map((req) => req.url.path), [
      '/models',
      '/pagina-privata',
      '/',
    ]);
    expect(
      [...pages, ...feeds].every(
        (r) =>
            !r.headers.containsKey('authorization') &&
            !r.headers.containsKey('cookie'),
      ),
      isTrue,
    );
    expect(requests.map((r) => r.method), ['GET', 'PUT']);
    expect(
      requests.every(
        (r) =>
            r.url.host == 'api.github.com' &&
            !r.followRedirects &&
            r.url.path.startsWith('/repos/adam72881/mangayomi-adam') &&
            r.headers['authorization'] == 'Bearer $_testValue',
      ),
      isTrue,
    );
    final stored = jsonDecode(requests.last.body);
    expect(stored['branch'], 'diagnosi');
    expect(stored.containsKey('sha'), isFalse);
    expect(
      requests.last.url.path,
      '/repos/adam72881/mangayomi-adam/contents/rapporti/${task.packet!.name}',
    );
    final envelope = utf8.decode(base64Decode(stored['content']));
    expect(envelope, task.packet!.uploadText);
    expect(envelope, isNot(contains('LiveCamRips')));
    expect(envelope, isNot(contains('risultati')));
    expect(envelope.split('.'), hasLength(5));
    expect(
      task.sentTo,
      '$publicDiagnosisRepo · diagnosi · ${task.packet!.name}',
    );
    final report = task.packet!.content;
    expect(jsonDecode(report)['build'], appBuildNumber);
    expect(jsonDecode(report)['variante'], appBuildVariant);
    expect(report, contains('LiveCamRips'));
    for (final private in [
      'Titolo-riservato',
      'pagina-privata',
      _testValue,
      'https://',
      'segreto-di-rete',
      'sessione-privata',
      'dati-privati',
      'Nome-privato',
      'altra-app-privata',
      'registro-privato',
    ]) {
      expect(report, isNot(contains(private)));
    }
  });

  test('Distingue 403, verifica esplicita, contenuto ordinario, login, errori di rete e server', () {
    expect(
      responseState(
        http.Response('No', 403, headers: {'server': 'cloudflare'}),
      ),
      CheckState.denied,
    );
    expect(
      responseState(
        http.Response(
          '<html>...</html>',
          403,
          headers: {'cf-mitigated': 'challenge'},
        ),
      ),
      CheckState.challenge,
    );
    expect(
      responseState(http.Response('<title>Just a moment...</title>', 403)),
      CheckState.interstitial,
    );
    expect(responseState(_json({'title': 'Just a moment...'})), CheckState.ok);
    expect(responseState(http.Response('', 401)), CheckState.login);
    expect(responseState(http.Response('', 429)), CheckState.limited);
    expect(responseState(http.Response('', 503)), CheckState.server);
    expect(
      networkFailure(const SocketException('Failed host lookup')),
      CheckState.dns,
    );
    expect(networkFailure(const HandshakeException('Errore')), CheckState.tls);
    expect(networkFailure(TimeoutException('Errore')), CheckState.timeout);
  });

  test('Una richiesta di verifica della sola estensione non diventa una sfida confermata', () async {
    final result = await _probe(
      _source(
        _script.replaceFirst(
          'const node =',
          "throw new Error('NEEDS_USER_VERIFICATION dati-privati'); const node =",
        ),
      ),
      (r) async => _catalog(r),
    );
    expect(result.first.state, CheckState.sourceCheck);
    expect(result.first.requests.single.status, 200);
    expect(jsonEncode(result), isNot(contains('dati-privati')));
  });

  test('Una verifica o un limite fermano le richieste successive, senza browser né tentativi aggiuntivi', () async {
    for (final status in [403, 429, 401]) {
      var total = 0;
      final result = await _probe(_source(), (r) async {
        total++;
        return http.Response(
          'pagina',
          status,
          headers: {'cf-mitigated': 'challenge'},
        );
      });
      expect(
        result.first.state,
        {
          403: CheckState.challenge,
          429: CheckState.limited,
          401: CheckState.login,
        }[status],
      );
      expect(total, 1);
    }
  });

  test(
    'Nessun reindirizzamento esterno o al login, nessun metodo che scriva dati',
    () async {
      final paths = <String>[];
      final script = _script.replaceFirst('const browser =', r'''
      const client=new Client();
      await client.get('https://livecamrips.to/login');
      await client.get('https://livecamrips.to/page?access_token=riservato');
      await client.get('https://example.invalid/privato');
      await client.post('https://livecamrips.to/write',{},'privato');
      await client.get('https://livecamrips.to/test.mp4');
      await client.get('https://livecamrips.to:9000/');
      const browser =''');
      final result = await _probe(_source(script), (req) async {
        paths.add(req.url.path);
        return http.Response(
          '',
          302,
          headers: {'location': 'https://example.invalid/app'},
        );
      });
      expect(paths, ['/models']);
      expect(result.first.excluded, 6);
      expect(result.first.state, CheckState.redirect);
    },
  );

  test(
    'Esaurimento del tempo e dimensione eccessiva non sono pagine di verifica',
    () async {
      final network = DiagnosticHttp(
        timeout: const Duration(milliseconds: 20),
        makeClient: () =>
            MockClient((req) => Completer<http.Response>().future),
      );
      final timeout = await SourceProbe(_id, network).check(_source());
      expect(timeout.first.state, CheckState.timeout);
      final big = await _probe(
        _source(),
        (req) async => http.Response('x' * 3200001, 200),
      );
      expect(big.first.state, CheckState.tooLarge);
    },
  );

  test('Se il server non risponde, il rapporto resta lo stesso e non si ripetono le prove', () async {
    final writes = <http.Request>[];
    var feeds = 0;
    final task = FullDiagnosis(
      installed: () => [],
      network: DiagnosticHttp(
        makeClient: () => MockClient((req) async {
          feeds++;
          return http.Response('non JSON', 200);
        }),
      ),
      uploader: () => DiagnosisUploader(
        client: MockClient((req) async {
          if (req.method == 'GET') return _info();
          writes.add(req);
          if (writes.length <= 2) throw const SocketException('privato');
          return _stored('rapporti/${req.url.pathSegments.last}');
        }),
      ),
    );
    addTearDown(task.dispose);
    await task.run();
    expect(task.sentTo, isNull);
    expect(writes, hasLength(2));
    expect(task.results.last.principal.state, CheckState.invalid);
    expect(task.deliveryError!.message, isNot(contains('privato')));
    await task.send();
    expect(task.sentTo, isNotNull);
    expect(feeds, 2);
    expect(writes, hasLength(3));
    expect(writes.first.body, writes.last.body);
    expect(writes.first.url, writes.last.url);
  });

  test('Annullamento: nessun invio parziale', () async {
    final entered = Completer<void>();
    final blocked = Completer<List<CheckPart>>();
    var sent = false;
    final task = FullDiagnosis(
      installed: () => [_source()],
      network: DiagnosticHttp(
        makeClient: () => MockClient((r) async => _feed(r)),
      ),
      worker: () => _Worker((s) {
        entered.complete();
        return blocked.future;
      }),
      uploader: () {
        sent = true;
        return DiagnosisUploader();
      },
    );
    addTearDown(task.dispose);
    final job = task.run();
    await entered.future.timeout(const Duration(seconds: 8));
    task.cancel();
    blocked.complete(const [CheckPart(CheckStep.source, CheckState.ok)]);
    await job;
    expect(task.cancelled, isTrue);
    expect(task.packet, isNull);
    expect(sent, isFalse);
  });

  test('Il portachiavi mantiene il repository personalizzato e richiede il token solo la prima volta', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final packet = DiagnosisPacket(
      'esito',
      DateTime.utc(2026),
      automatic: false,
    );
    final calls = <http.Request>[];
    final uploader = DiagnosisUploader(
      client: MockClient((req) async {
        calls.add(req);
        return req.method == 'GET' ? _manualInfo() : _stored(packet.name);
      }),
    );
    addTearDown(uploader.close);
    await expectLater(
      uploader.send(packet),
      throwsA(isA<DiagnosisUploadError>()),
    );
    expect(calls, isEmpty);
    await saveDiagnosisTarget(repo: _target, token: _testValue);
    await saveDiagnosisTarget(repo: _target, token: '');
    expect(await diagnosisRepoName(), _target);
    expect(await uploader.send(packet), '$_target/${packet.name}');
    expect(calls.first.url.path, '/repos/$_target');
    await expectLater(
      saveDiagnosisTarget(repo: 'altro/progetto', token: ''),
      throwsA(isA<DiagnosisUploadError>()),
    );
    expect(await diagnosisRepoName(), _target);
  });

  test(
    'Niente invio se GitHub non conferma il repository privato e scrivibile',
    () async {
      for (final reply in [
        _json({'private': false, 'full_name': _target}),
        _json({'private': true, 'full_name': 'altro/archivio'}),
        _json({
          'private': true,
          'full_name': _target,
          'permissions': {'push': false},
        }),
        http.Response(
          '',
          302,
          headers: {'location': 'https://example.invalid'},
        ),
        for (final code in [401, 403, 404, 429, 503])
          http.Response('riservato', code),
      ]) {
        final calls = <http.Request>[];
        final uploader = DiagnosisUploader(
          client: MockClient((req) async {
            calls.add(req);
            return reply;
          }),
        );
        await expectLater(
          uploader.send(
            DiagnosisPacket('riservato', DateTime.utc(2026), automatic: false),
          ),
          throwsA(
            isA<DiagnosisUploadError>().having(
              (e) => e.message,
              'nessun dato grezzo',
              isNot(contains('riservato')),
            ),
          ),
        );
        expect(calls.single.method, 'GET');
        expect(calls.single.body, isEmpty);
        uploader.close();
      }
      for (final name in [
        'altro/../repo',
        'altro/..',
        'altro/progetto?x=1',
        'https://example.invalid',
        'a/b/c',
        'a/b#c',
      ]) {
        expect(validDiagnosisRepo(name), isFalse);
      }
    },
  );

  test(
    'Un conflitto conferma solo la stessa busta, senza mai sovrascrivere nulla',
    () async {
      final packet = DiagnosisPacket('tecnico', DateTime.utc(2026));
      for (final matches in [true, false]) {
        final uploader = DiagnosisUploader(
          client: MockClient((req) async {
            if (req.method == 'PUT') return _json({}, 422);
            if (req.url.path.endsWith(packet.name)) {
              expect(req.url.queryParameters['ref'], 'diagnosi');
              return _json({
                'path': packet.path,
                'encoding': 'base64',
                'content': base64Encode(
                  utf8.encode(matches ? packet.uploadText : 'altro'),
                ),
              });
            }
            return _info();
          }),
        );
        if (matches) {
          expect(
            await uploader.send(packet),
            '$publicDiagnosisRepo · diagnosi · ${packet.name}',
          );
        } else {
          await expectLater(
            uploader.send(packet),
            throwsA(isA<DiagnosisUploadError>()),
          );
        }
        uploader.close();
      }
    },
  );
  test(
    'La scheda può ereditare il titolo ma non essere completamente vuota',
    () async {
      const old = "return {name:'Titolo-riservato',link:url,episodes:[]};";
      for (final valid in [true, false]) {
        final code = _script.replaceFirst(
          old,
          valid
              ? "return {link:url, chapters:[{name:'Episodio', url:'/v/1'}]};"
              : 'return {};',
        );
        final parts = await _probe(_source(code), (r) async => _catalog(r));
        final detail = parts.firstWhere((p) => p.step == CheckStep.detail);
        expect(detail.state, valid ? CheckState.ok : CheckState.invalid);
        if (valid) expect(detail.count, 1);
      }
    },
  );

  test(
    '143: la diagnosi conserva il marcatore AJAX ma non i valori personali',
    () async {
      for (final marker in ['XMLHttpRequest', 'valore-riservato']) {
        final code = _script.replaceFirst(
          "'Cookie':'sessione-privata'",
          "'X-Requested-With':'$marker','Cookie':'sessione-privata'",
        );
        final sent = <http.Request>[];
        await _probe(_source(code), (r) async {
          sent.add(r);
          return _catalog(r);
        });
        expect(
          sent.first.headers['x-requested-with'],
          marker == 'XMLHttpRequest' ? marker : null,
        );
        expect(
          sent.any(
            (r) =>
                r.headers.containsKey('cookie') ||
                r.headers.containsKey('authorization'),
          ),
          isFalse,
        );
      }
    },
  );

  test('143: la diagnosi conta la pagina già inclusa e distingue zero da solo titolo', () async {
    const old = "return {name:'Titolo-riservato',link:url,episodes:[]};";
    for (final count in [null, 0, 2]) {
      final payload = {
        'name': 'Scheda',
        'episodes': [
          if (count != null) {'url': '/vecchio'},
        ],
        if (count != null)
          'episodePage': {
            'episodes': [
              for (var i = 0; i < count; i++) {'url': '/nuovo/$i'},
              {'url': ' '},
            ],
            'hasNextPage': false,
          },
      };
      final code = _script.replaceFirst(old, 'return ${jsonEncode(payload)};');
      final parts = await _probe(_source(code), (r) async => _catalog(r));
      final detail = parts.singleWhere((p) => p.step == CheckStep.detail);
      expect(detail.state, count == 0 ? CheckState.empty : CheckState.ok);
      expect(detail.count, count);
      expect(detail.requests, hasLength(1));
    }
  });

  test(
    '146 v2: campione senza episodi ma con altre pagine non è un elenco vuoto',
    () async {
      const old = "return {name:'Titolo-riservato',link:url,episodes:[]};";
      for (final progress in <Map<String, Object>>[
        {'hasNextPage': true},
        {'partial': true},
        {'pagesDone': 2, 'pagesTotal': 7},
      ]) {
        final data = {
          'name': 'Scheda',
          'episodePage': {'episodes': [], ...progress},
        };
        final script = _script.replaceFirst(old, 'return ${jsonEncode(data)};');
        final parts = await _probe(
          _source(script),
          (req) async => _catalog(req),
        );
        final detail = parts.singleWhere((p) => p.step == CheckStep.detail);
        expect(detail.state, CheckState.partialEmpty);
        expect(detail.state.note, isTrue);
        expect(detail.count, 0);
        expect(detail.requests, hasLength(1));
        expect(detail.toJson().containsKey('lettoreProvato'), isFalse);
      }
    },
  );

  test(
    '146 v2: la scheda di Stripchat non equivale alla riproduzione',
    () async {
      const id = 7720431957;
      final site = probeSources[id]!;
      final host = site.hosts.first;
      final script =
          '''
class DefaultExtension extends MProvider {
  get supportsLatest() { return false; }
  async getPopular() {
    await new Client().get('https://$host/');
    return {list: [{name: 'Prova', link: '/Prova'}], hasNextPage: false};
  }
  async getDetail(url) {
    return {name: 'Prova', link: url, chapters: [{name: 'Diretta', url, kind: 'live'}]};
  }
  getFilterList() { return []; }
  async getVideoList() { throw new Error('Riproduzione esclusa'); }
}
''';
      final source = _source(script)
        ..id = id
        ..baseUrl = 'https://$host'
        ..sourceCodeUrl = site.url;
      var calls = 0;
      final network = DiagnosticHttp(
        makeClient: () => MockClient((req) async {
          calls++;
          expect(req.url.host, host);
          return _json({'ok': true});
        }),
      );
      final parts = await SourceProbe(id, network).check(source);
      final detail = parts.singleWhere((p) => p.step == CheckStep.detail);
      expect(calls, 1);
      expect(detail.state, CheckState.ok);
      expect(detail.count, 1);
      expect(detail.brief, contains('diretta non provata'));
      expect(detail.toJson()['lettoreProvato'], isFalse);
    },
  );

  test('Un forum che segue il rinvio da JavaScript riceve solo la destinazione locale ammessa', () async {
    final script = _script.replaceFirst('const browser = new Client();', '''const first = await new Client({followRedirects:false}).get('https://livecamrips.to/nuovi');
      if (first.statusCode !== 303 || first.headers.location !== '/models') throw new Error('Destinazione mancante');
      const browser = new Client();''');
    final result = await _probe(_source(script), (r) async {
      if (r.url.path == '/nuovi') {
        return http.Response('', 303, headers: {'location': '/models'});
      }
      return _catalog(r);
    });
    expect(result.first.state, CheckState.ok);
    expect(result.first.requests.map((e) => e.status), [303, 200]);
    expect(jsonEncode(result), isNot(contains('/models')));
    final refused = await _probe(
      _source(script),
      (r) async => http.Response(
        '',
        303,
        headers: {'location': '/login/?token=riservato'},
      ),
    );
    expect(refused.first.state, CheckState.login);
    expect(refused.first.requests.length, 1);
    expect(jsonEncode(refused), isNot(contains('riservato')));
  });

  test('Nessun tentativo dopo accesso richiesto con HTTP 200, e il rifiuto non passa per un errore JS', () async {
    var calls = 0;
    final login = await _probe(
      _source(
        _script.replaceFirst(
          'const node =',
          "throw new Error('NOT_LOGGED_IN'); const node =",
        ),
      ),
      (r) async {
        calls++;
        return _catalog(r);
      },
    );
    expect(calls, 1);
    expect(login.first.state, CheckState.login);
    calls = 0;
    final blocked = await _probe(
      _source(
        _script.replaceFirst(
          'const node =',
          "await browser.post('https://livecamrips.to/player',{},''); throw new Error('test'); const node =",
        ),
      ),
      (r) async {
        calls++;
        return _catalog(r);
      },
    );
    expect(blocked.first.state, CheckState.restricted);
    expect(blocked.first.excluded, 1);
    expect(calls, 2);
  });

  test('Una sorgente guasta o non riconosciuta non impedisce l’invio dei risultati delle altre', () async {
    final sources = [
      _source()..sourceCodeUrl = 'https://example.invalid/fuori.js',
      _source()
        ..id = 7719283641
        ..sourceCodeUrl = probeSources[7719283641]!.url
        ..sourceCode = 'class Invalida {',
      _source()
        ..id = 9284011657
        ..isActive = false,
    ];
    var sent = 0;
    final task = FullDiagnosis(
      installed: () => sources,
      network: DiagnosticHttp(
        makeClient: () => MockClient((r) async => _feed(r)),
      ),
      uploader: () => DiagnosisUploader(
        client: MockClient((req) async {
          if (req.method == 'GET') return _info();
          sent++;
          return _stored('rapporti/${req.url.pathSegments.last}');
        }),
      ),
    );
    addTearDown(task.dispose);
    await task.run();
    expect(sent, 1);
    expect(task.results.skip(4).map((r) => r.principal.state), [
      CheckState.unsupported,
      CheckState.script,
      CheckState.disabled,
    ]);
    expect(task.packet!.content, isNot(contains('Invalida')));
  });
  test(
    '144: le due letture in più sono riservate a Recenti di Stripchat',
    () async {
      const stripchat = 7720431957;
      Future<CheckPart> misura(int id, int richieste, int previste) async {
        final sito = probeSources[id]!;
        final host = sito.hosts.first;
        final codice =
            '''
        class DefaultExtension extends MProvider {
          get supportsLatest() { return true; }
          async getPopular() {
            const client = new Client();
            await client.get('https://$host/');
            await client.get('https://$host/');
            return {list:[{name:'Prova',link:'/esempio'}],hasNextPage:false};
          }
          async getDetail(url) { return {name:'Prova',link:url,episodes:[]}; }
          async getLatestUpdates() {
            const client = new Client();
            for (let i = 0; i < $richieste; i++) {
              await client.get('https://$host/');
            }
            return {list:[{name:'Prova',link:'/esempio'}],hasNextPage:false};
          }
          getFilterList() { return []; }
        }
      ''';
        final source = _source(codice)
          ..id = id
          ..baseUrl = 'https://$host'
          ..sourceCodeUrl = sito.url;
        var letture = 0;
        final rete = DiagnosticHttp(
          makeClient: () => MockClient((req) async {
            letture++;
            expect(req.url.host, host);
            expect(req.headers, isNot(contains('cookie')));
            expect(req.headers, isNot(contains('authorization')));
            return _json({'ok': true});
          }),
        );
        final esiti = await SourceProbe(id, rete).check(source);
        expect(letture, previste);
        return esiti.singleWhere((parte) => parte.step == CheckStep.latest);
      }

      expect((await misura(stripchat, 6, 8)).state, CheckState.ok);
      expect((await misura(stripchat, 7, 8)).state, CheckState.budget);
      expect((await misura(_id, 6, 6)).state, CheckState.budget);
    },
  );

  test('Home HTTP 200 e verifica solo su Popolari: fasi separate, nessun tentativo dopo il blocco', () async {
    final paths = <String>[];
    final network = DiagnosticHttp(
      makeClient: () => MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/') {
          expect(request.headers['user-agent'], 'Agente-di-prova');
          expect(request.headers.containsKey('cookie'), isFalse);
          expect(request.headers.containsKey('referer'), isFalse);
          return _catalog(request);
        }
        return http.Response(
          '<html>...</html>',
          403,
          headers: {'cf-mitigated': 'challenge'},
        );
      }),
    );
    final parts = await SourceProbe(
      _id,
      network,
    ).check(_source(), compareHome: true);
    expect(paths, ['/', '/models']);
    expect(parts.first.step, CheckStep.home);
    expect(parts.first.state, CheckState.ok);
    expect(parts.first.requests.single.role, RequestRole.home);
    expect(parts[1].step, CheckStep.popular);
    expect(parts[1].state, CheckState.challenge);
    expect(parts[1].requests.single.role, RequestRole.page);
    expect(parts.skip(2).every((p) => p.state == CheckState.skipped), isTrue);
    expect(
      RequestRole.classify(Uri.https('api.iwara.tv', '/catalogo')),
      RequestRole.api,
    );
    expect(
      RequestRole.classify(Uri.https('example.org', '/api/prova')),
      RequestRole.api,
    );
    expect(jsonEncode(parts), isNot(contains('/models')));
  });

  test('Se la home limita le richieste, le fasi successive non sono dichiarate provate', () async {
    var calls = 0;
    final network = DiagnosticHttp(
      makeClient: () => MockClient((request) async {
        calls++;
        return http.Response('attendere', 429);
      }),
    );
    final parts = await SourceProbe(
      _id,
      network,
    ).check(_source(), compareHome: true);
    expect(calls, 1);
    expect(parts.first.state, CheckState.limited);
    expect(parts.skip(1).every((p) => p.state == CheckState.skipped), isTrue);
  });

  test('146: la diagnosi si presenta come l’app, anche se la fonte non si dichiara', () async {
    final senzaIntestazioni = _script.replaceFirst(
      RegExp(r'  getHeaders\(\).*\n'),
      '',
    );
    expect(senzaIntestazioni, isNot(contains('Agente-di-prova')));
    for (final (js, agenteHome) in [
      (_script, 'Agente-di-prova'),
      (senzaIntestazioni, defaultUserAgent),
    ]) {
      final agenti = <String?>[];
      final network = DiagnosticHttp(
        // Come i siti reali: 403 a chi non si dichiara.
        makeClient: () => MockClient((request) async {
          final agente = request.headers['user-agent'];
          agenti.add(agente);
          if (agente != null && agente.isNotEmpty) return _catalog(request);
          return http.Response(
            '<html>...</html>',
            403,
            headers: {'cf-mitigated': 'challenge'},
          );
        }),
      );
      final parts = await SourceProbe(
        _id,
        network,
      ).check(_source(js), compareHome: true);
      expect(parts.take(2).map((p) => p.step), [
        CheckStep.home,
        CheckStep.popular,
      ]);
      expect(parts.every((p) => p.state == CheckState.ok), isTrue);
      expect(agenti.first, agenteHome);
      // Le letture della fonte di prova non indicano alcuna identità.
      expect(agenti.skip(1).toSet(), {defaultUserAgent});
    }
  });

  test(
    'Dopo un 503 di GitHub riprova da solo e conferma solo la creazione',
    () async {
      var metadata = 0;
      final submissions = <http.Request>[];
      final task = FullDiagnosis(
        installed: () => [],
        network: DiagnosticHttp(
          makeClient: () => MockClient((req) async => _feed(req)),
        ),
        uploader: () => DiagnosisUploader(
          client: MockClient((req) async {
            if (req.method == 'GET') {
              metadata++;
              return _info();
            }
            submissions.add(req);
            if (submissions.length == 1) return http.Response('', 503);
            return _stored('rapporti/${req.url.pathSegments.last}');
          }),
        ),
      );
      addTearDown(task.dispose);
      await task.run();
      expect(
        task.sentTo,
        '$publicDiagnosisRepo · diagnosi · ${task.packet!.name}',
      );
      expect(task.deliveryError, isNull);
      expect(metadata, 2);
      expect(submissions.length, 2);
      expect(submissions[0].url, submissions[1].url);
      expect(submissions[0].body, submissions[1].body);
    },
  );

  test('Un repository non autorizzato non riceve dati né nuovi tentativi in automatico', () async {
    final methods = <String>[];
    final task = FullDiagnosis(
      installed: () => [],
      network: DiagnosticHttp(
        makeClient: () => MockClient((req) async => _feed(req)),
      ),
      uploader: () => DiagnosisUploader(
        client: MockClient((req) async {
          methods.add(req.method);
          return http.Response('dettaglio privato', 403);
        }),
      ),
    );
    addTearDown(task.dispose);
    await task.run();
    expect(methods, ['GET']);
    expect(task.sentTo, isNull);
    expect(task.deliveryError?.configure, isTrue);
    expect(task.deliveryError?.message, isNot(contains('dettaglio privato')));
  });
  test('La busta pubblica usa JWE con casualità per rapporto e nessun dato nella testata', () {
    const report =
        '{"schema":1,"risultati":[{"messaggio":"dati locali con accenti è"}]}';
    final clock = DateTime.utc(2026, 12, 31);
    final first = DiagnosisPacket(report, clock);
    final second = DiagnosisPacket(report, clock);
    final wire = first.uploadText;
    expect(wire, isNot(contains('dati locali')));
    expect(first.uploadText, wire);
    expect(second.uploadText, isNot(wire));
    expect(first.path, startsWith('rapporti/diagnosi-'));
    expect(first.path, endsWith('.jwe'));
    final fields = wire
        .split('.')
        .map((e) => base64Url.decode(base64Url.normalize(e)))
        .toList();
    expect(fields, hasLength(5));
    expect(jsonDecode(utf8.decode(fields.first)), {
      'alg': 'RSA-OAEP-256',
      'enc': 'A256GCM',
      'kid': diagnosisKeyId,
      'cty': 'application/json',
    });
    expect(fields[1].length, 384);
    expect(fields[2].length, 12);
    expect(fields[3].length, utf8.encode(report).length);
    expect(fields[4].length, 16);
  });

  test('Un altro repository o un ramo predefinito non ricevono mai dati automatici', () async {
    for (final override in [
      {'full_name': 'altro/mangayomi-adam'},
      {'id': 1516764972},
      {'private': true},
      {'visibility': 'internal'},
      {'archived': true},
      {'default_branch': 'diagnosi'},
      {
        'permissions': {'push': false},
      },
    ]) {
      final methods = <String>[];
      final uploader = DiagnosisUploader(
        client: MockClient((req) async {
          methods.add(req.method);
          return _json({..._publicMetadata, ...override});
        }),
      );
      await expectLater(
        uploader.send(DiagnosisPacket('dati', DateTime.utc(2026))),
        throwsA(isA<DiagnosisUploadError>()),
      );
      expect(methods, ['GET']);
      uploader.close();
    }
  });

  test('Il vecchio token non viene associato al repository pubblico; il registro manuale non viene pubblicato', () async {
    FlutterSecureStorage.setMockInitialValues({
      diagnosisRepoKey: publicDiagnosisRepo,
      diagnosisTokenKey: 'solo-privato',
    });
    final requests = <http.Request>[];
    final uploader = DiagnosisUploader(
      client: MockClient((req) async {
        requests.add(req);
        if (req.method == 'GET') return _info();
        return _stored('rapporti/${req.url.pathSegments.last}');
      }),
    );
    addTearDown(uploader.close);
    final packet = DiagnosisPacket('tecnico', DateTime.utc(2026));
    await expectLater(
      uploader.send(packet),
      throwsA(isA<DiagnosisUploadError>()),
    );
    expect(requests, isEmpty);
    await expectLater(
      savePublicDiagnosisToken(' '),
      throwsA(isA<DiagnosisUploadError>()),
    );
    await savePublicDiagnosisToken(_testValue);
    expect(await uploader.send(packet), contains('diagnosi'));
    expect(requests.map((req) => req.method), ['GET', 'PUT']);
    expect(
      requests.every((r) => r.headers['authorization'] == 'Bearer $_testValue'),
      isTrue,
    );
    requests.clear();
    final manual = DiagnosisPacket(
      'contenuto manuale',
      DateTime.utc(2026),
      automatic: false,
    );
    await expectLater(
      uploader.send(manual),
      throwsA(isA<DiagnosisUploadError>()),
    );
    expect(requests.single.method, 'GET');
    expect(requests.single.body, isEmpty);
  });
}

/// La prova su rete pubblica non consulta il portachiavi e non carica nulla.
class _LocalOnly extends DiagnosisUploader {
  @override
  Future<String> send(DiagnosisPacket packet) async =>
      throw const DiagnosisUploadError('Invio escluso dal collaudo.');
}
