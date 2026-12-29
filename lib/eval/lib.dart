import 'dart:async';

import 'package:mangayomi/eval/interface.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/extension_cache.dart';
import 'package:mangayomi/services/image_headers.dart';
import 'package:mangayomi/services/forum/forum_page_cache.dart';
import 'package:mangayomi/services/listing_page_cache.dart';
import 'package:mangayomi/services/source_call_timeout.dart';

import 'dart/service.dart';
import 'javascript/service.dart';
import 'mihon/service.dart';
import 'lnreader/service.dart';
import 'aidoku/service.dart';

ExtensionService getExtensionService(Source source, String androidProxyServer) {
  return switch (source.sourceCodeLanguage) {
    SourceCodeLanguage.dart => DartExtensionService(source),
    SourceCodeLanguage.javascript => JsExtensionService(source),
    SourceCodeLanguage.mihon => MihonExtensionService(
      source,
      androidProxyServer,
    ),
    SourceCodeLanguage.lnreader => LNReaderExtensionService(source),
    SourceCodeLanguage.aidoku => AidokuExtensionService(source),
  };
}

/// Creating an extension service evaluates the entire extension source, which
/// is far too slow for UI-thread paths (headers, filters, preferences, ...).
/// This keeps a small pool of live services keyed by source version so those
/// paths pay the spin-up cost once. Returned instances are shared — callers
/// must NOT dispose them; evicted instances are disposed here.
const _cachedServiceLimit = 6;
final _serviceCache = <String, ExtensionService>{};

ExtensionService getCachedExtensionService(
  Source source,
  String androidProxyServer,
) {
  final key =
      '${source.id}|${source.version}|${source.sourceCode?.hashCode}|$androidProxyServer';
  final cached = _serviceCache.remove(key);
  if (cached != null) {
    _serviceCache[key] = cached; // re-insert as most recently used
    return cached;
  }
  final service = getExtensionService(source, androidProxyServer);
  _serviceCache[key] = service;
  if (_serviceCache.length > _cachedServiceLimit) {
    _serviceCache.remove(_serviceCache.keys.first)?.dispose();
  }
  return service;
}

/// Drops live runtimes and listing cache for one extension so the next call
/// loads the code that was just installed.
void reloadExtensionRuntime(int? sourceId) {
  if (sourceId == null) return;
  final stale = _serviceCache.keys
      .where((key) => key.startsWith('$sourceId|'))
      .toList();
  for (final key in stale) {
    _serviceCache.remove(key)?.dispose();
  }
  listingPageCache.clearSource(sourceId);
  extensionCache.clear(sourceId);
  clearImageHeaderCache(sourceId);
  forumPageCache.clearSource(sourceId);
}

Future<T> withExtensionService<T>(
  Source source,
  String proxyServer,
  Future<T> Function(ExtensionService service) action,
) async {
  final service = getExtensionService(source, proxyServer);
  final future = action(service);
  try {
    return await future.timeout(sourceCallTimeout);
  } on TimeoutException {
    // `.timeout` does not cancel the source call. Dispose the runtime so the
    // JS engine, timers, and HTTP clients cannot keep running after the
    // reader has already been told the source timed out.
    cancelAllExtensionHttp();
    service.dispose();
    unawaited(future.then((_) {}, onError: (_) {}));
    throw Exception('${source.name ?? 'This source'} timed out');
  } finally {
    service.dispose();
  }
}
