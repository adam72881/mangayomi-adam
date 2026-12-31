import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mangayomi/services/diagnostics/diagnosis_envelope.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_redact.dart';
import 'package:mangayomi/services/secure_storage.dart';

const diagnosisRepoKey = 'diagnosis_github_repo';
const diagnosisTokenKey = 'diagnosis_github_token';
const defaultManualDiagnosisRepo = 'adam72881/mangayomi-diagnostics';

// Il token destinato all'archivio privato non va riutilizzato per l'app.
const publicDiagnosisRepo = 'adam72881/mangayomi-adam';
const publicDiagnosisRepoId = 1516764971;
const publicDiagnosisBranch = 'diagnosi';
const publicDiagnosisTokenKey = 'diagnosis_app_token_1516764971';

Future<void> savePublicDiagnosisToken(String value) async {
  final token = value.trim();
  if (token.isEmpty || token.contains(RegExp(r'\s'))) {
    throw const DiagnosisUploadError(
      'Inserisci il token del repository dell’app.',
      configure: true,
    );
  }
  await secureStorage.write(key: publicDiagnosisTokenKey, value: token);
}

class DiagnosisUploadError implements Exception {
  const DiagnosisUploadError(
    this.message, {
    this.configure = false,
    this.transient = false,
  });
  final String message;
  final bool configure;
  final bool transient;
  @override
  String toString() => message;
}

bool validDiagnosisRepo(String repo) {
  final parts = repo.split('/');
  return parts.length == 2 &&
      RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?$')
          .hasMatch(parts.first) &&
      RegExp(r'^[A-Za-z0-9_.-]{1,100}$').hasMatch(parts.last) &&
      parts.last != '.' &&
      parts.last != '..';
}

Future<String> diagnosisRepoName() async {
  final stored = await secureStorage.read(key: diagnosisRepoKey);
  if (stored == null || stored.trim().isEmpty) {
    return defaultManualDiagnosisRepo;
  }
  return stored.trim();
}

Future<void> saveDiagnosisTarget({
  required String repo,
  required String token,
}) async {
  final target = repo.trim();
  final secret = token.trim();
  if (!validDiagnosisRepo(target)) {
    throw const DiagnosisUploadError(
      'Usa il formato proprietario/repository.',
      configure: true,
    );
  }
  final changed =
      (await diagnosisRepoName()).toLowerCase() != target.toLowerCase();
  if (secret.isEmpty &&
      (changed ||
          (await secureStorage.read(key: diagnosisTokenKey) ?? '').isEmpty)) {
    throw const DiagnosisUploadError(
      'Inserisci il token di questo repository privato.',
      configure: true,
    );
  }
  // Non associare una vecchia autorizzazione a una nuova destinazione,
  // neppure se il portachiavi rifiuta la seconda scrittura.
  if (changed) await secureStorage.delete(key: diagnosisTokenKey);
  await secureStorage.write(key: diagnosisRepoKey, value: target);
  if (secret.isNotEmpty) {
    await secureStorage.write(key: diagnosisTokenKey, value: secret);
  }
}

/// Una busta ha un solo nome, anche se si riprova dopo una risposta persa.
class DiagnosisPacket {
  DiagnosisPacket(this.content, DateTime at, {this.automatic = true})
    : name =
          'diagnosi-${at.toUtc().toIso8601String().replaceAll(':', '-')}.${automatic ? 'jwe' : 'txt'}';

  final String content;
  final String name;
  final bool automatic;
  String get path => automatic ? 'rapporti/$name' : name;
  // Una ripetizione invia esattamente gli stessi byte della prima richiesta.
  late final String _sealed = sealDiagnosis(content);
  String get uploadText => automatic ? _sealed : content;
}

/// Usa un client dedicato, senza cookie dell'app. Non segue redirect e non
/// restituisce mai il testo delle risposte di GitHub alla schermata.
class DiagnosisUploader {
  DiagnosisUploader({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    _client.close();
  }

  Future<String> send(DiagnosisPacket packet) async {
    final String repo;
    final String? token;
    try {
      repo = packet.automatic ? publicDiagnosisRepo : await diagnosisRepoName();
      final key = packet.automatic
          ? publicDiagnosisTokenKey
          : diagnosisTokenKey;
      token = (await secureStorage.read(key: key))?.trim();
    } catch (_) {
      throw const DiagnosisUploadError(
        'Impossibile leggere il portachiavi. Sblocca il dispositivo e riprova.',
      );
    }
    if (token == null || token.isEmpty) {
      throw DiagnosisUploadError(
        packet.automatic
            ? 'Configura GitHub una sola volta. Il rapporto è già pronto.'
            : 'Configura prima il repository privato per il registro manuale.',
        configure: true,
      );
    }
    return _sendPacket(packet, repo: repo, token: token);
  }

  Future<String> _sendPacket(
    DiagnosisPacket packet, {
    required String repo,
    required String token,
  }) async {
    if (!validDiagnosisRepo(repo) ||
        token.trim().isEmpty ||
        token.contains(RegExp(r'\s'))) {
      throw const DiagnosisUploadError(
        'Controlla il repository e il token GitHub.',
        configure: true,
      );
    }
    Future<http.Response> request(String suffix, {String? body}) async {
      if (_closed) throw const DiagnosisUploadError('Invio annullato.');
      final request =
          http.Request(
              body == null ? 'GET' : 'PUT',
              Uri.https(
                'api.github.com',
                '/repos/$repo$suffix',
                packet.automatic &&
                        body == null &&
                        suffix.startsWith('/contents/')
                    ? const {'ref': publicDiagnosisBranch}
                    : null,
              ),
            )
            ..followRedirects = false
            ..headers.addAll({
              'Authorization': 'Bearer $token',
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'Mangayomi',
            });
      if (body != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.body = body;
      }
      final stream = await _client.send(request);
      return http.Response.fromStream(stream);
    }

    Future<http.Response> call(String suffix, {String? body}) async {
      try {
        return await request(
          suffix,
          body: body,
        ).timeout(const Duration(seconds: 15));
      } on TimeoutException {
        close();
        throw const DiagnosisUploadError(
          'GitHub non ha risposto in tempo. Riprova l’invio.',
          transient: true,
        );
      } on DiagnosisUploadError {
        rethrow;
      } catch (_) {
        throw const DiagnosisUploadError(
          'Connessione a GitHub non riuscita. Controlla la rete e riprova.',
          transient: true,
        );
      }
    }

    final info = await call('');
    if (info.statusCode != 200) throw _error(info.statusCode);
    final data = _object(info);
    final sameRepo =
        data['full_name']?.toString().toLowerCase() == repo.toLowerCase();
    if (packet.automatic) {
      if (!sameRepo ||
          repo != publicDiagnosisRepo ||
          data['id'] != publicDiagnosisRepoId ||
          data['private'] != false ||
          data['visibility'] != 'public' ||
          data['default_branch'] == publicDiagnosisBranch) {
        throw const DiagnosisUploadError(
          'Invio bloccato: GitHub non conferma il repository pubblico dell’app e il ramo separato.',
        );
      }
    } else if (!sameRepo ||
        data['private'] != true ||
        (data['visibility'] ?? 'private') != 'private') {
      throw const DiagnosisUploadError(
        'Il registro manuale può essere inviato solo a un repository privato.',
        configure: true,
      );
    }
    if (data['archived'] == true ||
        data['disabled'] == true ||
        (data['permissions'] is Map && data['permissions']['push'] == false)) {
      throw const DiagnosisUploadError(
        'Il repository è in sola lettura. Controlla l’accesso in scrittura.',
        configure: true,
      );
    }
    final String content;
    try {
      content = base64Encode(utf8.encode(packet.uploadText));
    } catch (_) {
      // Nessun ripiego in chiaro, neppure in caso di errore di cifratura.
      throw const DiagnosisUploadError(
        'Cifratura non riuscita. Il rapporto è rimasto sul dispositivo.',
      );
    }
    final path = '/contents/${packet.path}';
    final receipt = packet.automatic
        ? '$repo · $publicDiagnosisBranch · ${packet.name}'
        : '$repo/${packet.name}';
    const author = {
      'name': 'Mangayomi',
      'email': 'noreply@users.noreply.github.com',
    };
    final response = await call(
      path,
      body: jsonEncode({
        'message': packet.automatic
            ? 'Aggiungi rapporto diagnostico cifrato'
            : 'Diagnosi Mangayomi',
        'content': content,
        if (packet.automatic) ...{
          'branch': publicDiagnosisBranch,
          'author': author,
          'committer': author,
        },
      }),
    );
    if (response.statusCode == 201) {
      final uploaded = _object(response)['content'];
      if (uploaded is Map && uploaded['path'] == packet.path) {
        return receipt;
      }
      throw const DiagnosisUploadError(
        'GitHub non ha confermato il file inviato. Riprova l’invio.',
      );
    }
    if (response.statusCode == 409 || response.statusCode == 422) {
      // Se il PUT precedente era arrivato, confermare solo file identici.
      // Non sovrascrivere né duplicare un altro rapporto.
      final existing = await call(path);
      if (existing.statusCode == 200) {
        final file = _object(existing);
        if (file['path'] == packet.path &&
            file['encoding'] == 'base64' &&
            file['content']?.toString().replaceAll(RegExp(r'\s'), '') ==
                content) {
          return receipt;
        }
      }
    }
    throw _error(response.statusCode);
  }

  Map _object(http.Response response) {
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is Map) return data;
    } catch (_) {}
    throw const DiagnosisUploadError(
      'Risposta GitHub non riconosciuta. Riprova l’invio.',
    );
  }

  DiagnosisUploadError _error(int status) => switch (status) {
    401 => const DiagnosisUploadError(
      'Token GitHub scaduto o non valido (401).',
      configure: true,
    ),
    403 => const DiagnosisUploadError(
      'GitHub ha rifiutato l’accesso (403). Verifica i permessi Contenuti: lettura e scrittura e il limite di richieste.',
      configure: true,
    ),
    404 => const DiagnosisUploadError(
      'Repository non trovato o non accessibile al token (404).',
      configure: true,
    ),
    429 => const DiagnosisUploadError(
      'Limite di GitHub raggiunto (429). Riprova più tardi.',
    ),
    >= 300 && < 400 => const DiagnosisUploadError(
      'Repository spostato: correggi il nome. Nessun reindirizzamento seguito.',
      configure: true,
    ),
    _ => DiagnosisUploadError(
      'Invio non confermato da GitHub (HTTP $status).',
      transient: status >= 500 && status <= 599,
    ),
  };
}

/// Il registro resta disponibile solo su richiesta manuale e separata.
Future<String> uploadDiagnosisReport() async {
  final uploader = DiagnosisUploader();
  try {
    final report = redactDiagnosis(diagnosisLog.exportReport());
    return await uploader.send(
      DiagnosisPacket(report, DateTime.now(), automatic: false),
    );
  } finally {
    uploader.close();
  }
}
