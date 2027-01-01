import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/http.dart' show BaseResponse;

const threadPath = '/threads/prova.7799/';
const threadFixture = r'''
let fixtureCalls = 0;
SharedPreferences.prototype.get = function () { return "newest"; };
Client.prototype.get = async function (url) {
    if (url !== FORUM + "/threads/prova.7799/") throw new Error("Risorsa non prevista nella prova");
    fixtureCalls++;
    return { statusCode: 200, headers: {}, body: "<html data-template=\"thread_view\" data-logged-in=\"false\" data-content-key=\"thread-7799\">\n<body><h1 class=\"p-title-value\">Prova locale</h1>\n<article class=\"message--post\" id=\"js-post-901\"><article class=\"message-body\"><div class=\"bbWrapper\">\n<a href=\"https://media.example.org/guarda\"><video controls><source src=\"https://media.example.org/show/primo.mp4\" type=\"video/mp4\"></video></a>\n<a href=\"https://media.example.org/show/secondo.mp4#t=1.5\">Collegamento</a>\n<a href=\"https://media.example.org/notizie\">Sito</a>\n<a href=\"/goto/link-confirmation/\">https://media.example.org/non_confermato.mp4</a>\n<a href=\"https://media.example.org/gallery\"><video src=\"https://altro.example.org/cross.mp4\"></video></a>\n<a href=\"https://media.example.org/privato.mp4?session=nonvalida\">Solo link</a>\n<div hidden><a href=\"https://media.example.org/nascosto.mp4\">Nascosto</a></div>\n<blockquote class=\"bbCodeBlock--quote\"><a href=\"https://media.example.org/citazione.mp4\">Citazione</a></blockquote>\n</div></article></article></body></html>" };
};
Client.prototype.post = async function () { throw new Error("Invio escluso dalla prova"); };
''';
const bunkrPath = '/threads/prova.7801/';
const bunkrFixture = r'''
let fixtureCalls = 0;
SharedPreferences.prototype.get = function () { return "newest"; };
Client.prototype.get = async function (url) {
    if (url !== FORUM + "/threads/prova.7801/") throw new Error("Risorsa non prevista nella prova");
    fixtureCalls++;
    return { statusCode: 200, headers: {}, body: "<html data-template=\"thread_view\" data-logged-in=\"false\" data-content-key=\"thread-7801\">\n<body><h1 class=\"p-title-value\">Prova locale</h1>\n<article class=\"message--post\" id=\"js-post-901\"><article class=\"message-body\"><div class=\"bbWrapper\">\n<div class=\"bbCodeBlock--unfurl\">\n<a href=\"https://bunkr.cr/\">Bunkr</a>\n<a href=\"https://www.bunkr.cr/v/ProvaVideo\">Collegamento</a>\n</div>\n<a href=\"https://www.bunkr.cr/f/ProvaVideo/\">Replica</a>\n<a href=\"https://www.bunkr.cr:443/a/ProvaAlbum\">Raccolta</a>\n<a href=\"https://www.bunkr.cr/f/Archivio.zip\">Archivio</a>\n<a href=\"https://www.bunkr.cr/i/Immagine\">Foto</a>\n<a href=\"https://www.bunkr.cr/f/Foto\">Esempio.jpg</a>\n<a href=\"https://www.bunkr.cr.example.org/f/NonValido\">Bunkr</a>\n<a href=\"https://www.bunkr.cr:8443/v/NonValido\">Porta diversa</a>\n<a href=\"https://www.bunkr.cr/f/NonValido?session=demo\">Pagina</a>\n<a href=\"/goto/link-confirmation/\">https://bunkr.cr/f/DaConfermare</a>\n<div hidden><a href=\"https://bunkr.cr/f/NonVisibile\">Non visibile</a></div>\n</div></article></article></body></html>" };
};
Client.prototype.post = async function () { throw new Error("Invio escluso dalla prova"); };
''';
const stripFixture = r'''
let fixtureCalls = 0;
const room = { username: "Prova", id: 12345, status: "public", isLive: true, isOnline: true };
const master = "https://media.example.org/demo/main.m3u8";
const track = "https://media.example.org/demo/live/media.m3u8";
DefaultExtension.prototype.model = async function () { return room; };
DefaultExtension.prototype.recentCard = function () { return room; };
DefaultExtension.prototype.publicStream = async function () { return { url: master }; };
Client.prototype.get = async function (url) {
    fixtureCalls++;
    if (url === master) {
        return { statusCode: 200, body: "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=100000,RESOLUTION=640x360\nlive/media.m3u8" };
    }
    if (url === track) {
        return { statusCode: 200, body: "#EXTM3U\n#EXT-X-TARGETDURATION:5\n#EXTINF:5.0,\npart001.ts" };
    }
    throw new Error("Risorsa non prevista nella prova");
};
Client.prototype.post = async function () { throw new Error("Invio escluso dalla prova"); };
''';
const expectedVideos = <String>{
  'https://media.example.org/show/primo.mp4',
  'https://media.example.org/show/secondo.mp4',
};

// Codice di rilevamento della versione originale, con il solo nome distinto.
bool original97(BaseResponse response) {
  // `server: cloudflare` only means Cloudflare proxied the response. The
  // origin can still return its own ordinary 403 or 503. Cloudflare documents
  // `cf-mitigated: challenge` as the authoritative Challenge Page signal.
  for (final entry in response.headers.entries) {
    if (entry.key.trim().toLowerCase() == 'cf-mitigated') {
      return entry.value.trim().toLowerCase() == 'challenge';
    }
  }
  return false;
}

void verify(bool ok, String check) {
  if (!ok) throw StateError(check);
}

Map<String, Object> compareHttp(bool Function(BaseResponse) current) {
  final samples = <http.Response>[
    http.Response('Accesso negato', 403, headers: {'server': 'cloudflare'}),
    http.Response('<title>Un attimo...</title>', 503),
    http.Response('Verifica', 403, headers: {'cf-mitigated': 'challenge'}),
    http.Response('Verifica', 200, headers: {'Cf-Mitigated': ' Challenge '}),
    http.Response('{"elenco":[]}', 200),
  ];
  const wanted = [false, false, true, true, false];
  for (var i = 0; i < samples.length; i++) {
    verify(original97(samples[i]) == wanted[i], 'Riconoscimento 0.9.97: $i');
    verify(current(samples[i]) == wanted[i], 'Riconoscimento 145: $i');
  }
  return {'httpEquivalenti': samples.length};
}

Future<void> runChecks(
  Future<void> Function(Map<String, Object>) checks,
) async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: Text('Mangayomi 146 v2 · Collaudo locale iOS')),
    ),
  );
  final summary = <String, Object>{
    'collaudo': '146 v2',
    'ios': Platform.isIOS,
    'sistema': Platform.operatingSystemVersion,
  };
  final folder = Directory.systemTemp;
  try {
    verify(Platform.isIOS, 'Non è iOS');
    await checks(summary).timeout(const Duration(seconds: 95));
    summary['ok'] = true;
  } catch (error, stack) {
    summary['ok'] = false;
    summary['errore'] = error
        .toString()
        .split('\n')
        .first
        .substring(0, error.toString().split('\n').first.length.clamp(0, 240));
    summary['punto'] = stack.toString().split('\n').take(4).join(' ');
  }
  final draft = File('${folder.path}/ios145.tmp');
  await draft.writeAsString(jsonEncode(summary), flush: true);
  await draft.rename('${folder.path}/ios145.json');
}
