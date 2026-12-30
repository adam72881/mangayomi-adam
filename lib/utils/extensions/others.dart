import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/utils/utils.dart' show getSource;
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';
import 'package:path/path.dart' as p;

extension FileFormatter on num {
  String formattedFileSize({bool base1024 = true}) {
    if (this <= 0) return "0.00 B";
    final base = base1024 ? 1024 : 1000;
    final units = base1024
        ? ["B", "KiB", "MiB", "GiB", "TiB"]
        : ["B", "kB", "MB", "GB", "TB"];
    int digitGroups = (log(this) / log(base)).floor().clamp(
      0,
      units.length - 1,
    );
    return "${NumberFormat("#,##0.#").format(this / pow(base, digitGroups))} ${units[digitGroups]}";
  }
}

extension LetExtension<T> on T {
  R let<R>(R Function(T) block) {
    return block(this);
  }
}

extension MedianExtension on List<int> {
  int median() {
    final sorted = List<int>.from(this)..sort();
    var middle = sorted.length ~/ 2;
    if (sorted.length % 2 == 1) {
      return sorted[middle];
    } else {
      return ((sorted[middle - 1] + sorted[middle]) / 2).round();
    }
  }

  int arithmeticMean() {
    return isNotEmpty ? (reduce((e1, e2) => e1 + e2) / length).round() : 0;
  }
}

extension ImageProviderExtension on ImageProvider {
  Future<Uint8List?> getBytes(
    BuildContext context, {
    ImageByteFormat format = ImageByteFormat.png,
  }) async {
    final imageStream = resolve(createLocalImageConfiguration(context));
    final Completer<Uint8List?> completer = Completer<Uint8List?>();
    final ImageStreamListener listener = ImageStreamListener((
      imageInfo,
      synchronousCall,
    ) async {
      final bytes = await imageInfo.image.toByteData(format: format);
      if (!completer.isCompleted) {
        completer.complete(bytes?.buffer.asUint8List());
      }
    });
    imageStream.addListener(listener);
    final imageBytes = await completer.future;
    imageStream.removeListener(listener);
    return imageBytes;
  }
}

extension UChapDataPreloadExtensions on UChapDataPreload {
  Future<String?> get getLocalFilePath async {
    if (isTransitionPage) return null;
    if (resolvedFilePath != null) return resolvedFilePath;
    if (localImagePath != null) {
      // Local image-folder page: this already IS a real file on disk, so
      // just hand back its path directly rather than reading it into memory
      // and writing it back out to a temp file for no reason.
      return localImagePath;
    }
    if (archiveImage != null) {
      final sourceKey = [
        chapter?.id?.toString(),
        chapter?.archivePath,
        directory?.path,
        chapter?.url,
      ].whereType<String>().where((value) => value.isNotEmpty).join('|');
      final baseName =
          'mangayomi_archive_${keyToMd5(sourceKey)}_${index ?? pageIndex}';
      final bytes = archiveImage!;
      final tempFile = await cacheImageBytesToTempFile(
        tempDir: Directory.systemTemp,
        baseName: baseName,
        extension: detectImageExtension(bytes),
        bytesProvider: () => bytes,
      );
      return tempFile.path;
    }
    if (isLocale == true && directory != null && index != null) {
      return (await findDownloadedPageFileAsync(directory!, index!))?.path;
    }
    if (pageUrl != null) {
      final cachedImage = await _getCachedImageFile(pageUrl!.url);
      if (cachedImage != null) {
        return cachedImage.path;
      }
    }
    return null;
  }

  Future<Uint8List?> get getImageBytes async {
    Uint8List? imageBytes;
    if (archiveImage != null) {
      imageBytes = archiveImage;
    } else if (localImagePath != null) {
      imageBytes = await File(localImagePath!).readAsBytes();
    } else if (isLocale == true && directory != null && index != null) {
      final file = await findDownloadedPageFileAsync(directory!, index!);
      imageBytes = await file?.readAsBytes();
    } else {
      File? cachedImage;
      if (pageUrl != null) {
        cachedImage = await _getCachedImageFile(pageUrl!.url);
        if (cachedImage == null) {
          await Future.delayed(const Duration(seconds: 3));
          cachedImage = await _getCachedImageFile(pageUrl!.url);
        }
      }
      imageBytes = await cachedImage?.readAsBytes();
    }
    return imageBytes;
  }

  ImageProvider<Object> getImageProvider(
    WidgetRef ref,
    bool showCloudFlareError,
  ) {
    final data = this;

    if (data.isTransitionPage) {
      return const AssetImage(transparentAsset) as ImageProvider<Object>;
    }

    if (data.chapter is PhotoAlbumChapter) {
      final link = data.pageUrl!.url;
      return CustomExtendedNetworkImageProvider(
        link,
        imageCacheFolderName: 'cacheimagemanga',
        cacheMaxAge: const Duration(days: 7),
        timeLimit: const Duration(seconds: 25),
        retries: 1,
        resolvePhoto: isAlbumFilePage(link)
            ? () => _resolveAlbumPage(link)
            : null,
      );
    }
    final isLocale = data.isLocale!;
    final archiveImage = data.archiveImage;
    return isLocale
        ? archiveImage != null
              ? MemoryImage(archiveImage)
              : data.localImagePath != null
              ? FileImage(File(data.localImagePath!))
              // Only for a page made without its file, which getChapterPages
              // no longer does: this looks the file up on every build.
              : FileImage(
                  findDownloadedPageFile(data.directory!, data.index!) ??
                      // Nothing found under any known extension - fall back
                      // to the historical .jpg guess so this still fails via
                      // FileImage's own "file not found" error handling
                      // rather than throwing here.
                      File(
                        p.join(
                          data.directory!.path,
                          "${padIndex(data.index!)}.jpg",
                        ),
                      ),
                )
        : CustomExtendedNetworkImageProvider(
            data.pageUrl!.url.trim(),
            cache: true,
            cacheMaxAge: const Duration(days: 7),
            showCloudFlareError: showCloudFlareError,
            imageCacheFolderName: "cacheimagemanga",
            headers: {
              ...data.pageUrl!.headers ?? {},
              if (ref.context.mounted)
                ...ref.watch(
                  headersProvider(
                    source: data.chapter!.manga.value!.source!,
                    lang: data.chapter!.manga.value!.lang!,
                    sourceId: data.chapter!.manga.value!.sourceId,
                  ),
                ),
            },
            sourceId: data.chapter!.manga.value!.sourceId,
            sourceName: data.chapter!.manga.value!.source,
            sourceLang: data.chapter!.manga.value!.lang,
          ) as ImageProvider<Object>;
  }
}

// La destinazione e le intestazioni sono limitate alla pagina del lettore.
// Mai inoltrare cookie o intestazioni di accesso alla sorgente delle immagini.
({Uri uri, Map<String, String> headers}) albumImageRequest(PageUrl page) {
  final uri = Uri.tryParse(page.url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      !RegExp(r'^[a-z0-9.-]+\.cdn\.cr$').hasMatch(uri.host) ||
      !RegExp(
        r'\.(?:png|jpe?g|webp|bmp|avif|gif)$',
        caseSensitive: false,
      ).hasMatch(uri.path)) {
    throw const FormatException('Indirizzo della foto non valido.');
  }
  final headers = <String, String>{};
  for (final entry in (page.headers ?? const <String, String>{}).entries) {
    if (entry.value.contains(RegExp(r'[\r\n]'))) continue;
    if (entry.key.toLowerCase() == 'user-agent') {
      headers['User-Agent'] = entry.value;
    }
    if (entry.key.toLowerCase() == 'referer' &&
        RegExp(r'^https://bunkr\.(?:cr|si|fi|ph|ws|site|pk)/$')
            .hasMatch(entry.value)) {
      headers['Referer'] = entry.value;
    }
  }
  return (uri: uri, headers: headers);
}

Future<({Uri uri, Map<String, String> headers})> _resolveAlbumPage(
  String link,
) async {
  final source = getSource('it', 'Gofile', gofileSourceId, installedOnly: true);
  if (source == null) throw StateError('Gofile non è installata.');
  final pages = await getIsolateService.get<List<PageUrl>>(
    url: link,
    source: source,
    serviceType: 'getPageList',
  );
  if (pages.length != 1) throw StateError('Il sito non ha fornito la foto.');
  return albumImageRequest(pages.single);
}

Future<File?> _getCachedImageFile(String url) async {
  try {
    return await CustomExtendedNetworkImageProvider.findCachedFile(
      url,
      'cacheimagemanga',
    );
  } catch (error, stack) {
    // The page is fetched through its provider instead.
    recordError(
      error,
      stack: stack,
      source: 'page_cache_lookup',
      level: LogLevel.warning,
    );
    return null;
  }
}

/// get md5 from key
String keyToMd5(String key) => md5.convert(utf8.encode(key)).toString();
