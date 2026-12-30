import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/app_build.dart';
import 'package:mangayomi/services/extension_cache.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/services/photo_filter.dart' show gofileSourceId;

/// Optional APIs a source can call: capability flags and a small cache.
void installJsAdvancedApi(
  JavascriptRuntime runtime,
  Source source, {
  String? Function()? currentEntry,
  String? Function()? resumeCursor,
}) {
  final sourceId = source.id ?? 0;
  // Nessuna interrogazione arbitraria della libreria da parte del codice esterno.
  bool matches(dynamic args) =>
      source.id != null &&
      args is List &&
      args.isNotEmpty &&
      args[0] is String &&
      args[0] != '' &&
      args[0] == currentEntry?.call();
  runtime.onMessage(
    'entry_saved',
    (dynamic args) =>
        matches(args) &&
        mangaRepository.inSourceLibrary(sourceId, args[0] as String),
  );
  runtime.onMessage(
    'entry_cursor',
    (dynamic args) => matches(args) ? resumeCursor?.call() : null,
  );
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
    "forumPosts",
    "browserVerification",
    "forumCursor",
    "episodesAutoContinue",
    "isInLibrary",
    "episodeResume",
    "albumPhotos",
    ${sourceId == gofileSourceId ? '"albumReader",' : ''}
    ${isMediaForum(sourceId) ? '"forumMedia",' : ''}
    "forumFolders",
    "forumPreviews"
  ],
  has: function (name) {
    return this.features.indexOf(name) >= 0;
  },
  isInLibrary: function (url) {
    return sendMessage("entry_saved", JSON.stringify([url])) === true;
  },
  episodeResume: function (url) {
    return sendMessage("entry_cursor", JSON.stringify([url])) || null;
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
// Il risultato di evaluate non deve trattenere le funzioni di mangayomi.
void 0;
''');
}
