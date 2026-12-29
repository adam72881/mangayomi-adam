import 'dart:async';

import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/isolate_service.dart';

/// Fills in covers that a Popular, Latest, or Search list left empty.
///
/// Detail calls are cached per source and link, including misses, and only
/// two run at a time. They use background isolate priority so a tap, a chip,
/// or another source is never queued behind them. Leaving or reloading the
/// browse page cancels whatever is still in flight. This path never writes
/// the database, so it cannot stall [pushToMangaReaderDetail].
class MissingCoverFetcher {
  MissingCoverFetcher({
    Future<String?> Function(
      Source source,
      String link,
      IsolateCancelToken cancelToken,
    )?
    loadCover,
    this.maxConcurrent = 2,
  }) : _loadCover = loadCover ?? _loadCoverFromDetail;

  final Future<String?> Function(
    Source source,
    String link,
    IsolateCancelToken cancelToken,
  )
  _loadCover;
  final int maxConcurrent;
  final Map<String, String> _cache = {};
  final Set<String> _misses = {};
  final Set<String> _inFlight = {};
  int _active = 0;
  int _generation = 0;
  final List<_CoverJob> _queue = [];
  IsolateCancelToken _cancelToken = IsolateCancelToken();

  static String cacheKey(Source source, String link) =>
      '${source.id ?? source.name}|$link';

  String? cached(Source source, String link) => _cache[cacheKey(source, link)];

  bool missed(Source source, String link) =>
      _misses.contains(cacheKey(source, link));

  /// Drop queued and in-flight work for the page that just left or reloaded.
  /// Cached covers and misses stay, so the next visit does not stampede again.
  void cancelPending() {
    _generation++;
    _cancelToken.cancel();
    _cancelToken = IsolateCancelToken();
    _queue.clear();
    _inFlight.clear();
  }

  /// Returns a cover already known for [manga], otherwise starts a background
  /// fetch and calls [onCover] when it arrives.
  String? coverFor(
    Source source,
    MManga manga, {
    required void Function(String link, String imageUrl) onCover,
  }) {
    final existing = manga.imageUrl?.trim() ?? '';
    if (existing.isNotEmpty) return existing;
    final link = manga.link?.trim() ?? '';
    if (link.isEmpty) return null;
    final key = cacheKey(source, link);
    final cachedCover = _cache[key];
    if (cachedCover != null) return cachedCover;
    if (_misses.contains(key)) return null;
    if (_inFlight.add(key)) {
      _queue.add(
        _CoverJob(source, link, key, onCover, _generation, _cancelToken),
      );
      _pump();
    }
    return null;
  }

  void _pump() {
    while (_active < maxConcurrent && _queue.isNotEmpty) {
      final job = _queue.removeAt(0);
      if (job.generation != _generation) {
        _inFlight.remove(job.key);
        continue;
      }
      _active++;
      unawaited(_run(job));
    }
  }

  Future<void> _run(_CoverJob job) async {
    try {
      if (job.generation != _generation) return;
      final cover =
          (await _loadCover(job.source, job.link, job.cancelToken))?.trim() ??
          '';
      if (job.generation != _generation) return;
      if (cover.isNotEmpty) {
        _cache[job.key] = cover;
        job.onCover(job.link, cover);
      } else {
        _misses.add(job.key);
      }
    } catch (_) {
      if (job.generation == _generation) {
        _misses.add(job.key);
      }
    } finally {
      _inFlight.remove(job.key);
      _active--;
      _pump();
    }
  }

  IsolateCancelToken get cancelToken => _cancelToken;
}

class _CoverJob {
  _CoverJob(
    this.source,
    this.link,
    this.key,
    this.onCover,
    this.generation,
    this.cancelToken,
  );

  final Source source;
  final String link;
  final String key;
  final void Function(String link, String imageUrl) onCover;
  final int generation;
  final IsolateCancelToken cancelToken;
}

Future<String?> _loadCoverFromDetail(
  Source source,
  String link,
  IsolateCancelToken token,
) async {
  if (token.isCancelled) return null;
  try {
    final generated = await getIsolateService.get<String?>(
      url: link,
      source: source,
      serviceType: 'getCover',
      priority: IsolateCallPriority.background,
      cancelToken: token,
    );
    if (generated != null && generated.trim().isNotEmpty) return generated;
  } on IsolateCallCancelled {
    return null;
  } catch (_) {}
  if (token.isCancelled) return null;
  try {
    final detail = await getIsolateService.get<MManga>(
      url: link,
      source: source,
      serviceType: 'getDetail',
      priority: IsolateCallPriority.background,
      cancelToken: token,
    );
    return detail.imageUrl;
  } on IsolateCallCancelled {
    return null;
  }
}

final missingCoverFetcher = MissingCoverFetcher();
