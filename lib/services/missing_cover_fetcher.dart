import 'dart:async';

import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/isolate_service.dart';

/// Fills in covers that a Popular, Latest, or Search list left empty.
///
/// Detail calls are cached per source and link, and only two run at a time so
/// opening a grid does not stampede the source.
class MissingCoverFetcher {
  MissingCoverFetcher({
    Future<String?> Function(Source source, String link)? loadCover,
    this.maxConcurrent = 2,
  }) : _loadCover = loadCover ?? _loadCoverFromDetail;

  final Future<String?> Function(Source source, String link) _loadCover;
  final int maxConcurrent;
  final Map<String, String> _cache = {};
  final Set<String> _inFlight = {};
  int _active = 0;
  final List<_CoverJob> _queue = [];

  static String cacheKey(Source source, String link) =>
      '${source.id ?? source.name}|$link';

  String? cached(Source source, String link) => _cache[cacheKey(source, link)];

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
    if (_inFlight.add(key)) {
      _queue.add(_CoverJob(source, link, key, onCover));
      _pump();
    }
    return null;
  }

  void _pump() {
    while (_active < maxConcurrent && _queue.isNotEmpty) {
      final job = _queue.removeAt(0);
      _active++;
      unawaited(_run(job));
    }
  }

  Future<void> _run(_CoverJob job) async {
    try {
      final cover = (await _loadCover(job.source, job.link))?.trim() ?? '';
      if (cover.isNotEmpty) {
        _cache[job.key] = cover;
        job.onCover(job.link, cover);
      }
    } catch (_) {
      // A missing cover stays missing. The grid keeps the title.
    } finally {
      _inFlight.remove(job.key);
      _active--;
      _pump();
    }
  }
}

class _CoverJob {
  _CoverJob(this.source, this.link, this.key, this.onCover);

  final Source source;
  final String link;
  final String key;
  final void Function(String link, String imageUrl) onCover;
}

Future<String?> _loadCoverFromDetail(Source source, String link) async {
  try {
    final generated = await getIsolateService.get<String?>(
      url: link,
      source: source,
      serviceType: 'getCover',
    );
    if (generated != null && generated.trim().isNotEmpty) return generated;
  } catch (_) {}
  final detail = await getIsolateService.get<MManga>(
    url: link,
    source: source,
    serviceType: 'getDetail',
  );
  return detail.imageUrl;
}

final missingCoverFetcher = MissingCoverFetcher();
