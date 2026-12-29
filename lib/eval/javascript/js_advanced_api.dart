import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/app_build.dart';
import 'package:mangayomi/services/extension_cache.dart';

/// Optional APIs a source can call: capability flags and a small cache.
void installJsAdvancedApi(JavascriptRuntime runtime, Source source) {
  final sourceId = source.id ?? 0;
  runtime.onMessage('cache_get', (dynamic args) {
    return extensionCache.get(sourceId, '${args[0]}');
  });
  runtime.onMessage('cache_set', (dynamic args) {
    final ttlMs = args.length > 2 ? (args[2] as num?)?.toInt() : null;
    extensionCache.set(
      sourceId,
      '${args[0]}',
      '${args[1]}',
      ttl: ttlMs == null ? null : Duration(milliseconds: ttlMs),
    );
    return null;
  });
  runtime.onMessage('cache_remove', (dynamic args) {
    extensionCache.remove(sourceId, '${args[0]}');
    return null;
  });
  runtime.onMessage('cache_clear', (dynamic args) {
    extensionCache.clear(sourceId);
    return null;
  });

  final os = Platform.operatingSystem;
  runtime.evaluate('''
globalThis.mangayomi = {
  apiVersion: $appApiVersion,
  appVersion: "$appVersionName",
  build: $appBuildNumber,
  os: ${jsonEncode(os)},
  features: [
    "polyfills",
    "http",
    "filtersOnLists",
    "episodes",
    "webview",
    "homeSections",
    "cache",
    "imageHeaders",
    "login",
    "related",
    "partialEpisodes",
    "stableEpisodeIds",
    "dependentFilters",
    "forumPosts"
  ],
  has: function (name) {
    return this.features.indexOf(name) >= 0;
  },
  cache: {
    get: function (key) {
      return sendMessage("cache_get", JSON.stringify([key]));
    },
    set: function (key, value, ttlMs) {
      return sendMessage("cache_set", JSON.stringify([key, String(value), ttlMs || 0]));
    },
    remove: function (key) {
      return sendMessage("cache_remove", JSON.stringify([key]));
    },
    clear: function () {
      return sendMessage("cache_clear", JSON.stringify([]));
    }
  }
};
''');
}
