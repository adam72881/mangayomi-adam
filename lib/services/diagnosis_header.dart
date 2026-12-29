import 'dart:io';

import 'package:mangayomi/app_build.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Header for a diagnosis report. Versions only, no secrets.
Future<String> diagnosisReportHeader() async {
  var version = appVersionName;
  var build = '$appBuildNumber';
  try {
    final info = await PackageInfo.fromPlatform();
    if (info.version.trim().isNotEmpty) version = info.version.trim();
    if (info.buildNumber.trim().isNotEmpty) build = info.buildNumber.trim();
  } catch (_) {}
  final os = Platform.isIOS
      ? 'iOS ${Platform.operatingSystemVersion}'
      : '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
  final names = diagnosisLog.events
      .map((event) => event.sourceName)
      .whereType<String>()
      .where((name) => name.trim().isNotEmpty)
      .toSet();
  final extensions = <String>[];
  try {
    for (final source in sourceRepository.getAll()) {
      if (source.name == null || !names.contains(source.name)) continue;
      extensions.add(
        '${source.name} id=${source.id ?? ''} version=${source.version ?? ''}',
      );
    }
  } catch (_) {}
  return [
    'appVersion: $version',
    'build: $build',
    'apiVersion: $appApiVersion',
    'os: $os',
    if (extensions.isEmpty) 'extensions: none in this report' else 'extensions:',
    ...extensions.map((line) => '  $line'),
  ].join('\n');
}
