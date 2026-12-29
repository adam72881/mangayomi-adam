import 'dart:io';

import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:path_provider/path_provider.dart';

/// Anime extension index published by the owner's repository.
/// That repository publishes only this anime index; it has no manga or novel index.
const preinstalledAnimeRepoUrl =
    'https://raw.githubusercontent.com/adam72881/mangayomi-anime-extensions/main/anime_index.json';

const _markerName = 'preinstalled_adam72881_anime_repo';

/// Adds the owner's anime extension repository once.
///
/// A later removal stays removed. Existing repositories, NSFW visibility, and
/// every other content setting are left as they are. Extension update checks
/// keep using the app's normal repository refresh.
Future<void> preinstallOwnerExtensionRepo({
  SettingsRepository? settings,
  Future<Directory> Function()? documentsDirectory,
}) async {
  final repoSettings = settings ?? settingsRepository;
  final directory =
      await (documentsDirectory ?? getApplicationDocumentsDirectory)();
  final marker = File('${directory.path}/$_markerName');
  if (await marker.exists()) return;

  final current = repoSettings.currentOrNull;
  if (current == null) return;

  final repos = List<Repo>.from(current.animeExtensionsRepo ?? const []);
  final alreadyAdded = repos.any((repo) => _sameIndex(repo.jsonUrl));
  if (!alreadyAdded) {
    repos.add(
      Repo(
        name: 'adam72881',
        website: 'https://github.com/adam72881/mangayomi-anime-extensions',
        jsonUrl: preinstalledAnimeRepoUrl,
      ),
    );
    await repoSettings.update((s) {
      s.animeExtensionsRepo = repos;
    });
  }
  await marker.writeAsString(preinstalledAnimeRepoUrl);
}

bool _sameIndex(String? url) {
  final clean = url?.trim().toLowerCase();
  if (clean == null || clean.isEmpty) return false;
  const target = preinstalledAnimeRepoUrl;
  return clean == target || clean == '$target/' || '$clean/' == target;
}
