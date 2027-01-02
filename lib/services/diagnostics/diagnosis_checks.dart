import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/rhttp/rhttp.dart' as rust;

/// Solo le origini dei cataloghi pubblici dell'indice distribuito con l'app.
/// Un'estensione di un altro archivio non viene eseguita per la diagnosi.
class ProbeSource {
  const ProbeSource(this.name, this.slug, this.hosts);
  final String name;
  final String slug;
  final Set<String> hosts;
  String get url =>
      'https://raw.githubusercontent.com/adam72881/mangayomi-anime-extensions/main/src/$slug.js';
}

const probeSources = <int, ProbeSource>{
  9284011653: ProbeSource('LiveCamRips', 'livecamrips', {'livecamrips.to'}),
  7719283641: ProbeSource('Iwara', 'iwara', {'www.iwara.tv', 'api.iwara.tv'}),
  9284011657: ProbeSource('XChina', 'xchina', {'xchina.co'}),
  7720431957: ProbeSource('Stripchat', 'stripchat', {
    'stripchat.com',
    'go.stripchat.com',
    'ita.stripchat.com',
  }),
  7720431958: ProbeSource('BongaCams', 'bongacams', {'bongacams.com'}),
  9284011652: ProbeSource('SimpCity', 'simpcity', {'simpcity.cr'}),
  9284011658: ProbeSource('SocialMediaGirls', 'socialmediagirls', {
    'forums.socialmediagirls.com',
  }),
  4410982261: ProbeSource('Gofile', 'gofile', {'gofile.io', 'bunkrsearch.com'}),
  7311902045: ProbeSource('AnimeWorld', 'animeworld', {'www.animeworld.ac'}),
  6402811590: ProbeSource('AnimeSaturn', 'animesaturn', {
    'www.animesaturn.net',
  }),
  6402811591: ProbeSource('HentaiSaturn', 'hentaisaturn', {
    'www.hentaisaturn.tv',
  }),
  7311902046: ProbeSource('HentaiWorld', 'hentaiworld', {'www.hentaiworld.me'}),
  8421007731: ProbeSource('HypnoTube', 'hypnotube', {'hypnotube.com'}),
  5566102384: ProbeSource('PMVHaven', 'pmvhaven', {'pmvhaven.com'}),
  9038114527: ProbeSource('Link universale', 'linkuniversale', {
    'adam72881.github.io',
  }),
  7720431956: ProbeSource('Chaturbate', 'chaturbate', {'chaturbate.com'}),
  9021847365: ProbeSource('PandaTV', 'pandatv', {
    'www.pandalive.co.kr',
    'api.pandalive.co.kr',
  }),
  8841203391: ProbeSource('JAV Guru', 'javguru', {'jav.guru'}),
  6734102891: ProbeSource('Rule34TV', 'rule34tv', {'rule34tv.com'}),
  6734102892: ProbeSource('Rule34Video', 'rule34video', {'rule34video.com'}),
  9031841650: ProbeSource('NoodleMagazine', 'noodlemagazine', {
    'noodlemagazine.com',
  }),
  9284011651: ProbeSource('Pervertium', 'pervertium', {'www.pervertium.com'}),
  9284011654: ProbeSource('Asian', 'asian', {
    'koreanpornmovie.com',
    'kbjclub.club',
    'tubeasiancams.com',
    'korz.one',
    'sfktv66.com',
  }),
};

enum CheckStep {
  device('Motore JavaScript'),
  app('Aggiornamenti iPhone'),
  catalogue('Indice delle estensioni'),
  installed('Estensioni installate'),
  source('Avvio'),
  home('Pagina iniziale (solo HTTP)'),
  popular('Popolari'),
  detail('Scheda'),
  latest('Recenti'),
  filters('Filtri');

  const CheckStep(this.label);
  final String label;
}

enum CheckState {
  ok('OK'),
  empty('Elenco vuoto'),
  partialEmpty('Nessun episodio nelle pagine esaminate, elenco parziale'),
  login('Accesso richiesto'),
  age('Verifica dell’età richiesta'),
  challenge('Verifica Cloudflare indicata dal server'),
  interstitial('Pagina di verifica rilevata'),
  sourceCheck('Verifica segnalata solo dall’estensione'),
  denied('Accesso negato, nessuna verifica rilevata'),
  limited('Troppe richieste'),
  offline('Rete non disponibile'),
  dns('Nome del sito non risolto'),
  tls('Connessione sicura non riuscita'),
  timeout('Tempo scaduto'),
  network('Connessione non riuscita'),
  redirect('Reindirizzamento non seguito'),
  missing('Pagina non trovata'),
  server('Errore del server'),
  httpError('Errore HTTP'),
  tooLarge('Risposta oltre il limite del test'),
  invalid('Risposta non interpretabile'),
  script('Errore dell’estensione'),
  runtime('Motore non disponibile'),
  unavailable('Dati locali non disponibili'),
  skipped('Controllo non eseguito'),
  budget('Raggiunto il limite del test'),
  manual('Richiede un link personale'),
  restricted('Richiesta esclusa dal test pubblico'),
  disabled('Estensione disattivata'),
  noCode('Codice non installato'),
  unsupported('Origine non riconosciuta');

  const CheckState(this.label);
  final String label;
  bool get note => const {
    partialEmpty,
    skipped,
    budget,
    manual,
    restricted,
    disabled,
    unsupported,
  }.contains(this);
  bool get stopsRequests => const {
    challenge,
    interstitial,
    denied,
    limited,
    login,
    age,
    network,
    dns,
    tls,
    offline,
    timeout,
    tooLarge,
    server,
  }.contains(this);
}

String? publicVersion(Object? value) {
  if (value is! String ||
      !RegExp(r'^\d{1,5}(?:\.\d{1,5}){1,3}$').hasMatch(value)) {
    return null;
  }
  return value;
}

/// Il ruolo è utile anche quando l'API è sullo stesso host. Non conservare
/// il percorso: spesso contiene titoli, identificativi o riferimenti privati.
enum RequestRole {
  home('Home'),
  page('Pagina'),
  api('API'),
  feed('Indice');

  const RequestRole(this.label);
  final String label;

  static RequestRole classify(Uri uri) {
    if (uri.host == 'raw.githubusercontent.com') return feed;
    if (uri.host.startsWith('api.') ||
        uri.host == 'go.stripchat.com' ||
        uri.path.startsWith('/api/') ||
        uri.path.startsWith('/ajax/')) {
      return api;
    }
    if ((uri.path.isEmpty || uri.path == '/') && !uri.hasQuery) return home;
    return page;
  }
}

/// In uscita solo campi tecnici. Niente URL, corpi, testo di eccezioni,
/// intestazioni, dati JS, valori dei filtri o identificativi del telefono.
class RequestFact {
  const RequestFact(
    this.host,
    this.state,
    this.ms, {
    this.status,
    this.format,
    this.rust = false,
    this.role = RequestRole.page,
  });
  final String host;
  final CheckState state;
  final int ms;
  final int? status;
  final String? format;
  final bool rust;
  final RequestRole role;

  Map<String, Object> toJson() => {
    'host': host,
    'tipo': role.label,
    'client': rust ? 'rhttp' : 'Dart',
    'http': ?status,
    'formato': ?format,
    'esito': state.label,
    'ms': ms,
  };
}

class CheckPart {
  const CheckPart(
    this.step,
    this.state, {
    this.count,
    this.line,
    this.ms,
    this.requests = const [],
    this.excluded = 0,
    this.liveCardOnly = false,
  });
  final CheckStep step;
  final CheckState state;
  final int? count;
  final int? line;
  final int? ms;
  final List<RequestFact> requests;
  final int excluded;
  final bool liveCardOnly;

  String get brief {
    final httpCodes = requests
        .map((r) => r.status)
        .whereType<int>()
        .join(' → ');
    return [
      '${step.label}: ${state.label}',
      if (count != null) step == CheckStep.app ? 'build $count' : '$count',
      if (httpCodes.isNotEmpty) 'HTTP $httpCodes',
      if (state == CheckState.ok &&
          step == CheckStep.detail &&
          requests.isEmpty)
        'dati già disponibili',
      if (liveCardOnly) 'diretta non provata',
    ].join(' · ');
  }

  Map<String, Object> toJson() => {
    'fase': step.label,
    'esito': state.label,
    if (step == CheckStep.app)
      'buildDisponibile': ?count
    else
      'elementi': ?count,
    'rigaJS': ?line,
    'ms': ?ms,
    if (excluded > 0) 'escluse': excluded,
    if (liveCardOnly) 'lettoreProvato': false,
    if (requests.isNotEmpty) 'richieste': requests,
  };
}

class CheckResult {
  const CheckResult(this.parts, {this.id, this.version, this.listed});
  final List<CheckPart> parts;
  final int? id;
  final String? version;
  final String? listed;
  String get name => probeSources[id]?.name ?? parts.first.step.label;
  CheckPart get principal => parts.firstWhere(
    (p) => p.state != CheckState.ok && !p.state.note,
    orElse: () => parts.firstWhere(
      (p) => p.state != CheckState.ok,
      orElse: () => parts.first,
    ),
  );
  bool get hasUpdate => version != null && listed != null && version != listed;
  Map<String, Object> toJson() => {
    'nome': name,
    if (publicVersion(version) != null) 'versione': version!,
    if (publicVersion(listed) != null) 'pubblicata': listed!,
    'controlli': parts,
  };
}

CheckState networkFailure(Object error) {
  final underlying = error is rust.RhttpWrappedClientException
      ? error.rhttpException
      : error;
  if (underlying is TimeoutException ||
      underlying is rust.RhttpTimeoutException) {
    return CheckState.timeout;
  }
  if (underlying is TlsException ||
      underlying is rust.RhttpInvalidCertificateException) {
    return CheckState.tls;
  }
  final text = underlying.toString().toLowerCase();
  if (RegExp(r'certificate|handshake|\btls\b|\bssl\b|-120[0-6]\b')
      .hasMatch(text)) {
    return CheckState.tls;
  }
  if (RegExp(
    r'failed host lookup|cannot find host|could not resolve|name or service not known|nodename nor servname|dns error|enotfound|-1003\b',
  ).hasMatch(text)) {
    return CheckState.dns;
  }
  if (RegExp(
    r'network is unreachable|not connected to the internet|offline|-1009\b',
  ).hasMatch(text)) {
    return CheckState.offline;
  }
  if (RegExp(r'timed? out|timeout|-1001\b').hasMatch(text)) {
    return CheckState.timeout;
  }
  return CheckState.network;
}

CheckState responseState(http.Response response) {
  if (isCloudflare(response)) return CheckState.challenge;
  if (looksLikeInterstitial(response)) return CheckState.interstitial;
  return switch (response.statusCode) {
    >= 200 && < 300 => CheckState.ok,
    >= 300 && < 400 => CheckState.redirect,
    401 => CheckState.login,
    403 || 451 => CheckState.denied,
    404 || 410 => CheckState.missing,
    429 => CheckState.limited,
    >= 500 => CheckState.server,
    _ => CheckState.httpError,
  };
}

/// Un client per operazione: interrompere il controllo non chiude i client
/// dei lettori o delle estensioni in esecuzione. Niente sessioni o tentativi
/// di verifica in background. Le risposte non vengono salvate.
class DiagnosticHttp {
  DiagnosticHttp({this.makeClient, this.timeout = const Duration(seconds: 8)});
  final http.Client Function()? makeClient;
  final Duration timeout;
  final facts = <RequestFact>[];
  final _active = <http.Client>{};
  bool closed = false;

  void close() {
    closed = true;
    for (final client in _active) {
      client.close();
    }
    _active.clear();
  }

  Future<http.Response?> read(
    http.Request request, {
    bool dartOnly = false,
  }) async {
    if (closed) return null;
    final watch = Stopwatch()..start();
    final client =
        makeClient?.call() ??
        MClient.httpClient(
          dedicated: true,
          reqcopyWith: {
            'useDartHttpClient': dartOnly,
            'followRedirects': false,
            'verifyCertificates': true,
            'connectTimeout': 6,
            'timeout': timeout.inSeconds,
          },
        );
    _active.add(client);
    request.followRedirects = false;
    int? status;
    String? type;
    var state = CheckState.network;
    Future<http.Response?> receive() async {
      final stream = await client.send(request);
      status = stream.statusCode;
      final headers = <String, String>{};
      for (final entry in stream.headers.entries) {
        final key = entry.key.toLowerCase();
        if (const {
          'content-type',
          'cf-mitigated',
          'server',
          'location',
        }.contains(key)) {
          headers[key] = entry.value;
        }
      }
      final mime = headers['content-type']?.toLowerCase() ?? '';
      type = mime.contains('json')
          ? 'JSON'
          : mime.contains('html')
          ? 'HTML'
          : mime.startsWith('text/')
          ? 'testo'
          : 'altro';
      final data = BytesBuilder(copy: false);
      final redirect = stream.statusCode >= 300 && stream.statusCode < 400;
      await for (final bytes in stream.stream) {
        if (closed || redirect) break;
        if (mime.startsWith('video/') ||
            mime.startsWith('image/') ||
            mime.startsWith('audio/')) {
          state = CheckState.restricted;
          return null;
        }
        if (data.length + bytes.length > 3200000) {
          state = CheckState.tooLarge;
          return null;
        }
        data.add(bytes);
      }
      final response = http.Response.bytes(
        data.takeBytes(),
        stream.statusCode,
        headers: headers,
        request: request,
        isRedirect: redirect,
      );
      state = responseState(response);
      return response;
    }

    try {
      return await receive().timeout(timeout);
    } catch (error) {
      state = networkFailure(error);
      return null;
    } finally {
      if (_active.remove(client)) client.close();
      facts.add(
        RequestFact(
          request.url.host,
          state,
          watch.elapsedMilliseconds,
          status: status,
          format: type,
          rust: client is rust.RhttpCompatibleClient,
          role: RequestRole.classify(request.url),
        ),
      );
    }
  }
}
