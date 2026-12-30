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
import 'package:mangayomi/utils/log/log.dart';

export 'package:mangayomi/services/isolate_cancel.dart';

class _IsolateData {
  final SendPort sendPort;
  final RootIsolateToken rootIsolateToken;

  _IsolateData({required this.sendPort, required this.rootIsolateToken});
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
    isolate = await Isolate.spawn(
      GetIsolateService._getIsolateServiceEntryPoint,
      _IsolateData(
        sendPort: receivePort!.sendPort,
        rootIsolateToken: rootToken,
      ),
    );

    final completer = Completer<SendPort>();
    receiveSub = receivePort!.listen((message) {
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
          print(message.replaceFirst('LoggerLevel.warning:', ''));
        }
      }
    });

    sendPort = await completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => throw StateError('Isolate handshake timed out'),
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
    isBusy = false;
  }
}

class GetIsolateService {
  bool _isRunning = false;
  RootIsolateToken? _rootToken;
  final List<_IsolateWorker> _workers = [];
  final IsolatePoolScheduler _scheduler = IsolatePoolScheduler();
  static const int _poolSize = 4;

  Future<void> start() async {
    if (!_isRunning) {
      try {
        final rootToken = RootIsolateToken.instance;
        if (rootToken == null) {
          throw StateError('Isolate root token is not available');
        }
        _rootToken = rootToken;
        for (int i = 0; i < _poolSize; i++) {
          final worker = _IsolateWorker();
          await worker.start(rootToken);
          _workers.add(worker);
        }
        _isRunning = true;
      } catch (_) {
        await stop();
      }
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
          isolateData.sendPort.send(receivePort.sendPort);
          receivePort.listen((message) async {
            if (message is Map) {
              final map = Map<String, dynamic>.from(message);
              if (map['cancel'] == true) {
                cancelAllExtensionHttp();
                return;
              }
              final invalidateSourceId = map['invalidateSourceId'];
              if (invalidateSourceId is int) {
                extensionCache.clear(invalidateSourceId);
                return;
              }
              final responsePort = map['responsePort'] as SendPort?;
              if (responsePort == null) return;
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
                  throw StateError('Source call is missing its source');
                }
                final result = await withExtensionService(
                  source,
                  proxyServer ?? '',
                  (service) async {
                    switch (serviceType) {
                      case 'getDetail':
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
                        throw Exception('Unknown service type: $serviceType');
                    }
                  },
                );
                responsePort.send({'success': true, 'data': result});
              } catch (e) {
                responsePort.send({'success': false, 'error': e.toString()});
              } finally {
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
      throw Exception('Isolate service not running');
    }
    await _scheduler.acquire(priority, cancelToken: cancelToken);
    try {
      for (final worker in _workers) {
        if (!worker.isBusy) {
          if (!worker.isAlive) {
            await _restartWorker(worker, releaseScheduler: false);
          }
          if (!worker.isAlive) {
            throw StateError('Isolate worker failed to start');
          }
          worker.isBusy = true;
          worker.priority = priority;
          return worker;
        }
      }
      // Scheduler granted a slot, so a worker must be free unless one died
      // while marked busy. Repair and take the first live worker.
      for (var i = 0; i < _workers.length; i++) {
        final worker = _workers[i];
        if (!worker.isAlive) {
          await _restartWorker(worker, releaseScheduler: false);
        }
        if (worker.isAlive && !worker.isBusy) {
          worker.isBusy = true;
          worker.priority = priority;
          return worker;
        }
      }
      throw StateError('No isolate worker is available');
    } catch (error) {
      _scheduler.release(priority);
      rethrow;
    }
  }

  Future<void> _restartWorker(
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
    if (index >= 0) {
      _workers[index] = replacement;
    } else {
      _workers.add(replacement);
    }
    if (releaseScheduler) {
      replacement.isBusy = false;
      _scheduler.release(priority);
    }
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
    Future<T> run() async {
      if (!runsInIsolate) {
        if (source == null) {
          throw StateError('Source call is missing its source');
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
              throw Exception('Unknown service type: $serviceType');
          }
        }).timeout(
          sourceCallHostTimeout,
          onTimeout: () =>
              throw Exception('${source.name ?? 'This source'} timed out'),
        );
      }
      if (!_isRunning) {
        await start();
      }

      final worker = await _getAvailableWorker(priority, cancelToken);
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

      final timer = Timer(sourceCallHostTimeout, () {
        if (!completer.isCompleted) {
          sub.cancel();
          responsePort.close();
          // The worker already had sourceCallTimeout to dispose its runtime.
          // If it still has not answered, replace it so the next source is
          // not stuck behind a dead SendPort.
          finishWorker(restart: true);
          completer.completeError(
            Exception('${source?.name ?? 'This source'} timed out'),
          );
        }
      });

      void cancelCall() {
        if (completer.isCompleted) return;
        try {
          worker.sendPort?.send({'cancel': true});
        } catch (_) {}
        Timer(sourceCallCancelGrace, () {
          if (released) return;
          timer.cancel();
          sub.cancel();
          responsePort.close();
          finishWorker(restart: true);
          if (!completer.isCompleted) {
            completer.completeError(const IsolateCallCancelled());
          }
        });
      }

      cancelToken?.onCancel(cancelCall);

      sub = responsePort.listen((response) {
        timer.cancel();
        sub.cancel();
        responsePort.close();
        finishWorker(restart: false);
        if (completer.isCompleted) return;
        if (cancelToken?.isCancelled ?? false) {
          completer.completeError(const IsolateCallCancelled());
          return;
        }
        if (response is Map) {
          final map = Map<String, dynamic>.from(response);
          if (map['success'] == true) {
            completer.complete(map['data'] as T);
          } else {
            completer.completeError(
              Exception('${map['error'] ?? 'Source call failed'}'),
            );
          }
        } else {
          completer.completeError(
            Exception('Invalid isolate response: $response'),
          );
        }
      });

      try {
        final port = worker.sendPort;
        if (port == null) {
          throw StateError('Isolate worker is not running');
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
          'useLogger': ?useLogger,
          'cfPort': cfPort,
          'webviewBridgeToken': webviewBridgeToken,
          'fields': ?fields,
        });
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
    try {
      return await retryAfterLogin(sourceForLogin, run);
    } catch (error) {
      if (error is IsolateCallCancelled) rethrow;
      if (!error.toString().toUpperCase().contains('NEEDS_USER_VERIFICATION')) {
        rethrow;
      }
      final handler = userVerificationHandler;
      if (handler == null) rethrow;
      final verified = await handler(sourceForLogin, error);
      if (!verified) rethrow;
      return await run();
    }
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

    for (final worker in _workers) {
      await worker.stop();
    }
    _workers.clear();
    _isRunning = false;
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
