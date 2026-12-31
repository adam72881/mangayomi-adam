import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/app_build.dart' show iosSourceUrl;
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
export 'package:mangayomi/app_build.dart' show iosSourceUrl;
part 'check_for_update.g.dart';

@riverpod
class CheckForAppUpdates extends _$CheckForAppUpdates {
  @override
  bool build() {
    return settingsRepository.current.checkForAppUpdates ?? true;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.checkForAppUpdates = value);
  }
}

Uri sideInstallerLink(String ipa) => Uri.parse(
  'https://sideinstaller.net/open.html?url=${Uri.encodeComponent(ipa)}',
);

/// A file of a release, and its size in bytes.
class UpdateAsset {
  final String url;
  final int size;

  const UpdateAsset(this.url, {this.size = 0});
}

/// A release newer than the running version.
class UpdateInfo {
  final String version;
  final String build;
  final String notes;
  final String pageUrl;
  final List<UpdateAsset> assets;
  final DateTime? publishedAt;

  const UpdateInfo({
    required this.version,
    this.build = '',
    required this.notes,
    required this.pageUrl,
    this.assets = const [],
    this.publishedAt,
  });

  bool get isPreRelease => version.contains('-');
}

/// The APK for this device: of its kind (TV or not), for the first of [abis]
/// it comes in, or any APK when none names one of them.
UpdateAsset? pickApk(
  List<UpdateAsset> assets,
  List<String> abis, {
  required bool tv,
}) {
  final apks = assets
      .where((asset) => asset.url.toLowerCase().endsWith('.apk'))
      .toList();
  final ofKind = apks
      .where((apk) => apk.url.toLowerCase().contains('android-tv') == tv)
      .toList();
  final candidates = ofKind.isNotEmpty ? ofKind : apks;
  for (final abi in abis) {
    for (final apk in candidates) {
      if (apk.url.toLowerCase().contains(abi.toLowerCase())) return apk;
    }
  }
  return candidates.firstOrNull;
}

/// Automatic update-check provider.
///
/// Respects the user's [checkForAppUpdatesProvider] preference.  Returns
/// [UpdateInfo] when a newer version exists and downloadable assets are ready,
/// `null` otherwise.
@riverpod
Future<UpdateInfo?> checkForUpdate(Ref ref) async {
  if (!ref.read(checkForAppUpdatesProvider)) return null;
  return _getUpdateIfAvailable();
}

/// Compares the running version against the latest release.
/// Returns [UpdateInfo] when an update is available and assets for the current
/// platform are ready, or `null` when already up-to-date or assets are still building.
Future<UpdateInfo?> _getUpdateIfAvailable() async {
  final info = await PackageInfo.fromPlatform();
  if (kDebugMode) {
    log(info.data.toString());
  }
  final latest = await _fetchLatestRelease();
  if (latest == null) {
    return null;
  }
  if (!releaseIsNewer(
    remoteVersion: latest.version,
    remoteBuild: latest.build,
    localVersion: info.version,
    localBuild: info.buildNumber,
  )) {
    return null;
  }
  if (!_hasPlatformAssets(latest.assets)) {
    return null;
  }
  return latest;
}

/// Validates that release assets for the current platform are present.
/// Avoids notifying users while CI build workflows are still running.
bool _hasPlatformAssets(List<UpdateAsset> assets) {
  if (assets.isEmpty) return false;

  final assetUrls = assets.map((asset) => asset.url.toLowerCase()).toList();

  if (Platform.isAndroid) {
    if (isTv) {
      return assetUrls.any(
        (url) => url.endsWith('.apk') && url.contains('android-tv'),
      );
    }
    return assetUrls.any(
      (url) => url.endsWith('.apk') && !url.contains('android-tv'),
    );
  } else if (Platform.isIOS) {
    return assetUrls.any((url) => url.endsWith('.ipa'));
  } else if (Platform.isMacOS) {
    return assetUrls.any((url) => url.endsWith('.dmg') || url.endsWith('.pkg'));
  } else if (Platform.isWindows) {
    return assetUrls.any(
      (url) =>
          url.endsWith('.exe') ||
          url.endsWith('.msix') ||
          (url.endsWith('.zip') && url.contains('windows')),
    );
  } else if (Platform.isLinux) {
    return assetUrls.any(
      (url) =>
          url.endsWith('.appimage') ||
          url.endsWith('.deb') ||
          url.endsWith('.rpm') ||
          (url.endsWith('.zip') && url.contains('linux')),
    );
  }
  return true;
}

/// True when the release is a newer version, or the same version with a higher build.
bool releaseIsNewer({
  required String remoteVersion,
  required String remoteBuild,
  required String localVersion,
  required String localBuild,
}) {
  final compared = compareVersions(remoteVersion, localVersion);
  if (compared != 0) return compared > 0;
  final remote = int.tryParse(remoteBuild.trim()) ?? 0;
  final local = int.tryParse(localBuild.trim()) ?? 0;
  return remote > local;
}

/// Performs an update check unconditionally, ignoring the auto-update setting.
Future<UpdateInfo?> performManualUpdateCheck() => _getUpdateIfAvailable();

Future<UpdateInfo?> _fetchLatestRelease() async {
  try {
    final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
    final res = await http.get(
      Uri.parse(iosSourceUrl),
      headers: {'Accept': 'application/json'},
    );
    if (res.statusCode != 200) {
      if (kDebugMode) {
        log('GitHub releases check failed with status: ${res.statusCode}');
      }
      return null;
    }
    final source =
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final apps = source['apps'] as List<dynamic>? ?? const [];
    Map<String, dynamic>? app;
    for (final item in apps) {
      if (item is Map &&
          item['bundleIdentifier'] == 'com.kodjodevf.mangayomi') {
        app = Map<String, dynamic>.from(item);
        break;
      }
    }
    if (app == null) return null;
    final versions = app['versions'] as List<dynamic>? ?? const [];
    final latest = versions.isNotEmpty && versions.first is Map
        ? Map<String, dynamic>.from(versions.first as Map)
        : app;
    final cleanVersion = '${latest['version'] ?? app['version'] ?? ''}'
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first;
    if (cleanVersion.isEmpty) return null;
    final download = '${latest['downloadURL'] ?? app['downloadURL'] ?? ''}'
        .trim();
    final notes =
        '${latest['localizedDescription'] ?? latest['versionDescription'] ?? app['localizedDescription'] ?? ''}';
    final size =
        (latest['size'] as num?)?.toInt() ??
        (app['size'] as num?)?.toInt() ??
        0;
    final build = '${latest['buildVersion'] ?? app['buildVersion'] ?? ''}'
        .trim();
    return UpdateInfo(
      version: cleanVersion,
      build: build,
      notes: notes,
      pageUrl: download.isEmpty
          ? 'https://github.com/adam72881/mangayomi-adam/releases'
          : download,
      assets: [if (download.isNotEmpty) UpdateAsset(download, size: size)],
      publishedAt: DateTime.tryParse(
        '${latest['date'] ?? latest['versionDate'] ?? ''}',
      )?.toLocal(),
    );
  } catch (e, st) {
    if (kDebugMode) {
      log('Error fetching latest release: $e\n$st');
    }
    return null;
  }
}
