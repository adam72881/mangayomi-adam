import 'dart:async';
import 'dart:io';

import 'package:mangayomi/repositories/download_repository.dart';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/services/local_folders.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/download_storage.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/torrent_server.dart';
import 'package:mangayomi/services/torrent_video.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:path/path.dart' as p;

import '../models/source.dart';

part 'get_video_list.g.dart';

@riverpod
Future<(List<Video>, bool, List<String>, Directory?)> getVideoList(
  Ref ref, {
  required Chapter episode,
}) async {
  (List<Video>, bool, List<String>, Directory?) result;
  final cancelToken = IsolateCancelToken();
  final release = keepSourceCallAlive(ref, cancelToken);
  try {
    final storageProvider = StorageProvider();
    // Only touch the (public) mpv config dir when the mpv-config feature is on.
    // Otherwise a fresh install with no all-files access would hit a permission
    // error just for streaming an episode — the dir was being created on every
    // play even though useMpvConfig defaults to false. See #740.
    final useMpvConfig =
        settingsRepository.currentOrNull?.useMpvConfig ?? false;
    final mpvDirectory = useMpvConfig
        ? await storageProvider.getMpvDirectory()
        : null;
    final isLocalArchive =
        episode.manga.value!.isLocalArchive! &&
        episode.manga.value!.source != "torrent";
    // Episodes downloaded on the builds that sent downloads to a local folder
    // are still in that folder, so look there as well as in the downloads
    // directory rather than only where new downloads land.
    final episodeFileName = '${downloadStem(episode)}.mp4';
    final legacyFileName = '${legacyDownloadStem(episode)}.mp4';
    final candidateDirectories = await downloadedMangaDirectories(episode);
    final downloadedDirectory = candidateDirectories.firstWhere(
      (directory) =>
          File(p.join(directory.path, episodeFileName)).existsSync() ||
          File(p.join(directory.path, legacyFileName)).existsSync(),
      orElse: () => candidateDirectories.first,
    );
    final uniquePath = p.join(downloadedDirectory.path, episodeFileName);
    final mp4animePath = File(uniquePath).existsSync()
        ? uniquePath
        : p.join(downloadedDirectory.path, legacyFileName);
    final resolvedArchivePath = episode.archivePath?.isNotEmpty ?? false
        ? await resolveLocalArchivePath(episode.archivePath!)
        : null;
    List<String> infoHashes = [];
    // A partial file from a failed download is not a playable local source.
    final incomplete =
        downloadRepository.getByChapterId(episode.id)?.isDownload == false;
    if ((!incomplete && await File(mp4animePath).exists()) || isLocalArchive) {
      final animeDir =
          resolvedArchivePath != null && episode.manga.value?.source == "local"
          ? Directory(p.dirname(resolvedArchivePath))
          : null;
      final parent = animeDir ?? downloadedDirectory;
      final uniqueDirectory = Directory(
        p.join(parent.path, chapterDirectoryName(episode)),
      );
      final legacyDirectory = (await storageProvider.getMangaChapterDirectory(
        episode,
        mangaMainDirectory: parent,
      ))!;
      final chapterDirectory = uniqueDirectory.existsSync()
          ? uniqueDirectory
          : legacyDirectory;
      final path = isLocalArchive ? resolvedArchivePath : mp4animePath;
      final uniqueSubtitles = Directory('${uniqueDirectory.path}_subtitles');
      final subtitlesDir = uniqueSubtitles.existsSync()
          ? uniqueSubtitles
          : Directory(p.join('${chapterDirectory.path}_subtitles'));
      List<Track> subtitles = [];
      if (subtitlesDir.existsSync()) {
        for (var element in subtitlesDir.listSync()) {
          if (element is File) {
            final subtitle = Track(
              label: element.uri.pathSegments.last.replaceAll('.srt', ''),
              file: element.uri.toString(),
            );
            subtitles.add(subtitle);
          }
        }
      }
      return (
        [Video(path!, episode.name!, path, subtitles: subtitles)],
        true,
        infoHashes,
        mpvDirectory,
      );
    }
    final source = getSource(
      episode.manga.value!.lang!,
      episode.manga.value!.source!,
      episode.manga.value!.sourceId,
      installedOnly: true,
    );
    final proxyServer = ref.read(androidProxyServerStateProvider);

    final isMihonTorrent =
        source?.sourceCodeLanguage == SourceCodeLanguage.mihon &&
        source!.name!.contains("(Torrent");
    final sourceIsTorrent =
        (source?.isTorrent ?? false) ||
        episode.manga.value!.source == "torrent" ||
        isMihonTorrent;
    if (sourceIsTorrent && (episode.archivePath?.isNotEmpty ?? false)) {
      final (videos, infohash) = await MTorrentServer().getTorrentPlaylist(
        episode.url,
        episode.archivePath,
        cancelled: () => cancelToken.isCancelled,
      );
      final hashes = <String>{};
      if (infohash != null && infohash.isNotEmpty) {
        hashes.add(infohash);
      }
      for (var video in videos) {
        final h = Uri.tryParse(video.url)?.queryParameters['infohash'];
        if (h != null && h.isNotEmpty) {
          hashes.add(h);
        }
      }
      return (videos, false, hashes.toList(), mpvDirectory);
    }

    // Some sources probe several hosts and keep the ones that succeed. Wait
    // for that aggregate result before asking the user to solve one failed
    // host's Cloudflare challenge.
    final cloudflareAlerts = CloudflareAlertScope();
    final videos = await cloudflareAlerts.run(() async {
      List<Video> list;
      try {
        list = await getIsolateService.get<List<Video>>(
          url: episode.url!,
          source: source,
          serviceType: 'getVideoList',
          proxyServer: proxyServer,
          cancelToken: cancelToken,
        );
      } catch (_) {
        // A torrent source whose list call fails can still play the episode URL.
        if (!sourceIsTorrent || cancelToken.isCancelled) rethrow;
        list = [Video(episode.url!, episode.name!, episode.url!)];
      }
      final videos = <Video>[];
      final qualityCounts = <String, int>{};
      for (final video in list) {
        if (video.url.isEmpty) continue;
        if (videos.any(
          (element) =>
              element.url == video.url && element.quality == video.quality,
        )) {
          continue;
        }
        final baseQuality = video.quality.isEmpty ? 'Default' : video.quality;
        final count = (qualityCounts[baseQuality] ?? 0) + 1;
        qualityCounts[baseQuality] = count;
        video.quality = count > 1 ? '$baseQuality ($count)' : baseQuality;
        videos.add(video);
      }
      return videos;
    }, hasUsableResult: (videos) => videos.isNotEmpty);

    final resolved = <Video>[];
    for (final video in videos) {
      final torrent = videoIsTorrent(
        url: video.url,
        isTorrent: video.isTorrent,
        type: video.type,
        sourceIsTorrent: sourceIsTorrent,
      );
      if (!torrent) {
        resolved.add(video);
        continue;
      }
      final (playlist, infohash) = await MTorrentServer().getTorrentPlaylist(
        video.url,
        episode.archivePath,
        cancelled: () => cancelToken.isCancelled,
      );
      if (infohash != null &&
          infohash.isNotEmpty &&
          !infoHashes.contains(infohash)) {
        infoHashes.add(infohash);
      }
      for (final item in playlist) {
        item.quality = item.quality.substringBeforeLast('.');
        item.isTorrent = true;
        resolved.add(item);
        final videoHash = Uri.tryParse(item.url)?.queryParameters['infohash'];
        if (videoHash != null &&
            videoHash.isNotEmpty &&
            !infoHashes.contains(videoHash)) {
          infoHashes.add(videoHash);
        }
      }
    }

    result = (resolved, false, infoHashes, mpvDirectory);

    return result;
  } finally {
    release();
  }
}
