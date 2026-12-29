import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/source_login.dart';
import 'package:mangayomi/utils/log/log.dart';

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
        completer.complete(message);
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
    sendPort?.send('dispose');
    isolate?.kill(priority: Isolate.immediate);
    await receiveSub?.cancel();
    receivePort?.close();
  }
}

class GetIsolateService {
  bool _isRunning = false;
  RootIsolateToken? _rootToken;
  final List<_IsolateWorker> _workers = [];
  final List<Completer<_IsolateWorker>> _pendingWorkers = [];
  static const int _poolSize = 4;

  Future<void> start() async {
    if (!_isRunning) {
      try {
        final rootToken = RootIsolateToken.instance!;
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
            if (message is Map<String, dynamic>) {
              final responsePort = message['responsePort'] as SendPort;
              try {
                final url = message['url'] as String?;
                final page = message['page'] as int?;
                final query = message['query'] as String?;
                final filterList = message['filterList'] as List?;
                final source = message['source'] as Source?;
                final proxyServer = message['proxyServer'] as String?;
                final serviceType = message['serviceType'] as String?;
                final useLoggerValue = message['useLogger'] as bool?;
                cfPort = message['cfPort'] as int;
                webviewBridgeToken =
                    message['webviewBridgeToken'] as String? ?? '';
                if (useLoggerValue != null) {
                  useLogger = useLoggerValue;
                }
                final result = await withExtensionService(
                  source!,
                  proxyServer ?? '',
                  (service) async {
                    switch (serviceType) {
                      case 'getDetail':
                        return await service.getDetail(url!);
                      case 'getPopular':
                        return await service.getPopular(
                          page!,
                          filters: filterList ?? const [],
                        );
                      case 'getLatestUpdates':
                        return await service.getLatestUpdates(
                          page!,
                          filters: filterList ?? const [],
                        );
                      case 'getEpisodes':
                        return await service.getEpisodes(
                          url!,
                          page ?? 1,
                          query,
                        );
                      case 'getForumPosts':
                        return await service.getForumPosts(
                          url!,
                          page ?? 1,
                          query,
                        );
                      case 'getWebViewUrl':
                        return service.getWebViewUrl(url!);
                      case 'getHomeSections':
                        return await service.getHomeSections();
                      case 'getSection':
                        return await service.getSection(
                          query ?? '',
                          page ?? 1,
                          filters: filterList ?? const [],
                        );
                      case 'getRelated':
                        return await service.getRelated(url!);
                      case 'getCover':
                        if (service is JsExtensionService) {
                          return await service.generatedCover(url!);
                        }
                        return null;
                      case 'getThumbnail':
                        if (service is JsExtensionService) {
                          return await service.generatedThumbnail(url!);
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
                        return await service.search(query!, page!, filterList!);
                      case 'getVideoList':
                        return await service.getVideoList(url!);
                      case 'getPageList':
                        return await service.getPageList(url!);
                      case 'getHtmlContent':
                        return await service.getHtmlContent(query ?? '', url!);
                      case 'getHeaders':
                        return Future.value(service.getHeaders());
                      case 'supportsLogin':
                        return Future.value(service.supportsLogin());
                      case 'loginFields':
                        return Future.value(service.loginFields());
                      case 'login':
                        return await service.login(
                          (message['fields'] as Map?)?.map(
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
              receivePort.close();
            }
          });
        });
  }

  Future<_IsolateWorker> _getAvailableWorker() async {
    if (!_isRunning) {
      throw Exception('Isolate service not running');
    }
    for (final worker in _workers) {
      if (!worker.isBusy) {
        worker.isBusy = true;
        return worker;
      }
    }
    final completer = Completer<_IsolateWorker>();
    _pendingWorkers.add(completer);
    return completer.future;
  }

  Future<void> _restartWorker(_IsolateWorker worker) async {
    final index = _workers.indexOf(worker);
    try {
      await worker.stop();
    } catch (_) {}
    final replacement = _IsolateWorker();
    final token = _rootToken;
    if (token != null) {
      try {
        await replacement.start(token);
      } catch (_) {}
    }
    if (index >= 0) {
      _workers[index] = replacement;
    } else {
      _workers.add(replacement);
    }
    _releaseWorker(replacement);
  }

  void _releaseWorker(_IsolateWorker worker) {
    worker.isBusy = false;
    if (_pendingWorkers.isNotEmpty) {
      final next = _pendingWorkers.removeAt(0);
      worker.isBusy = true;
      next.complete(worker);
    }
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
  }) async {
    final language = source?.sourceCodeLanguage;
    final runsInIsolate =
        language == SourceCodeLanguage.lnreader ||
        language == SourceCodeLanguage.javascript;
    Future<T> run() async {
      if (!runsInIsolate) {
        return withExtensionService(source!, proxyServer ?? '', (
          service,
        ) async {
          switch (serviceType) {
            case 'getDetail':
              return (await service.getDetail(url!)) as T;
            case 'getPopular':
              return (await service.getPopular(
                page!,
                filters: filterList ?? const [],
              )) as T;
            case 'getLatestUpdates':
              return (await service.getLatestUpdates(
                page!,
                filters: filterList ?? const [],
              )) as T;
            case 'getEpisodes':
              return (await service.getEpisodes(url!, page ?? 1, query)) as T;
            case 'getForumPosts':
              return (await service.getForumPosts(url!, page ?? 1, query)) as T;
            case 'getWebViewUrl':
              return service.getWebViewUrl(url!) as T;
            case 'getHomeSections':
              return (await service.getHomeSections()) as T;
            case 'getSection':
              return (await service.getSection(
                query ?? '',
                page ?? 1,
                filters: filterList ?? const [],
              )) as T;
            case 'getRelated':
              return (await service.getRelated(url!)) as T;
            case 'getCover':
              if (service is JsExtensionService) {
                return (await service.generatedCover(url!)) as T;
              }
              return null as T;
            case 'getThumbnail':
              if (service is JsExtensionService) {
                return (await service.generatedThumbnail(url!)) as T;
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
              return (await service.search(query!, page!, filterList!)) as T;
            case 'getVideoList':
              return (await service.getVideoList(url!)) as T;
            case 'getPageList':
              return (await service.getPageList(url!)) as T;
            case 'getHtmlContent':
              return (await service.getHtmlContent(query ?? '', url!)) as T;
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
          const Duration(seconds: 40),
          onTimeout: () =>
              throw Exception('${source.name ?? 'This source'} timed out'),
        );
      }
      if (!_isRunning) {
        await start();
      }

      final worker = await _getAvailableWorker();
      final responsePort = ReceivePort();
      final completer = Completer<T>();
      late final StreamSubscription sub;

      final timer = Timer(const Duration(seconds: 40), () {
        if (!completer.isCompleted) {
          sub.cancel();
          responsePort.close();
          // A hung extension must not keep this worker, or the next source
          // waits behind it and the app looks frozen.
          unawaited(_restartWorker(worker));
          completer.completeError('${source?.name ?? 'This source'} timed out');
        }
      });

      sub = responsePort.listen((response) {
        timer.cancel();
        sub.cancel();
        responsePort.close();
        _releaseWorker(worker);
        if (response is Map<String, dynamic>) {
          if (response['success'] == true) {
            completer.complete(response['data'] as T);
          } else {
            completer.completeError(response['error']);
          }
        } else {
          completer.completeError('Invalid isolate response: $response');
        }
      });

      try {
        worker.sendPort!.send({
          'url': ?url,
          'page': ?page,
          'query': ?query,
          'filterList': ?filterList,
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
        _releaseWorker(worker);
        completer.completeError(e);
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

  Future<void> stop() async {
    if (!_isRunning) {
      return;
    }

    for (final worker in _workers) {
      await worker.stop();
    }
    _workers.clear();
    for (final pending in _pendingWorkers) {
      if (!pending.isCompleted) {
        pending.completeError(StateError('Isolate service stopped'));
      }
    }
    _pendingWorkers.clear();
    _isRunning = false;
  }
}

final getIsolateService = GetIsolateService();

/// Set by the UI isolate. The worker isolate leaves this null.
Future<bool> Function(Source source, Object error)? userVerificationHandler;
