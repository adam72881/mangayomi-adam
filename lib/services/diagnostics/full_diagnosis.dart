import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/app_build.dart';
import 'package:mangayomi/eval/javascript/iphone_145.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/diagnosis_upload.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_checks.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_probe.dart';
import 'package:mangayomi/services/preinstall_extension_repo.dart';

/// Un avvio esplicito, una busta, un solo invio. Nessun evento della
/// cronologia o del registro in uso nell'app viene letto da questo servizio.
class FullDiagnosis extends ChangeNotifier {
  FullDiagnosis({
    DiagnosticHttp? network,
    List<Source> Function()? installed,
    ProbeWorker Function()? worker,
    DiagnosisUploader Function()? uploader,
  }) : _network = network ?? DiagnosticHttp(),
       _installed =
           installed ??
           (() => sourceRepository.getInstalledByItemType(ItemType.anime)),
       _worker = worker ?? ProbeWorker.new,
       _uploader = uploader ?? DiagnosisUploader.new;

  final DiagnosticHttp _network;
  final List<Source> Function() _installed;
  final ProbeWorker Function() _worker;
  final DiagnosisUploader Function() _uploader;
  final _versions = <int, String>{};
  final results = <CheckResult>[];
  final _elapsed = Stopwatch();
  int total = 4;
  String current = 'Avvio dei controlli';
  bool running = false;
  bool sending = false;
  bool cancelled = false;
  bool _started = false;
  bool _disposed = false;
  ProbeWorker? _activeWorker;
  DiagnosisUploader? _activeUpload;
  DiagnosisPacket? packet;
  DiagnosisUploadError? deliveryError;
  String? sentTo;
  String? localError;
  int _notProbed = 0;
  int get notProbed => _notProbed;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _begin(String name) {
    current = name;
    _notify();
  }

  void _append(CheckResult item) {
    if (cancelled) return;
    results.add(item);
    _notify();
  }

  Future<void> run() async {
    if (_started || _disposed) return;
    _started = true;
    running = true;
    _elapsed.start();
    final startedAt = DateTime.now().toUtc();
    try {
      _begin(CheckStep.installed.label);
      final sources = <int, Source>{};
      try {
        final all = _installed();
        for (final source in all) {
          if (source.isAdded != true || source.isLocal == true) continue;
          if (probeSources.containsKey(source.id)) {
            sources[source.id!] = source;
          } else {
            _notProbed++;
          }
        }
        total += sources.length;
        _append(
          CheckResult([
            CheckPart(
              CheckStep.installed,
              sources.isEmpty ? CheckState.empty : CheckState.ok,
              count: sources.length,
            ),
          ]),
        );
      } catch (_) {
        _append(
          const CheckResult([
            CheckPart(CheckStep.installed, CheckState.unavailable),
          ]),
        );
      }
      if (cancelled) return;
      _begin(CheckStep.device.label);
      CheckPart engine;
      try {
        engine = await Isolate.run(checkJsEngine)
            .timeout(const Duration(seconds: 8));
      } catch (_) {
        engine = const CheckPart(CheckStep.device, CheckState.runtime);
      }
      _append(CheckResult([engine]));
      if (cancelled) return;
      await _feed(CheckStep.app, iosSourceUrl);
      if (cancelled) return;
      await _feed(CheckStep.catalogue, preinstalledAnimeRepoUrl);
      // Un'estensione che fallisce non annulla le prove successive. Dopo
      // tre minuti concludere con l'elenco reale dei controlli non eseguiti.
      for (final entry in probeSources.entries) {
        if (cancelled) return;
        final source = sources[entry.key];
        if (source == null) continue;
        _begin(entry.value.name);
        final preview = iphone145Preview(source);
        final parts = await _source(
          source,
          entry.value,
          engine.state,
          preview?.code,
        );
        _append(
          CheckResult(
            parts,
            id: entry.key,
            version: publicVersion(preview?.version ?? source.version),
            listed: _versions[entry.key],
          ),
        );
      }
      if (cancelled) return;
      _elapsed.stop();
      final systemVersion = RegExp(r'\d+\.\d+(?:\.\d+)?')
          .firstMatch(Platform.operatingSystemVersion)
          ?.group(0);
      final report = <String, Object>{
        'schema': 1,
        'app': appVersionName,
        'build': appBuildNumber,
        'api': appApiVersion,
        'sistema': Platform.operatingSystem,
        'versioneSistema': ?systemVersion,
        'avvioUTC': startedAt.toIso8601String(),
        'durataMs': _elapsed.elapsedMilliseconds,
        'ambito': 'Lettura pubblica con le estensioni installate. Nessun login, ricerca, WebView o lettore.',
        'altreFontiNonProvate': _notProbed,
        'risultati': results,
      };
      packet = DiagnosisPacket(
        const JsonEncoder.withIndent('  ').convert(report),
        startedAt,
      );
    } catch (_) {
      if (!cancelled) {
        localError =
            'Diagnosi interrotta. Il rapporto incompleto non è stato inviato.';
      }
    } finally {
      running = false;
      _elapsed.stop();
      _network.close();
      _notify();
    }
    if (!cancelled && packet != null) await send();
  }

  Future<void> _feed(CheckStep step, String address) async {
    _begin(step.label);
    final start = _network.facts.length;
    var state = CheckState.invalid;
    int? count;
    String? listed;
    try {
      final request = http.Request('GET', Uri.parse(address))
        ..headers['Accept'] = 'application/json';
      final reply = await _network.read(request, dartOnly: true);
      if (cancelled) return;
      state = _network.facts.last.state;
      if (reply != null && state == CheckState.ok) {
        final data = jsonDecode(utf8.decode(reply.bodyBytes));
        if (step == CheckStep.catalogue) {
          if (data is! List || data.isEmpty) throw const FormatException();
          final versions = <int, String>{};
          for (final entry in data) {
            if (entry is! Map || entry['id'] is! int) {
              throw const FormatException();
            }
            final id = entry['id'] as int;
            final site = probeSources[id];
            if (site == null) continue;
            final version = publicVersion(entry['version']);
            if (version == null ||
                versions.containsKey(id) ||
                entry['sourceCodeUrl'] != site.url ||
                entry['sourceCodeLanguage'] != 1 ||
                entry['itemType'] != 1) {
              throw const FormatException();
            }
            versions[id] = version;
          }
          count = versions.length;
          _versions.addAll(versions);
          if (versions.length != probeSources.length) {
            state = CheckState.invalid;
          }
        } else {
          final application = (data['apps'] as List)
              .whereType<Map>()
              .firstWhere(
                (entry) =>
                    entry['bundleIdentifier'] == 'com.kodjodevf.mangayomi',
              );
          final latest = (application['versions'] as List).first as Map;
          final ipa = Uri.tryParse('${latest['downloadURL']}');
          if (ipa == null ||
              ipa.scheme != 'https' ||
              ipa.host != 'github.com' ||
              ipa.userInfo.isNotEmpty ||
              !ipa.path.startsWith(
                '/adam72881/mangayomi-adam/releases/download/',
              ) ||
              !ipa.path.endsWith('.ipa') ||
              (int.tryParse('${latest['size']}') ?? 0) <= 0) {
            throw const FormatException();
          }
          listed = publicVersion(latest['version']);
          count = int.tryParse('${latest['buildVersion']}');
          if (listed == null || count == null || count < 1) {
            state = CheckState.invalid;
          }
        }
      }
    } catch (_) {
      state = CheckState.invalid;
    }
    final facts = _network.facts.skip(start).toList();
    _append(
      CheckResult([
        CheckPart(
          step,
          state,
          count: count,
          requests: facts,
          ms: facts.firstOrNull?.ms,
        ),
      ], listed: listed),
    );
  }

  Future<List<CheckPart>> _source(
    Source installed,
    ProbeSource site,
    CheckState engine,
    String? previewCode,
  ) async {
    List<CheckPart> failed(CheckState state) => [
      CheckPart(CheckStep.source, state),
    ];
    if (installed.isActive == false) return failed(CheckState.disabled);
    if (engine != CheckState.ok) return failed(CheckState.runtime);
    if (installed.sourceCodeUrl != site.url ||
        installed.sourceCodeLanguage != SourceCodeLanguage.javascript) {
      return failed(CheckState.unsupported);
    }
    if ((installed.sourceCode ?? '').trim().isEmpty) {
      return failed(CheckState.noCode);
    }
    if (_elapsed.elapsed >= const Duration(minutes: 3)) {
      return failed(CheckState.budget);
    }
    final worker = _worker();
    _activeWorker = worker;
    // Non passare intestazioni salvate, preferenze o parametri privati.
    final copy = Source(
      id: installed.id,
      name: site.name,
      baseUrl: installed.baseUrl,
      apiUrl: installed.apiUrl,
      sourceCode: previewCode ?? installed.sourceCode,
      hasCloudflare: installed.hasCloudflare,
      lang: installed.lang,
      isFullData: installed.isFullData,
      itemType: installed.itemType,
    );
    try {
      return await worker.run(copy);
    } catch (_) {
      return failed(CheckState.runtime);
    } finally {
      _activeWorker = null;
    }
  }

  Future<void> send() async {
    final complete = packet;
    if (complete == null ||
        cancelled ||
        running ||
        _disposed ||
        sending ||
        sentTo != null) {
      return;
    }
    sending = true;
    deliveryError = null;
    _begin('Invio del rapporto cifrato a GitHub');
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        if (_disposed) return;
        final uploader = _uploader();
        _activeUpload = uploader;
        try {
          sentTo = await uploader.send(complete);
          return;
        } on DiagnosisUploadError catch (error) {
          // Un solo nuovo tentativo, con nome e contenuto identici. Mai
          // dopo rifiuto, limiti di GitHub o configurazione mancante.
          if (!error.transient || attempt != 0) rethrow;
        } finally {
          uploader.close();
          _activeUpload = null;
        }
        if (_disposed) return;
        _begin('Connessione interrotta. Riprovo l’invio a GitHub…');
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    } on DiagnosisUploadError catch (error) {
      deliveryError = error;
    } catch (_) {
      deliveryError = const DiagnosisUploadError(
        'Invio non confermato. Riprova senza ripetere i controlli.',
      );
    } finally {
      sending = false;
      _notify();
    }
  }

  void cancel() {
    if (!running || cancelled) return;
    cancelled = true;
    _network.close();
    _activeWorker?.cancel();
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    _activeUpload?.close();
    super.dispose();
  }
}
