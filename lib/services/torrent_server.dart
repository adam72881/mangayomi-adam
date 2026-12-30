import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/torrent_status.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/ffi/torrent_server_ffi.dart' as libmtorrentserver_ffi;
import 'package:mangayomi/utils/platform_utils.dart';

String _buildQueryString(Map<String, List<String>> parameters) {
  final segments = <String>[];
  parameters.forEach((key, values) {
    for (final value in values) {
      segments.add(
        '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent(value)}',
      );
    }
  });
  return segments.join('&');
}

List<String> _normalizeHttpUrls(Iterable<String> values) {
  final normalized = <String>[];
  final seen = <String>{};
  for (final value in values) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) continue;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) continue;
    if (uri.scheme != 'http' && uri.scheme != 'https') continue;
    final normalizedValue = uri.toString();
    if (seen.add(normalizedValue)) {
      normalized.add(normalizedValue);
    }
  }
  return normalized;
}

(List<String>, List<String>) _extractMagnetFallbacks(String magnetUrl) {
  final uri = Uri.tryParse(magnetUrl);
  if (uri == null || uri.scheme != 'magnet') {
    return (const [], const []);
  }

  final sources = _normalizeHttpUrls([
    ...uri.queryParametersAll['xs'] ?? const [],
    ...uri.queryParametersAll['as'] ?? const [],
  ]);
  final webseeds = _normalizeHttpUrls(uri.queryParametersAll['ws'] ?? const []);
  return (sources, webseeds);
}

List<String> _mergeTorrentFallbacks(
  Iterable<String> base,
  Iterable<String> discovered,
) {
  return _normalizeHttpUrls([...base, ...discovered]);
}

String _normalizeInfoHash(String hash) =>
    MTorrentServer.normalizeInfoHash(hash);

// Il motore risponde 504 dopo 30 s se i peer non hanno ancora fornito
// i metadati. Il torrent è già registrato: richiedere solo la sua playlist
// per identificativo (il server attende altri 10 s), non riaprire il magnet.
Future<String> readTorrentPlaylist({
  required Uri url,
  required String? infoHash,
  required Future<Response> Function(Uri) read,
  bool Function()? cancelled,
}) async {
  var next = url;
  for (var attempt = 0; ; attempt++) {
    if (cancelled?.call() == true) {
      throw Exception('Apertura torrent annullata.');
    }
    final Response response;
    try {
      response = await read(next)
          .timeout(Duration(seconds: attempt == 0 ? 36 : 14));
    } on TimeoutException {
      throw Exception('Il motore torrent non ha risposto in tempo. Riprova.');
    }
    if (cancelled?.call() == true) {
      throw Exception('Apertura torrent annullata.');
    }
    if (response.statusCode == 200) {
      final playlist = utf8
          .decode(response.bodyBytes, allowMalformed: true)
          .trim();
      if (!playlist.startsWith('#EXTM3U')) {
        throw Exception(
          'Il motore torrent ha restituito un elenco non valido.',
        );
      }
      return playlist;
    }
    if (response.statusCode != 504) {
      throw Exception(
        'Il motore torrent non ha aperto il contenuto (HTTP ${response.statusCode}).',
      );
    }
    if (attempt >= 6 ||
        infoHash == null ||
        !RegExp(r'^[a-f0-9]{40}$').hasMatch(infoHash)) {
      throw Exception(
        'Torrent: i peer non hanno fornito i metadati. Riprova più tardi.',
      );
    }
    next = url.replace(queryParameters: {'infohash': infoHash});
  }
}

List<String> activeTorrentHashes(Object? data) {
  final rows = data is Map ? (data['Torrents'] ?? data['torrents']) : data;
  if (rows is! List) return [];
  return [
    for (final item in rows.whereType<Map>())
      if ((item['InfoHash'] ?? item['infoHash']) case final String hash)
        _normalizeInfoHash(hash),
  ];
}

class MTorrentServer {
  static String normalizeInfoHash(String hash) {
    final clean = hash.trim();
    if (clean.length == 40) return clean.toLowerCase();
    if (clean.length == 32) {
      const base32Chars = 'abcdefghijklmnopqrstuvwxyz234567';
      final lower = clean.toLowerCase();
      int buffer = 0;
      int bitsLeft = 0;
      final bytes = <int>[];
      for (int i = 0; i < lower.length; i++) {
        final val = base32Chars.indexOf(lower[i]);
        if (val < 0) return clean;
        buffer = (buffer << 5) | val;
        bitsLeft += 5;
        if (bitsLeft >= 8) {
          bitsLeft -= 8;
          bytes.add((buffer >> bitsLeft) & 0xFF);
        }
      }
      if (bytes.length == 20) {
        return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      }
    }
    return clean;
  }

  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
  Future<bool> removeTorrent(String? inforHash) async {
    if (inforHash == null || inforHash.isEmpty) return false;
    final cleanHash = normalizeInfoHash(inforHash);
    try {
      final res = await http
          .delete(Uri.parse("$_baseUrl/torrent/remove?infohash=$cleanHash"))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 || res.statusCode == 202) {
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<List<String>?> _activeSnapshot() async {
    try {
      final res = await http
          .get(Uri.parse("$_baseUrl/torrent/torrents"))
          .timeout(const Duration(seconds: 4));
      // Il motore locale usa 404 per l'elenco vuoto. Un timeout, invece,
      // non dimostra che un altro lettore non stesse già usando il torrent.
      if (res.statusCode == 404) return [];
      if (res.statusCode != 200) return null;
      final payload = jsonDecode(res.body);
      final rows = payload is Map
          ? payload['Torrents'] ?? payload['torrents']
          : payload;
      if (rows is! List) return null;
      final hashes = activeTorrentHashes(rows);
      return hashes.length == rows.length ? hashes : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> getActiveTorrents() async =>
      await _activeSnapshot() ?? [];

  Future<void> removeAllTorrents() async {
    try {
      final torrents = await getActiveTorrents();
      for (final hash in torrents) {
        await removeTorrent(hash);
      }
    } catch (_) {}
  }

  Future<bool> check() async {
    if (_baseUrl == "http://127.0.0.1:0") return false;
    try {
      final res = await http
          .get(Uri.parse("$_baseUrl/"))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<String> getInfohash(
    String url,
    bool isFilePath, {
    List<String> sources = const [],
    List<String> webseeds = const [],
  }) async {
    try {
      final torrentByte = isFilePath
          ? File(url).readAsBytesSync()
          : (await http.get(Uri.parse(url))).bodyBytes;
      var request = MultipartRequest(
        'POST',
        Uri.parse('$_baseUrl/torrent/add'),
      );

      request.files.add(
        MultipartFile.fromBytes('file', torrentByte, filename: 'file.torrent'),
      );
      request.fields.addAll({
        for (final source in sources) 'source': source,
        for (final webseed in webseeds) 'webseed': webseed,
      });
      final response = await http.send(request);
      return await response.stream.bytesToString();
    } catch (e) {
      rethrow;
    }
  }

  Future<(List<Video>, String?)> getTorrentPlaylist(
    String? url,
    String? archivePath, {
    List<String> sources = const [],
    List<String> webseeds = const [],
    bool Function()? cancelled,
  }) async {
    try {
      if (cancelled?.call() == true) {
        throw Exception('Apertura torrent annullata.');
      }
      final isFilePath = archivePath?.isNotEmpty ?? false;
      final isRunning = await check();
      if (!isRunning) {
        final path = (await StorageProvider().getBtDirectory())!.path;
        final config = jsonEncode({"path": path, "address": "127.0.0.1:0"});
        int port = 0;
        if (isMobile) {
          const channel = MethodChannel(
            'com.kodjodevf.mangayomi.libmtorrentserver',
          );
          port = await channel.invokeMethod('start', {"config": config});
        } else {
          port = await Isolate.run(() async {
            return libmtorrentserver_ffi.start(config);
          });
        }
        // L'aggiornamento passa da una coda Isar. Prima di leggere la porta
        // attendi il salvataggio, altrimenti il primo controllo legge la vecchia.
        if (port <= 0 || port > 65535) {
          throw Exception('Porta del motore torrent non valida.');
        }
        await _setBtServerPort(port);
        if (!await check()) {
          throw Exception('Il motore torrent si è avviato ma non risponde.');
        }
      }
      url = isFilePath ? archivePath! : url!;
      bool isMagnet = url.startsWith("magnet:?");
      final magnetFallbacks = _extractMagnetFallbacks(url);
      final mergedSources = _mergeTorrentFallbacks(sources, magnetFallbacks.$1);
      final mergedWebseeds = _mergeTorrentFallbacks(
        webseeds,
        magnetFallbacks.$2,
      );
      final remoteTorrentSources = !isMagnet && !isFilePath
          ? _normalizeHttpUrls([url])
          : const <String>[];
      final effectiveSources = _mergeTorrentFallbacks(
        mergedSources,
        remoteTorrentSources,
      );
      String finalUrl = "";
      String? infohash;
      if (!isMagnet) {
        infohash = await getInfohash(
          url,
          isFilePath,
          sources: effectiveSources,
          webseeds: mergedWebseeds,
        );
        finalUrl =
            '$_baseUrl/torrent/play?${_buildQueryString({
              'infohash': [infohash],
              if (effectiveSources.isNotEmpty) 'source': effectiveSources,
              if (mergedWebseeds.isNotEmpty) 'webseed': mergedWebseeds,
            })}';
      } else {
        finalUrl =
            '$_baseUrl/torrent/play?${_buildQueryString({
              'magnet': [url],
              if (effectiveSources.isNotEmpty) 'source': effectiveSources,
              if (mergedWebseeds.isNotEmpty) 'webseed': mergedWebseeds,
            })}';
      }

      final magnetId = isMagnet
          ? RegExp(
              r'urn:btih:([a-zA-Z0-9]+)',
              caseSensitive: false,
            ).firstMatch(url)?.group(1)
          : null;
      if (magnetId != null) infohash = _normalizeInfoHash(magnetId);
      // Non chiudere un trasferimento già avviato da un altro lettore.
      final running = isMagnet && infohash != null
          ? await _activeSnapshot()
          : null;
      final ownTorrent =
          running != null && infohash != null && !running.contains(infohash);
      final String masterPlaylist;
      try {
        masterPlaylist = await readTorrentPlaylist(
          url: Uri.parse(finalUrl),
          infoHash: infohash,
          read: http.get,
          cancelled: cancelled,
        );
      } catch (_) {
        if (ownTorrent) await removeTorrent(infohash);
        rethrow;
      }
      final videoList = <Video>[];
      const separator = "#EXTINF:";
      for (var e in masterPlaylist.split(separator).skip(1)) {
        final fileName = e.substringAfter("-1,").substringBefore("\n").trim();
        if (fileName.isMediaVideo() && e.contains("\n")) {
          final videoUrl = e.substringAfter("\n").substringBefore("\n").trim();
          if (videoUrl.isEmpty) continue;
          videoList.add(Video(videoUrl, fileName, videoUrl));
          if (infohash == null || infohash.isEmpty) {
            final h = Uri.tryParse(videoUrl)?.queryParameters['infohash'];
            if (h != null && h.isNotEmpty) {
              infohash = _normalizeInfoHash(h);
            }
          }
        }
      }

      if (videoList.isEmpty) {
        if (ownTorrent) await removeTorrent(infohash);
        throw Exception('Il torrent non contiene file video riproducibili.');
      }
      return (videoList, infohash);
    } catch (e) {
      rethrow;
    }
  }

  /// Peers, downloaded bytes, and file names for one running torrent.
  Future<TorrentStatus?> status(String infoHash) async {
    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/torrent/torrents?infohash=$infoHash'))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      return TorrentStatus.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }
}

String get _baseUrl {
  final settings = settingsRepository.current;
  final port = settings.btServerPort ?? 0;
  final address = settings.btServerAddress ?? "127.0.0.1";
  return "http://$address:$port";
}

Future<void> _setBtServerPort(int newPort) =>
    settingsRepository.updateLocalState((s) => s.btServerPort = newPort);
