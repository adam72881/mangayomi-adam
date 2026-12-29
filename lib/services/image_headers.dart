import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/utils/utils.dart';

final _imageHeaderCache = <String, Map<String, String>>{};

/// Headers for one image URL. The extension receives the real URL.
///
/// Results are cached per source version and URL so a grid does not start a
/// runtime for every tile after the first.
Map<String, String> imageHeadersForUrl({
  required int? sourceId,
  required String? sourceName,
  required String? lang,
  required String url,
}) {
  if (url.trim().isEmpty || sourceId == null) return const {};
  final source = getSource(lang ?? '', sourceName ?? '', sourceId, installedOnly: true);
  if (source == null) return const {};
  return imageHeadersForSource(source, url);
}

Map<String, String> imageHeadersForSource(Source source, String url) {
  final key =
      '${source.id}|${source.version}|${source.sourceCode?.hashCode}|$url';
  final cached = _imageHeaderCache[key];
  if (cached != null) return cached;
  try {
    final service = getCachedExtensionService(source, '');
    final headers = service.getImageHeaders(url);
    _imageHeaderCache[key] = headers;
    if (_imageHeaderCache.length > 400) {
      _imageHeaderCache.remove(_imageHeaderCache.keys.first);
    }
    return headers;
  } catch (_) {
    return const {};
  }
}

void clearImageHeaderCache(int? sourceId) {
  if (sourceId == null) return;
  _imageHeaderCache.removeWhere((key, _) => key.startsWith('$sourceId|'));
}
