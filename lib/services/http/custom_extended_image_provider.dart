// ignore_for_file: non_nullable_equals_parameter, depend_on_referenced_packages, implementation_imports
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui show Codec, ImmutableBuffer, instantiateImageCodec;

import 'package:extended_image_library/src/extended_image_provider.dart';
import 'package:extended_image_library/src/platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http_client_helper/http_client_helper.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/image_headers.dart';
import 'package:mangayomi/utils/avif.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:path/path.dart';
import 'package:extended_image_library/src/network/extended_network_image_provider.dart'
    as image_provider;

// NOTE: encoded image bytes are intentionally NOT cached in memory here.
// The on-disk cache plus Flutter's decoded imageCache already cover repeat
// loads; an extra encoded-bytes layer only added ~50MB of resident memory.

/// Last HTTP status for a cover URL that did not return 200.
final lastImageStatus = <String, int>{};

/// Cache metadata for LRU eviction
class _CacheMetadata {
  final String path;
  final int size;
  final DateTime lastAccessed;

  _CacheMetadata({
    required this.path,
    required this.size,
    required this.lastAccessed,
  });
}

/// Global cache manager
class _CacheManager {
  static const _maxCacheSize = 500 * 1024 * 1024; // 500MB
  static final Map<String, DateTime> _lastEvictionCheck = {};
  static const _evictionThrottleInterval = Duration(minutes: 10);
  static bool _isEvicting = false;

  static Future<int> getCacheSize(Directory cacheDir) async {
    if (!await cacheDir.exists()) return 0;

    int totalSize = 0;
    try {
      await for (final entity in cacheDir.list(recursive: true)) {
        if (entity is File) {
          totalSize += await entity.length();
        }
      }
    } catch (_) {}
    return totalSize;
  }

  /// Triggers cache eviction asynchronously in the background without blocking the UI
  static void evictOldestIfNeededThrottled(Directory cacheDir) {
    final now = DateTime.now();
    final lastCheck = _lastEvictionCheck[cacheDir.path];
    if (lastCheck != null &&
        now.difference(lastCheck) < _evictionThrottleInterval) {
      return;
    }
    _lastEvictionCheck[cacheDir.path] = now;
    unawaited(evictOldestIfNeeded(cacheDir));
  }

  static Future<void> evictOldestIfNeeded(Directory cacheDir) async {
    if (_isEvicting) return;
    _isEvicting = true;
    try {
      final size = await getCacheSize(cacheDir);
      if (size <= _maxCacheSize) return;

      // Collect all cache files with metadata
      final List<_CacheMetadata> files = [];
      await for (final entity in cacheDir.list(recursive: true)) {
        if (entity is File) {
          try {
            final stat = await entity.stat();
            final lastTime = stat.accessed.isAfter(stat.modified)
                ? stat.accessed
                : stat.modified;
            files.add(
              _CacheMetadata(
                path: entity.path,
                size: stat.size,
                lastAccessed: lastTime,
              ),
            );
          } catch (_) {}
        }
      }

      // Sort by last accessed/modified (oldest first)
      files.sort((a, b) => a.lastAccessed.compareTo(b.lastAccessed));

      // Delete until under limit
      int currentSize = size;
      for (final file in files) {
        if (currentSize <= _maxCacheSize) break;
        try {
          final f = File(file.path);
          if (await f.exists()) {
            await f.delete();
            currentSize -= file.size;
          }
        } catch (e) {
          if (kDebugMode) print('Failed to delete cache file: $e');
        }
      }
    } catch (e) {
      if (kDebugMode) print('Error during cache eviction: $e');
    } finally {
      _isEvicting = false;
    }
  }
}

class CustomExtendedNetworkImageProvider
    extends ImageProvider<image_provider.ExtendedNetworkImageProvider>
    with ExtendedImageProvider<image_provider.ExtendedNetworkImageProvider>
    implements image_provider.ExtendedNetworkImageProvider {
  /// Deduplication map for in-flight image downloads to prevent multiple concurrent HTTP GET requests for the same URL
  static final Map<String, Future<Uint8List?>> _inFlightRequests = {};

  /// When each recently failed bounded image may be asked for again. A
  /// failed image is dropped from the image cache, so every rebuild of a
  /// tile showing it would otherwise start another round of attempts at a
  /// host that does not answer, the tile empty all the while.
  static final Map<String, DateTime> _failedUntil = {};
  static const Duration _failureMemo = Duration(minutes: 2);

  /// Normalizes loopback proxy URLs (`http://127.0.0.1:<port>/image/<token>`)
  /// by stripping the dynamic port so deterministic proxy tokens hit the same
  /// disk cache entry across app restarts.
  static String normalizeCacheUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri != null &&
        (uri.host == '127.0.0.1' ||
            uri.host == 'localhost' ||
            uri.host == '::1') &&
        uri.path.startsWith('/image/')) {
      return 'http://127.0.0.1${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
    }
    return rawUrl;
  }

  /// The file [url] was downloaded to by a provider caching under
  /// [imageCacheFolderName], or null while it is not there.
  ///
  /// The provider's own place and name: the reader looking it up elsewhere,
  /// or under the raw url when the provider strips a loopback proxy's port,
  /// never found it, and so the page was decoded and encoded again.
  static Future<File?> findCachedFile(
    String url,
    String? imageCacheFolderName,
  ) async {
    final directory = await StorageProvider().getCacheDirectory(
      imageCacheFolderName,
    );
    final file = File(
      join(directory.path, keyToMd5(normalizeCacheUrl(url.trim()))),
    );
    return await file.exists() ? file : null;
  }

  /// Decode Base64 or URL-encoded data URI (e.g. data:image/gif;base64,...)
  static Uint8List? tryDecodeDataUri(String url) {
    if (!url.startsWith('data:')) return null;
    try {
      final commaIndex = url.indexOf(',');
      if (commaIndex != -1) {
        final headerPart = url.substring(0, commaIndex);
        final dataPart = url.substring(commaIndex + 1);
        if (headerPart.contains(';base64')) {
          return base64Decode(dataPart.replaceAll(RegExp(r'\s+'), ''));
        } else {
          return Uint8List.fromList(utf8.encode(Uri.decodeComponent(dataPart)));
        }
      }
    } catch (_) {}
    return null;
  }

  /// Creates an object that fetches the image at the given URL.
  ///
  /// The arguments must not be null.
  CustomExtendedNetworkImageProvider(
    this.url, {
    this.scale = 1.0,
    this.headers,
    this.cache = true,
    this.retries = 3,
    this.timeLimit,
    this.timeRetry = const Duration(milliseconds: 100),
    this.cacheKey,
    this.printError = true,
    this.cacheRawData = false,
    this.cancelToken,
    this.imageCacheName,
    this.imageCacheFolderName,
    this.cacheMaxAge = const Duration(days: 30),
    this.refreshCover = false,
    this.showCloudFlareError = false,
    this.sourceId,
    this.sourceName,
    this.sourceLang,
    this.resolvePhoto,
  });

  /// The name of [ImageCache], you can define custom [ImageCache] to store this provider.
  @override
  final String? imageCacheName;

  /// Whether cache raw data if you need to get raw data directly.
  /// For example, we need raw image data to edit,
  /// but [ui.Image.toByteData()] is very slow. So we cache the image
  /// data here.
  @override
  final bool cacheRawData;

  /// How long one attempt may wait for the server's answer; unbounded when
  /// null.
  @override
  final Duration? timeLimit;

  /// The time to retry to request
  @override
  final int retries;

  /// The time duration to retry to request
  @override
  final Duration timeRetry;

  /// Whether cache image to local
  @override
  final bool cache;

  /// The URL from which the image will be fetched.
  @override
  final String url;

  // La chiave di cache è la pagina stabile. Un indirizzo di lettura a
  // scadenza si richiede solo se la pagina non è più in cache.
  final Future<({Uri uri, Map<String, String> headers})> Function()?
  resolvePhoto;

  /// The scale to place in the [ImageInfo] object of the image.
  @override
  final double scale;

  /// The HTTP headers that will be used with [HttpClient.get] to fetch image from network.
  @override
  final Map<String, String>? headers;

  /// The token to cancel network request
  @override
  final CancellationToken? cancelToken;

  /// Custom cache key
  @override
  final String? cacheKey;

  /// print error
  @override
  final bool printError;

  /// The max duration to cache image.
  /// After this time the cache is expired and the image is reloaded.
  @override
  final Duration? cacheMaxAge;

  // Solo per le copertine: nei lettori le regole di scadenza non cambiano.
  final bool refreshCover;

  final bool showCloudFlareError;

  /// When set, image headers are requested for this exact URL.
  final int? sourceId;
  final String? sourceName;
  final String? sourceLang;

  final String? imageCacheFolderName;

  @override
  ImageStreamCompleter loadImage(
    image_provider.ExtendedNetworkImageProvider key,
    ImageDecoderCallback decode,
  ) {
    // Ownership of this controller is handed off to [_loadAsync]; it is that
    // method's responsibility to close the controller's stream when the image
    // has been loaded or an error is thrown.
    final StreamController<ImageChunkEvent> chunkEvents =
        StreamController<ImageChunkEvent>();

    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(
        key as CustomExtendedNetworkImageProvider,
        chunkEvents,
        decode,
      ),
      scale: key.scale,
      chunkEvents: chunkEvents.stream,
      debugLabel: key.url,
      informationCollector: () {
        return <DiagnosticsNode>[
          DiagnosticsProperty<ImageProvider>('Image provider', this),
          DiagnosticsProperty<image_provider.ExtendedNetworkImageProvider>(
            'Image key',
            key,
          ),
        ];
      },
    );
  }

  @override
  Future<CustomExtendedNetworkImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) {
    return SynchronousFuture<CustomExtendedNetworkImageProvider>(this);
  }

  @override
  Future<bool> evict({
    ImageCache? cache,
    ImageConfiguration configuration = ImageConfiguration.empty,
    bool includeLive = true,
  }) async {
    final String md5Key = cacheKey ?? keyToMd5(normalizeCacheUrl(url));
    try {
      final Directory cacheImagesDirectory = await StorageProvider()
          .createCacheDirectory(imageCacheFolderName);
      final File cacheFile = File(join(cacheImagesDirectory.path, md5Key));
      if (await cacheFile.exists()) {
        await cacheFile.delete();
      }
    } catch (_) {}
    return super.evict(
      cache: cache,
      configuration: configuration,
      includeLive: includeLive,
    );
  }

  @override
  Future<ui.Codec> instantiateImageCodec(
    Uint8List data,
    ImageDecoderCallback decode,
  ) async {
    try {
      return await super.instantiateImageCodec(data, decode);
    } catch (_) {
      if (!Platform.isIOS || !isAvifImage(data)) rethrow;
      final png = await decodeAvifToPng(data);
      return decode(await ui.ImmutableBuffer.fromUint8List(png));
    }
  }

  Future<ui.Codec> _loadAsync(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent> chunkEvents,
    ImageDecoderCallback decode,
  ) async {
    assert(key == this);
    if (key.url.startsWith('data:')) {
      final dataUriBytes = tryDecodeDataUri(key.url);
      if (dataUriBytes != null) {
        try {
          return await instantiateImageCodec(dataUriBytes, decode);
        } catch (e) {
          return Future<ui.Codec>.error(
            StateError('Failed to load data URI $url: $e'),
          );
        }
      }
    }

    final String md5Key = cacheKey ?? keyToMd5(normalizeCacheUrl(key.url));
    final failedUntil = _failedUntil[md5Key];
    if (failedUntil != null) {
      if (DateTime.now().isBefore(failedUntil)) {
        return Future<ui.Codec>.error(
          StateError('Failed to load $url recently; not retried yet.'),
        );
      }
      _failedUntil.remove(md5Key);
    }
    ui.Codec? result;
    // Kept so the final error, if any, says why instead of just "failed" —
    // both attempts below were previously swallowing the real exception.
    Object? lastError;
    if (cache) {
      try {
        final Uint8List? data = await _loadCache(key, chunkEvents, md5Key);
        if (data != null) {
          result = await instantiateImageCodec(data, decode);
        }
      } catch (e) {
        lastError = e;
        if (kDebugMode) {
          print(e);
        }
      }
    }

    // Without a cache file the cache path has already asked the network,
    // and a failed download comes back as null rather than an error: asking
    // again would only make a dead host take twice as long to give up. The
    // network is tried here when there is no cache, or when the cache path
    // itself failed (an unreadable file, a corrupt image).
    if (result == null && (!cache || lastError != null)) {
      try {
        final Uint8List? data = await _loadNetworkWithDeduplication(
          key,
          chunkEvents,
          md5Key,
        );
        if (data != null) {
          result = await instantiateImageCodec(data, decode);
        }
      } catch (e) {
        lastError = e;
        if (kDebugMode) {
          print(e);
        }
      }
    }

    //Failed to load
    if (result == null) {
      if (timeLimit != null) {
        _failedUntil[md5Key] = DateTime.now().add(_failureMemo);
      }
      //result = await ui.instantiateImageCodec(kTransparentImage);
      recordDiagnosis(
        kind: 'image',
        sourceName: sourceName,
        message:
            'Immagine non caricata: ${Uri.tryParse(url)?.host ?? ''}'
            '${lastImageStatus[url] == null ? '' : ' · HTTP ${lastImageStatus[url]}'}'
            '${lastError == null ? '' : ' · ${lastError.runtimeType}'}',
      );
      return Future<ui.Codec>.error(
        StateError(
          'Failed to load $url.${lastError != null ? ' Cause: $lastError' : ''}',
        ),
      );
    }

    return result;
  }

  /// Helper to deduplicate in-flight network downloads for non-cached or fallback requests
  Future<Uint8List?> _loadNetworkWithDeduplication(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent>? chunkEvents,
    String md5Key,
  ) async {
    final existingRequest = _inFlightRequests[md5Key];
    if (existingRequest != null) {
      return await existingRequest;
    }

    final future = _loadNetwork(key, chunkEvents);
    _inFlightRequests[md5Key] = future;
    try {
      return await future;
    } finally {
      _inFlightRequests.remove(md5Key);
    }
  }

  static final _lastRefresh = <String, DateTime>{};
  static final _waitingCovers = <Future<void> Function()>[];
  static int _activeRefreshes = 0;
  static final _samples = <String, DateTime>{};

  void _coverTiming(String origin, Duration elapsed, int size, [int? status]) {
    if (!refreshCover) return;
    final host = Uri.tryParse(url)?.host ?? '';
    final key = '$sourceId|$host|$origin|$status';
    final now = DateTime.now();
    final previous = _samples[key];
    if (previous != null && now.difference(previous).inSeconds < 30) return;
    if (_samples.length >= 128) _samples.remove(_samples.keys.first);
    _samples[key] = now;
    recordDiagnosis(
      kind: 'image',
      sourceName: sourceName,
      message:
          'Copertina · $origin · $host · ${elapsed.inMilliseconds} ms · $size byte'
          '${status == null ? '' : ' · HTTP $status'}',
    );
  }

  static void _startRefreshes() {
    while (_activeRefreshes < 2 && _waitingCovers.isNotEmpty) {
      final next = _waitingCovers.removeAt(0);
      _activeRefreshes++;
      unawaited(
        next().whenComplete(() {
          _activeRefreshes--;
          _startRefreshes();
        }),
      );
    }
  }

  // Non occupare la rete prima delle copertine prive di una copia. Una sola
  // rilettura per file, anche se è visibile in più punti della libreria.
  void _updateOldCover(File file, DateTime modified, String key) {
    final now = DateTime.now();
    final previous = _lastRefresh[file.path];
    if (_waitingCovers.length >= 24 ||
        (previous != null && now.difference(previous) < _failureMemo)) {
      return;
    }
    if (_lastRefresh.length >= 256) {
      _lastRefresh.remove(_lastRefresh.keys.first);
    }
    _lastRefresh[file.path] = now;
    _waitingCovers.add(() async {
      final replacement = File('${file.path}.nuova');
      try {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!await file.exists() || await file.lastModified() != modified) {
          return;
        }
        final fresh = await _loadNetworkWithDeduplication(this, null, key);
        if (fresh == null || fresh.isEmpty) return;
        // Non sostituire una copia valida con un errore HTML o un'immagine troncata.
        final codec = await ui.instantiateImageCodec(
          fresh,
          targetWidth: 8,
          targetHeight: 8,
          allowUpscaling: false,
        );
        try {
          (await codec.getNextFrame()).image.dispose();
        } finally {
          codec.dispose();
        }
        await replacement.writeAsBytes(fresh, flush: true);
        if (await file.exists() && await file.lastModified() == modified) {
          await replacement.rename(file.path);
        }
      } catch (_) {
        recordDiagnosis(
          kind: 'image',
          sourceName: sourceName,
          message: 'Copertina non aggiornata: conservata la copia locale.',
        );
      } finally {
        try {
          if (await replacement.exists()) await replacement.delete();
        } catch (_) {}
      }
    });
    _startRefreshes();
  }

  /// Get the image from cache folder with in-flight deduplication.
  Future<Uint8List?> _loadCache(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent>? chunkEvents,
    String md5Key,
  ) async {
    final Directory cacheImagesDirectory = await StorageProvider()
        .createCacheDirectory(imageCacheFolderName);
    Uint8List? data;
    final File cacheFile = File(join(cacheImagesDirectory.path, md5Key));

    final watch = Stopwatch()..start();
    if (await cacheFile.exists()) {
      if (key.cacheMaxAge != null) {
        final DateTime now = DateTime.now();
        final DateTime lastModified = await cacheFile.lastModified();
        final stale = now.difference(lastModified) > key.cacheMaxAge!;
        if (stale && !key.refreshCover) {
          try {
            await cacheFile.delete();
          } catch (_) {}
        } else {
          data = await cacheFile.readAsBytes();
          if (key.refreshCover) {
            _coverTiming(
              stale ? 'cache da aggiornare' : 'cache',
              watch.elapsed,
              data.length,
            );
            if (stale && data.isNotEmpty) {
              _updateOldCover(cacheFile, lastModified, md5Key);
            }
          } else {
            unawaited(cacheFile.setLastModified(now).catchError((_) {}));
          }
        }
      } else {
        data = await cacheFile.readAsBytes();
        unawaited(cacheFile.setLastModified(DateTime.now()).catchError((_) {}));
      }
      if (data != null && data.isEmpty) {
        data = null;
        try {
          await cacheFile.delete();
        } catch (_) {}
      }
    }

    // load from network with in-flight request coalescing
    if (data == null) {
      final existingRequest = _inFlightRequests[md5Key];
      if (existingRequest != null) {
        return await existingRequest;
      }

      final future = _loadNetwork(key, chunkEvents);
      _inFlightRequests[md5Key] = future;

      try {
        data = await future;
        if (data != null) {
          try {
            // cache image file
            await File(join(cacheImagesDirectory.path, md5Key))
                .writeAsBytes(data);
            // Evict old cache in background if needed (throttled)
            _CacheManager.evictOldestIfNeededThrottled(cacheImagesDirectory);
          } catch (_) {}
        }
      } finally {
        _inFlightRequests.remove(md5Key);
      }
    }

    return data;
  }

  /// Get the image from network.
  Future<Uint8List?> _loadNetwork(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent>? chunkEvents,
  ) async {
    if (key.url.startsWith('data:')) {
      return tryDecodeDataUri(key.url);
    }
    final watch = Stopwatch()..start();
    try {
      final photo = key.resolvePhoto == null ? null : await key.resolvePhoto!();
      final Uri resolved = photo?.uri ?? Uri.base.resolve(key.url);
      final StreamedResponse? response = await _tryGetResponse(
        resolved,
        photo?.headers,
      );

      if (response == null ||
          response.statusCode != HttpStatus.ok ||
          (refreshCover &&
              (response.headers['content-type'] ?? '').toLowerCase().contains(
                'text/html',
              ))) {
        if (response != null) {
          lastImageStatus[key.url] = response.statusCode;
          await response.stream.listen(null).cancel();
        }
        _coverTiming(
          'risposta non valida',
          watch.elapsed,
          0,
          response?.statusCode,
        );
        return null;
      }
      lastImageStatus.remove(key.url);

      final int total = response.contentLength ?? 0;
      final BytesBuilder bytesBuilder = BytesBuilder(copy: false);
      int received = 0;

      final stream = timeLimit == null
          ? response.stream
          : response.stream.timeout(timeLimit!);
      await for (final chunk in stream) {
        bytesBuilder.add(chunk);
        received += chunk.length;
        chunkEvents?.add(
          ImageChunkEvent(
            cumulativeBytesLoaded: received,
            expectedTotalBytes: total > 0 ? total : null,
          ),
        );
      }

      final Uint8List bytes = bytesBuilder.takeBytes();
      if (bytes.isEmpty) {
        return await Future<Uint8List>.error(
          StateError('Immagine vuota: ${key.url}'),
        );
      }

      _coverTiming('rete', watch.elapsed, bytes.length, response.statusCode);
      return bytes;
    } on OperationCanceledError catch (_) {
      if (kDebugMode) {
        print('User cancel request $url.');
      }
      return Future<Uint8List>.error(StateError('User cancel request $url.'));
    } catch (e) {
      if (kDebugMode) {
        print(
          key.resolvePhoto == null ? e : 'Foto non caricata (${e.runtimeType})',
        );
      }
    } finally {
      await chunkEvents?.close();
    }
    return null;
  }

  Future<StreamedResponse> _getResponse(
    Uri resolved,
    Map<String, String>? pageHeaders,
  ) async {
    // Optimize headers for better caching and compression
    // Le miniature esterne di SocialMediaGirls non richiedono intestazioni
    // del forum. Saltare il passaggio per QuickJS evita di riaprire la fonte
    // per ogni singola copertina dopo l'applicazione di un filtro.
    final externalCover =
        sourceId == socialMediaGirlsSourceId &&
        resolved.host != 'forums.socialmediagirls.com';
    final imageHeaders = sourceId == null || externalCover
        ? const <String, String>{}
        : imageHeadersForUrl(
            sourceId: sourceId,
            sourceName: sourceName,
            lang: sourceLang,
            url: resolved.toString(),
          );
    final optimizedHeaders = {
      if (!externalCover) ...?headers,
      if (!externalCover) ...?pageHeaders,
      ...imageHeaders,
      'Accept-Encoding': 'gzip, deflate, br',
      'Accept': 'image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8',
      'Connection': 'keep-alive',
    };

    var request = Request('GET', resolved);
    request.headers.addAll(optimizedHeaders);
    if (request.headers['User-Agent'] == 'Aidoku') {
      request.headers['User-Agent'] = settingsRepository.current.userAgent!;
    }
    StreamedResponse response = await MClient.init(
      showCloudFlareError: showCloudFlareError,
    ).send(request);

    // Cambiare client non corregge un URL rimosso, un accesso negato o un limite.
    if (response.statusCode >= 400 && response.statusCode < 500) {
      return response;
    }
    if (response.statusCode != HttpStatus.ok && !refreshCover) {
      await response.stream.listen(null).cancel();
      final retryRequest = Request('GET', resolved);
      retryRequest.headers.addAll(optimizedHeaders);
      final res = await MClient.init(
        reqcopyWith: {'useDartHttpClient': true},
        showCloudFlareError: showCloudFlareError,
      ).send(retryRequest);
      return res;
    }

    return response;
  }

  // Http get with cancel, exponential backoff retry
  Future<StreamedResponse?> _tryGetResponse(
    Uri resolved,
    Map<String, String>? pageHeaders,
  ) async {
    cancelToken?.throwIfCancellationRequested();

    int attempt = 0;
    while (attempt < retries) {
      try {
        // Bounded when a limit is set: a host that never answers otherwise
        // holds the image in its loading state for as long as the system's
        // own connection timeout, once per attempt.
        final response = _getResponse(resolved, pageHeaders);
        return await CancellationTokenSource.register(
          cancelToken,
          timeLimit == null ? response : response.timeout(timeLimit!),
        );
      } catch (e) {
        attempt++;
        if (attempt >= retries ||
            e is OperationCanceledError ||
            (timeLimit != null && e is TimeoutException)) {
          rethrow;
        }

        // Exponential backoff: 100ms, 200ms, 400ms, 800ms, etc.
        final backoffDelay = Duration(
          milliseconds: timeRetry.inMilliseconds * (1 << attempt),
        );

        if (kDebugMode) {
          print(
            'Retry attempt $attempt/$retries after ${backoffDelay.inMilliseconds}ms',
          );
        }

        await Future.delayed(backoffDelay);
        cancelToken?.throwIfCancellationRequested();
      }
    }

    return null;
  }

  @override
  bool operator ==(dynamic other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is CustomExtendedNetworkImageProvider &&
        url == other.url &&
        scale == other.scale &&
        cacheRawData == other.cacheRawData &&
        timeLimit == other.timeLimit &&
        cancelToken == other.cancelToken &&
        timeRetry == other.timeRetry &&
        cache == other.cache &&
        cacheKey == other.cacheKey &&
        //headers == other.headers &&
        retries == other.retries &&
        imageCacheName == other.imageCacheName &&
        refreshCover == other.refreshCover &&
        cacheMaxAge == other.cacheMaxAge;
  }

  @override
  int get hashCode => Object.hash(
    url,
    scale,
    cacheRawData,
    timeLimit,
    cancelToken,
    timeRetry,
    cache,
    cacheKey,
    //headers,
    retries,
    imageCacheName,
    cacheMaxAge,
    refreshCover,
  );

  @override
  String toString() => '$runtimeType("$url", scale: $scale)';

  @override
  /// Get network image data from cached
  Future<Uint8List?> getNetworkImageData({
    StreamController<ImageChunkEvent>? chunkEvents,
  }) async {
    if (url.startsWith('data:')) {
      return tryDecodeDataUri(url);
    }

    final String uId = cacheKey ?? keyToMd5(normalizeCacheUrl(url));

    if (cache) {
      return await _loadCache(this, chunkEvents, uId);
    }

    return await _loadNetworkWithDeduplication(this, chunkEvents, uId);
  }

  @override
  WebHtmlElementStrategy get webHtmlElementStrategy =>
      WebHtmlElementStrategy.fallback;
}
