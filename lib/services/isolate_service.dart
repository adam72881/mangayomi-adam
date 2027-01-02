import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/extension_cache.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/isolate_cancel.dart';
import 'package:mangayomi/services/source_call_timeout.dart';
import 'package:mangayomi/services/source_login.dart';
import 'package:mangayomi/services/user_verification.dart';
import 'package:mangayomi/utils/log/log.dart';

export 'package:mangayomi/services/isolate_cancel.dart';

class _IsolateData {
  final SendPort sendPort;
  final RootIsolateToken rootIsolateToken;

  _IsolateData({required this.sendPort, required this.rootIsolateToken});
}

/// Avvia un motore che resta attivo dopo un errore asincrono sfuggito a una
/// fonte, come l'isolate principale usato dalla 0.9.97. Di norma Dart termina
/// l'isolate: il motore spento sembrava ancora libero e la chiamata successiva
/// restava in attesa fino alla scadenza.
@visibleForTesting
Future<Isolate> spawnSourceWorker<T>(
  void Function(T) entryPoint,
  T message, {
  SendPort? onError,
}) {
  return Isolate.spawn(
    entryPoint,
    message,
    errorsAreFatal: false,
    onError: onError,
  );
}

class _IsolateWorker {
  Isolate? isolate;
  ReceivePort? receivePort;
  StreamSubscription? receiveSub;
  SendPort? sendPort;
  bool isBusy = false;
  IsolateCallPriority priority = IsolateCallPriority.user;

  bool get isAlive => sendPort != null && isolate != null;

  Future<void> start(RootIsolateToken rootToken) async {
    receivePort = ReceivePort();
    isolate = await spawnSourceWorker(
      GetIsolateService._getIsolateServiceEntryPoint,
      _IsolateData(
        sendPort: receivePort!.sendPort,
        rootIsolateToken: rootToken,
      ),
      onError: receivePort!.sendPort,
    );

    final completer = Completer<SendPort>();
    receiveSub = receivePort!.listen((message) {
      // Errore non gestito nel motore: testo e traccia, senza altri dati.
      if (message is List && message.isNotEmpty) {
        recordDiagnosis(
          kind: 'motore',
          message:
              'Errore non gestito: ${'${message.first}'.split('\n').first}',
        );
        return;
      }
      if (message is SendPort) {
        if (!completer.isCompleted) completer.complete(message);
      }
      if (message is String) {
        if (recordDiagnosisLine(message)) return;
        final logged = redactHeadersInText(message);
        if (logged.startsWith('LoggerLevel.warning:')) {
          Logger.add(
            LoggerLevel.warning,
            logged.replaceFirst('LoggerLevel.warning:', ''),
          );
        } else {
          Logger.add(LoggerLevel.info, logged);
        }
        if (kDebugMode) {
          print(logged.replaceFirst('LoggerLevel.warning:', ''));
        }
      }
    });

    sendPort = await completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => throw StateError(
        'Tempo di attesa scaduto durante l’avvio del motore.',
      ),
    );
  }

  Future<void> stop() async {
    try {
      sendPort?.send('dispose');
    } catch (_) {}
    // Give the worker a moment to cancel HTTP and close Isar. Killing it
    // immediately while a write transaction is open leaves the database lock
    // held, and the next detail open then waits until its 8 second timeout.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    isolate?.kill(priority: Isolate.immediate);
    await receiveSub?.cancel();
    receivePort?.close();
    isolate = null;
    sendPort = null;
    receivePort = null;
    receiveSub = null;
  }
}

typedef BrowseFilters = ({List<dynamic> filters, bool latest});

// La scadenza viene disarmata appena arriva una risposta. Anche in caso di
// formato inatteso occorre completare il Future: un cast lanciato dal listener
// lascerebbe la schermata in caricamento senza più alcun timer.
void completeIsolateReply<T>(Completer<T> result, Object? response) {
  if (result.isCompleted) return;
  if (response is! Map) {
    result.completeError(Exception('Risposta del motore non valida. Riprova.'));
    return;
  }
  if (response['success'] != true) {
    result.completeError(
      Exception('${response['error'] ?? 'Richiesta alla fonte non riuscita.'}'),
    );
    return;
  }
  final data = response['data'];
  if (data is T) {
    result.complete(data);
  } else {
    result.completeError(
      FormatException(
        'Formato della risposta inatteso (${data.runtimeType} invece di $T). Riprova.',
      ),
    );
  }
}

class GetIsolateService {
  bool _isRunning = false;
  RootIsolateToken? _rootToken;
  final List<_IsolateWorker> _workers = [];
  final IsolatePoolScheduler _scheduler = IsolatePoolScheduler();
  static const int _poolSize = 4;

  Future<void>? _starting;

  Future<void> start() {
    if (_isRunning) return Future.value();
    // Filtri, elenco e copertine condividono un solo avvio a freddo.
    return _starting ??= _openPool().whenComplete(() => _starting = null);
  }

  Future<void> _openPool() async {
    final root = RootIsolateToken.instance;
    if (root == null) {
      throw StateError('Motore delle estensioni non disponibile.');
    }
    final pending = <_IsolateWorker>[];
    try {
      for (int i = 0; i < _poolSize; i++) {
        final worker = _IsolateWorker();
        pending.add(worker);
        await worker.start(root);
      }
      _workers.addAll(pending);
      _rootToken = root;
      _isRunning = true;
    } catch (_) {
      await Future.wait(pending.map((worker) => worker.stop()));
      rethrow;
    }
  }

  static Future<void> _getIsolateServiceEntryPoint(
    _IsolateData isolateData,
  ) async {
    BackgroundIsolateBinaryMessenger.ensureInitialized(
      isolateData.rootIsolateToken,
    );

    await initializeDateFormatting();

    isar = await StorageProvider().initDB(null, inspector: kDebugMode);

    final receivePort = ReceivePort();
    Zone.current
        .fork(
          specification: ZoneSpecification(
            print: (self, parent, zone, line) {
              isolateData.sendPort.send(line);
            },
          ),
        )
        .run(() async {
          // Anche i worker sostituiti dopo un annullamento passano da qui.
          await MClient.prepareSourceNetwork();
          isolateData.sendPort.send(receivePort.sendPort);
          SendPort? activeCall;
          receivePort.listen((message) async {
            if (message is Map) {
              final map = Map<String, dynamic>.from(message);
              if (map['cancel'] == true) {
                if (map['cancelFor'] == activeCall) cancelAllExtensionHttp();
                return;
              }
              final invalidateSourceId = map['invalidateSourceId'];
              if (invalidateSourceId is int) {
                extensionCache.clear(invalidateSourceId);
                return;
              }
              final responsePort = map['responsePort'] as SendPort?;
              if (responsePort == null) return;
              activeCall = responsePort;
              final owner = map['source'] as Source?;
              final check = SourceBrowserCheck(
                owner?.name,
                manualRetry: map['manualRetry'] == true,
                onStarted: () =>
                    responsePort.send({'verificationPending': true}),
              );
              try {
                final url = map['url'] as String?;
                final page = map['page'] as int?;
                final query = map['query'] as String?;
                final filterList = reviveFilterList(map['filterList'] as List?);
                final source = map['source'] as Source?;
                final proxyServer = map['proxyServer'] as String?;
                final serviceType = map['serviceType'] as String?;
                final useLoggerValue = map['useLogger'] as bool?;
                cfPort = map['cfPort'] as int? ?? 0;
                webviewBridgeToken = map['webviewBridgeToken'] as String? ?? '';
                if (useLoggerValue != null) {
                  useLogger = useLoggerValue;
                }
                if (source == null) {
                  throw StateError('Nessuna fonte selezionata.');
                }
                final result = await check.run(
                  () => withExtensionService(source, proxyServer ?? '', (
                    service,
                  ) async {
                    switch (serviceType) {
                      case 'getDetail':
                        if (service is JsExtensionService) {
                          service.detailCursor = query;
                        }
                        return await service.getDetail(url ?? '');
                      case 'getPopular':
                        return await service.getPopular(
                          page ?? 1,
                          filters: filterList ?? const [],
                        );
                      case 'getLatestUpdates':
                        return await service.getLatestUpdates(
                          page ?? 1,
                          filters: filterList ?? const [],
                        );
                      case 'getEpisodes':
                        return await service.getEpisodes(
                          url ?? '',
                          page ?? 1,
                          query,
                        );
                      case 'supportsForumPosts':
                        return service.supportsForumPosts();
                      case 'getForumPosts':
                        return await service.getForumPosts(
                          url ?? '',
                          page ?? 1,
                          query,
                        );
                      case 'getWebViewUrl':
                        return service.getWebViewUrl(url ?? '');
                      case 'getHomeSections':
                        return await service.getHomeSections();
                      case 'getSection':
                        return await service.getSection(
                          query ?? '',
                          page ?? 1,
                          filters: filterList ?? const [],
                        );
                      case 'getRelated':
                        return await service.getRelated(url ?? '');
                      case 'browseCover':
                        if (service is JsExtensionService) {
                          return service.browseCover(url ?? '');
                        }
                        return (await service.getDetail(url ?? '')).imageUrl;
                      case 'getCover':
                        if (service is JsExtensionService) {
                          return await service.generatedCover(url ?? '');
                        }
                        return null;
                      case 'getThumbnail':
                        if (service is JsExtensionService) {
                          return await service.generatedThumbnail(url ?? '');
                        }
                        return null;
                      case 'browseFilters':
                        final options = service is JsExtensionService
                            ? await service.getFilterListAsync(
                                context: {'filters': filterList ?? const []},
                              )
                            : service.getFilterList();
                        return (
                          filters: options.filters,
                          latest: service.supportsLatest,
                        );
                      case 'getFilterListContext':
                        if (service is JsExtensionService) {
                          return (await service.getFilterListAsync(
                            context: {'filters': filterList ?? const []},
                          )).filters;
                        }
                        return service.getFilterList().filters;
                      case 'getImageHeaders':
                        return service.getImageHeaders(url ?? '');
                      case 'onPreferenceChanged':
                        if (service is JsExtensionService) {
                          await service.notifyPreferenceChanged(
                            query ?? '',
                            url,
                          );
                        }
                        return true;
                      case 'search':
                        return await service.search(
                          query ?? '',
                          page ?? 1,
                          filterList ?? const [],
                        );
                      case 'getVideoList':
                        return await service.getVideoList(url ?? '');
                      case 'getPageList':
                        return await service.getPageList(url ?? '');
                      case 'getHtmlContent':
                        return await service.getHtmlContent(
                          query ?? '',
                          url ?? '',
                        );
                      case 'getHeaders':
                        return Future.value(service.getHeaders());
                      case 'supportsLogin':
                        return Future.value(service.supportsLogin());
                      case 'loginFields':
                        return Future.value(service.loginFields());
                      case 'login':
                        return await service.login(
                          (map['fields'] as Map?)?.map(
                                (key, value) => MapEntry('$key', '$value'),
                              ) ??
                              const <String, String>{},
                        );
                      case 'logout':
                        await service.logout();
                        return true;
                      default:
                        throw Exception(
                          'Operazione non riconosciuta: $serviceType',
                        );
                    }
                  }),
                );
                responsePort.send({'success': true, 'data': result});
              } catch (e) {
                responsePort.send({
                  'success': false,
                  'error': check.failure(e, owner?.baseUrl, api: owner?.apiUrl),
                });
              } finally {
                activeCall = null;
                useLogger = false;
              }
            } else if (message == 'dispose') {
              cancelAllExtensionHttp();
              try {
                isar.close();
              } catch (_) {}
              receivePort.close();
            }
          });
        });
  }

  Future<_IsolateWorker> _getAvailableWorker(
    IsolateCallPriority priority,
    IsolateCancelToken? cancelToken,
  ) async {
    if (!_isRunning) {
      throw Exception('Motore delle estensioni non disponibile.');
    }
    await _scheduler.acquire(priority, cancelToken: cancelToken);
    _IsolateWorker? selected;
    try {
      if (cancelToken?.isCancelled ?? false) throw const IsolateCallCancelled();
      final free = _workers.where((worker) => !worker.isBusy);
      selected =
          free.where((worker) => worker.isAlive).firstOrNull ??
          free.firstOrNull;
      if (selected == null) {
        throw StateError('Nessun motore disponibile. Riprova.');
      }
      selected.isBusy = true;
      selected.priority = priority;
      if (!selected.isAlive) {
        selected = await _restartWorker(selected, releaseScheduler: false);
        if (!selected.isAlive) {
          throw StateError('Riavvio del motore non riuscito.');
        }
      }
      // Annullamento o scadenza mentre il motore veniva riavviato.
      if (cancelToken?.isCancelled ?? false) throw const IsolateCallCancelled();
      return selected;
    } catch (_) {
      selected?.isBusy = false;
      _scheduler.release(priority);
      rethrow;
    }
  }

  Future<_IsolateWorker> _restartWorker(
    _IsolateWorker worker, {
    bool releaseScheduler = true,
  }) async {
    final index = _workers.indexOf(worker);
    final priority = worker.priority;
    try {
      await worker.stop();
    } catch (_) {}
    _IsolateWorker? replacement;
    final token = _rootToken;
    if (token != null) {
      for (var attempt = 0; attempt < 3; attempt++) {
        final candidate = _IsolateWorker();
        try {
          await candidate.start(token);
          if (candidate.isAlive) {
            replacement = candidate;
            break;
          }
        } catch (_) {
          try {
            await candidate.stop();
          } catch (_) {}
        }
      }
    }
    replacement ??= _IsolateWorker();
    replacement.isBusy = !releaseScheduler;
    replacement.priority = priority;
    if (_isRunning &&
        index >= 0 &&
        index < _workers.length &&
        identical(_workers[index], worker)) {
      _workers[index] = replacement;
    } else if (replacement.isAlive) {
      await replacement.stop();
    }
    if (releaseScheduler) _scheduler.release(priority);
    return replacement;
  }

  void _releaseWorker(_IsolateWorker worker) {
    final priority = worker.priority;
    worker.isBusy = false;
    _scheduler.release(priority);
  }

  Future<T> get<T>({
    String? url,
    int? page,
    String? query,
    List<dynamic>? filterList,
    Source? source,
    String? serviceType,
    String? proxyServer,
    bool? autoUpdateExtensions,
    String? androidProxyServer,
    bool? useLogger,
    Map<String, String>? fields,
    IsolateCallPriority priority = IsolateCallPriority.user,
    IsolateCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw const IsolateCallCancelled();
    }
    final language = source?.sourceCodeLanguage;
    final runsInIsolate =
        language == SourceCodeLanguage.lnreader ||
        language == SourceCodeLanguage.javascript;
    var manualRetry = false;
    final listing = const {
      'search',
      'getLatestUpdates',
      'getPopular',
      'getFilterListContext',
      'browseFilters',
    }.contains(serviceType);
    final budget = listing
        ? const Duration(seconds: 42)
        : sourceCallHostTimeout;
    Future<T> run() async {
      if (cancelToken?.isCancelled ?? false) throw const IsolateCallCancelled();
      if (!runsInIsolate) {
        if (source == null) {
          throw StateError('Nessuna fonte selezionata.');
        }
        return withExtensionService(source, proxyServer ?? '', (service) async {
          switch (serviceType) {
            case 'getDetail':
              return (await service.getDetail(url ?? '')) as T;
            case 'getPopular':
              return (await service.getPopular(
                page ?? 1,
                filters: filterList ?? const [],
              )) as T;
            case 'getLatestUpdates':
              return (await service.getLatestUpdates(
                page ?? 1,
                filters: filterList ?? const [],
              )) as T;
            case 'getEpisodes':
              return (await service.getEpisodes(url ?? '', page ?? 1, query))
                  as T;
            case 'supportsForumPosts':
              return service.supportsForumPosts() as T;
            case 'getForumPosts':
              return (await service.getForumPosts(url ?? '', page ?? 1, query))
                  as T;
            case 'getWebViewUrl':
              return service.getWebViewUrl(url ?? '') as T;
            case 'getHomeSections':
              return (await service.getHomeSections()) as T;
            case 'getSection':
              return (await service.getSection(
                query ?? '',
                page ?? 1,
                filters: filterList ?? const [],
              )) as T;
            case 'getRelated':
              return (await service.getRelated(url ?? '')) as T;
            case 'browseCover':
              if (service is JsExtensionService) {
                return (await service.browseCover(url ?? '')) as T;
              }
              return (await service.getDetail(url ?? '')).imageUrl as T;
            case 'getCover':
              if (service is JsExtensionService) {
                return (await service.generatedCover(url ?? '')) as T;
              }
              return null as T;
            case 'getThumbnail':
              if (service is JsExtensionService) {
                return (await service.generatedThumbnail(url ?? '')) as T;
              }
              return null as T;
            case 'browseFilters':
              final options = service is JsExtensionService
                  ? await service.getFilterListAsync(
                      context: {'filters': filterList ?? const []},
                    )
                  : service.getFilterList();
              return (filters: options.filters, latest: service.supportsLatest)
                  as T;
            case 'getFilterListContext':
              if (service is JsExtensionService) {
                return (await service.getFilterListAsync(
                      context: {'filters': filterList ?? const []},
                    )).filters
                    as T;
              }
              return service.getFilterList().filters as T;
            case 'getImageHeaders':
              return service.getImageHeaders(url ?? '') as T;
            case 'onPreferenceChanged':
              if (service is JsExtensionService) {
                await service.notifyPreferenceChanged(query ?? '', url);
              }
              return true as T;
            case 'search':
              return (await service.search(
                query ?? '',
                page ?? 1,
                filterList ?? const [],
              )) as T;
            case 'getVideoList':
              return (await service.getVideoList(url ?? '')) as T;
            case 'getPageList':
              return (await service.getPageList(url ?? '')) as T;
            case 'getHtmlContent':
              return (await service.getHtmlContent(query ?? '', url ?? ''))
                  as T;
            case 'getHeaders':
              return (service.getHeaders()) as T;
            case 'supportsLogin':
              return service.supportsLogin() as T;
            case 'loginFields':
              return service.loginFields() as T;
            case 'login':
              return (await service.login(fields ?? const {})) as T;
            case 'logout':
              await service.logout();
              return true as T;
            default:
              throw Exception('Operazione non riconosciuta: $serviceType');
          }
        }).timeout(
          budget,
          onTimeout: () => throw Exception(
            '${source.name ?? 'Questa fonte'}: tempo di attesa scaduto.',
          ),
        );
      }
      // Un solo limite per avvio, coda ed esecuzione della richiesta.
      final waiting = Stopwatch()..start();
      if (!_isRunning) await start().timeout(budget);
      if (cancelToken?.isCancelled ?? false) throw const IsolateCallCancelled();
      final queueToken = IsolateCancelToken();
      cancelToken?.onCancel(queueToken.cancel);
      final worker = await _getAvailableWorker(priority, queueToken).timeout(
        budget - waiting.elapsed,
        onTimeout: () {
          queueToken.cancel();
          throw TimeoutException('Tempo di attesa scaduto in coda.');
        },
      );
      if (queueToken.isCancelled) {
        _releaseWorker(worker);
        throw const IsolateCallCancelled();
      }
      final responsePort = ReceivePort();
      final completer = Completer<T>();
      late final StreamSubscription sub;
      var released = false;

      void finishWorker({required bool restart}) {
        if (released) return;
        released = true;
        if (restart) {
          unawaited(_restartWorker(worker));
        } else {
          _releaseWorker(worker);
        }
      }

      late Timer timer;
      Timer? cancelGrace;
      void cancelCall([Object? reason]) {
        if (released || completer.isCompleted) return;
        timer.cancel();
        worker.sendPort?.send({
          'cancel': true,
          'cancelFor': responsePort.sendPort,
        });
        completer.completeError(reason ?? const IsolateCallCancelled());
        // Attendi la conferma, senza lasciare il chiamante bloccato. Non
        // assegnare un'altra operazione allo stesso JS prima della chiusura.
        cancelGrace = Timer(sourceCallCancelGrace, () {
          if (released) return;
          sub.cancel();
          responsePort.close();
          finishWorker(restart: true);
        });
      }

      Timer deadline(Duration allowance) => Timer(
        allowance - waiting.elapsed,
        () => cancelCall(TimeoutException('Tempo di attesa scaduto. Riprova.')),
      );
      timer = deadline(budget);
      var extended = false;
      sub = responsePort.listen((response) {
        if (response is Map && response['verificationPending'] == true) {
          if (listing && !extended && !completer.isCompleted) {
            extended = true;
            timer.cancel();
            timer = deadline(budget + const Duration(seconds: 20));
          }
          return;
        }
        timer.cancel();
        cancelGrace?.cancel();
        sub.cancel();
        responsePort.close();
        finishWorker(restart: false);
        if (completer.isCompleted) return;
        if (cancelToken?.isCancelled ?? false) {
          completer.completeError(const IsolateCallCancelled());
          return;
        }
        completeIsolateReply(completer, response);
      });

      try {
        final port = worker.sendPort;
        if (port == null) {
          throw StateError('Motore delle estensioni non disponibile.');
        }
        port.send({
          'url': ?url,
          'page': ?page,
          'query': ?query,
          'filterList': filterList == null
              ? null
              : filterValuesListToJson(filterList),
          'serviceType': ?serviceType,
          'source': ?source,
          'proxyServer': ?proxyServer,
          'responsePort': responsePort.sendPort,
          'manualRetry': manualRetry,
          'useLogger': ?useLogger,
          'cfPort': cfPort,
          'webviewBridgeToken': webviewBridgeToken,
          'fields': ?fields,
        });
        cancelToken?.onCancel(cancelCall);
      } catch (e) {
        timer.cancel();
        sub.cancel();
        responsePort.close();
        finishWorker(restart: true);
        if (!completer.isCompleted) completer.completeError(e);
      }

      return completer.future;
    }

    final sourceForLogin = source;
    final canRelogin =
        sourceForLogin != null &&
        serviceType != 'login' &&
        serviceType != 'logout' &&
        serviceType != 'supportsLogin' &&
        serviceType != 'loginFields';
    if (!canRelogin) return run();
    return afterUserVerification(
      initial: () => retryAfterLogin(sourceForLogin, run),
      prompt: (error) async {
        if ((cancelToken?.isCancelled ?? false) ||
            priority != IsolateCallPriority.user ||
            const {
              'getCover',
              'getThumbnail',
              'getImageHeaders',
              'getFilterListContext',
              'browseFilters',
              'browseCover',
              'getHomeSections',
            }.contains(serviceType)) {
          return false;
        }
        final handler = userVerificationHandler;
        return handler != null && await handler(sourceForLogin, error);
      },
      retry: () {
        manualRetry = true;
        return run();
      },
    );
  }

  /// Drops one source's extension cache on every worker, including a worker
  /// that is busy. A restarted worker starts empty and reads the session
  /// from storage on the next request.
  void clearSourceCaches(int sourceId) {
    extensionCache.clear(sourceId);
    if (!_isRunning) return;
    for (final worker in _workers) {
      try {
        worker.sendPort?.send({'invalidateSourceId': sourceId});
      } catch (_) {}
    }
  }

  Future<void> stop() async {
    if (!_isRunning) {
      return;
    }

    _isRunning = false;
    _rootToken = null;
    final previous = _workers.toList();
    _workers.clear();
    await Future.wait(previous.map((worker) => worker.stop()));
  }
}

/// Filter objects become maps for the isolate message. The worker turns those
/// maps back into the same filter objects the extension call expects.
List<dynamic>? reviveFilterList(List? raw) {
  if (raw == null) return null;
  if (raw.isEmpty) return raw;
  if (raw.first is Map) return fromJsonFilterValuesToList(raw);
  return raw;
}

final getIsolateService = GetIsolateService();

/// Set by the UI isolate. The worker isolate leaves this null.
Future<bool> Function(Source source, Object error)? userVerificationHandler;
