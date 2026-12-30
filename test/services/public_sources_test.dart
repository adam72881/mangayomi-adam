import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/extension_cache.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/user_verification.dart';

// Controllo esplicito, fuori dalla compilazione. Niente accesso a preferenze
// dell'utente, login, cookie, file multimediali, browser o dati nei log.
const _repo = String.fromEnvironment('SOURCES_DIR');
const _live = bool.fromEnvironment('CHECK_PUBLIC_LISTS');
const _only = String.fromEnvironment('ONLY_SOURCES');
const _adapter = r'''
const localValues = new Map();
SharedPreferences.prototype.get = function(k) { return localValues.get(k); };
SharedPreferences.prototype.getString = function(k, fallback) { return localValues.get(k) || fallback; };
SharedPreferences.prototype.setString = function(k, v) { localValues.set(k, v); };
Client.prototype.get = async function(url) {
    const reply = await sendMessage('public_page_test', JSON.stringify([String(url)]));
    return JSON.parse(reply);
};
async function disabled() { return {statusCode:0,headers:{},body:''}; }
for (const name of ['head','post','put','delete','patch','getBytes','postForm','postRaw','postJson']) {
    Client.prototype[name] = disabled;
}
Client.prototype.post = async function(url,headers,body) {
  // Solo l'elenco e il profilo pubblico, mai un accesso o una riproduzione.
  if (url !== 'https://api.pandalive.co.kr/v1/live' && url !== 'https://api.pandalive.co.kr/v1/member/bj') return disabled();
  const reply = await sendMessage('public_page_test', JSON.stringify([url,String(body)]));
  return JSON.parse(reply);
};
''';

class _Catalogo {
  final String key;
  final List<String> steps = [];
  int calls = 0;
  bool stopped = false;
  _Catalogo(this.key);

  static const domains = {
    'www.animeworld.ac',
    'www.animesaturn.net',
    'www.hentaisaturn.tv',
    'www.hentaiworld.me',
    'hypnotube.com',
    'pmvhaven.com',
    'chaturbate.com',
    'stripchat.com',
    'go.stripchat.com',
    'ita.stripchat.com',
    'bongacams.com',
    'www.pandalive.co.kr',
    'api.pandalive.co.kr',
    'jav.guru',
    'bunkrsearch.com',
    'www.iwara.tv',
    'api.iwara.tv',
    'rule34tv.com',
    'rule34video.com',
    'noodlemagazine.com',
    'www.pervertium.com',
    'simpcity.cr',
    'forums.socialmediagirls.com',
    'livecamrips.to',
    'koreanpornmovie.com',
    'kbjclub.club',
    'tubeasiancams.com',
    'xchina.co',
  };

  Future<String> page(dynamic args) async {
    final url = Uri.tryParse(args[0] as String);
    if (!_live) {
      calls++;
      return jsonEncode({
        'body': 'Accesso negato',
        'statusCode': 403,
        'headers': {'server': 'cloudflare'},
      });
    }
    if (stopped ||
        url == null ||
        !domains.contains(url.host) ||
        url.scheme != 'https' ||
        url.userInfo.isNotEmpty ||
        url.port != 443 ||
        RegExp(
          r'\.(?:png|gif|jpg|webp|m3u8|ts|mp4|m4s|zip|torrent)$|/(?:login|captcha|auth|logout|token)\b',
          caseSensitive: false,
        ).hasMatch(url.path) ||
        url.queryParameters.keys.any(
          (k) => RegExp(
            'token|password|secret|auth|session|sign|cookie|api.?key',
            caseSensitive: false,
          ).hasMatch(k),
        ) ||
        calls >= 5) {
      if (steps.length < 10) steps.add('esclusa');
      return jsonEncode({'statusCode': 0, 'body': '', 'headers': {}});
    }
    calls++;
    if (calls > 1) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent =
          'Mangayomi/0.9.98 (+https://github.com/adam72881/mangayomi-adam)';
    try {
      final form = args.length == 2 ? args[1] as String : null;
      if (form != null) {
        final listing = url.path == '/v1/live';
        final allowed = listing
            ? const {
                'orderBy',
                'onlyNewBj',
                'onlyRealTimeYN',
                'limit',
                'offset',
              }
            : const {'userId'};
        if (key != 'pandatv' ||
            url.host != 'api.pandalive.co.kr' ||
            (!listing && url.path != '/v1/member/bj') ||
            form.length > 250 ||
            !Uri.splitQueryString(form).keys.every(allowed.contains)) {
          throw const FormatException();
        }
      }
      final request = form == null
          ? await client.getUrl(url)
          : await client.postUrl(url);
      request.followRedirects = false;
      request.headers.set('Accept', 'application/json,text/html');
      if (form != null) {
        request.headers.set(
          'Content-Type',
          'application/x-www-form-urlencoded',
        );
        request.add(utf8.encode(form));
      }
      final response = await request.close().timeout(
        const Duration(seconds: 14),
      );
      final code = response.statusCode;
      final mime = response.headers.contentType?.mimeType ?? '';
      final meta = <String, String>{
        'content-type': mime,
        for (final key in ['cf-mitigated', 'server'])
          if (response.headers[key] != null)
            key: response.headers[key]!.join(','),
      };
      final bytes = <int>[];
      if (mime.startsWith('text/') || mime.endsWith('json')) {
        await for (final chunk in response.timeout(
          const Duration(seconds: 12),
        )) {
          if (bytes.length + chunk.length > 3200000) {
            throw const FormatException();
          }
          bytes.addAll(chunk);
        }
      }
      if ([301, 302, 303, 307, 308].contains(code)) {
        final relative = response.headers.value('location');
        if (relative != null) {
          final next = url.resolve(relative);
          if (next.origin == url.origin && url != next) {
            return await page([next.toString()]);
          }
        }
      }
      final body = utf8.decode(bytes, allowMalformed: true);
      final check = isCloudflare(
        http.Response.bytes(bytes, code, headers: meta),
      );
      steps.add('${url.host}:$code${check ? ':controllo' : ''}');
      stopped = check || [401, 403, 429, 451].contains(code);
      return jsonEncode({'statusCode': code, 'headers': meta, 'body': body});
    } catch (err) {
      steps.add('${url.host}:${err.runtimeType}');
      return jsonEncode({'statusCode': 0, 'body': '', 'headers': {}});
    } finally {
      client.close(force: true);
    }
  }
}

void main() {
  if (_repo.isEmpty) return;
  final rows =
      jsonDecode(File('$_repo/anime_index.json').readAsStringSync()) as List;
  for (final row in rows) {
    final source = Source.fromJson(row);
    final file = Uri.parse(source.sourceCodeUrl!).pathSegments.last;
    if (!RegExp(r'^[a-zA-Z0-9]+\.js$').hasMatch(file)) {
      throw const FormatException();
    }
    final key = file.split('.').first;
    if (_only.isNotEmpty && !_only.split(',').contains(key)) continue;
    test('Elenco e dettaglio: $key', () async {
      extensionCache.clear(source.id!);
      final probe = _Catalogo(key);
      source.sourceCode =
          '${File('$_repo/src/$file').readAsStringSync()}\n$_adapter';
      JsExtensionService open() {
        final service = JsExtensionService(source);
        service.supportsLatest;
        service.runtime.onMessage('public_page_test', probe.page);
        addTearDown(service.dispose);
        return service;
      }

      var phase = 'elenco';
      String outcome = 'non disponibile';
      try {
        final list = await open().getPopular(1);
        if (list.list.isEmpty) {
          outcome = 'vuoto';
        } else {
          phase = 'scheda (${list.list.length})';
          final link = list.list.first.link;
          expect(link?.isNotEmpty, isTrue);
          final info = await open().getDetail(link!);
          outcome = (info.name ?? '').isNotEmpty ? 'letta' : 'senza titolo';
          if ((info.chapters ?? []).isNotEmpty) {
            outcome += ' · ${info.chapters!.length} righe';
          }
        }
      } on Object catch (e, stack) {
        if (e is Error) {
          final frame = RegExp(r'package:mangayomi/[a-z_/.]+dart:\d+')
              .firstMatch(stack.toString())
              ?.group(0);
          stdout.writeln(
            'CATALOGO $key · $phase · ${e.runtimeType} · $frame · ${probe.steps.join(",")}',
          );
          rethrow;
        }
        final msg = e.toString().toLowerCase();
        if (!_live) expect(needsUserVerification(e), isFalse, reason: key);
        outcome = needsUserVerification(e)
            ? 'verifica'
            : msg.contains('accedi') || msg.contains('login')
            ? 'accesso'
            : msg.contains('operazione esclusa')
            ? 'esclusa'
            : msg.contains('timeout')
            ? 'attesa'
            : 'errore';
      }
      if (_live) {
        // Solo stato, nessun titolo né indirizzo del contenuto.
        stdout.writeln(
          'CATALOGO $key · $phase · $outcome · ${probe.steps.join(",")}',
        );
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
