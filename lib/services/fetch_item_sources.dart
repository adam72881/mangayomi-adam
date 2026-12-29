import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/services/extension_update_index.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/utils/log/logger.dart';
part 'fetch_item_sources.g.dart';

/// Reads the extension repositories of [itemType], or acts on the one
/// extension [id]: installs it, or installs the update the last read found
/// for it, from where it was found.
@Riverpod(keepAlive: true)
Future<void> fetchItemSourcesList(
  Ref ref, {
  int? id,
  required bool reFresh,
  required ItemType itemType,
}) async {
  if (!(ref.watch(checkForExtensionsUpdateStateProvider) || reFresh)) {
    if (id == null) _publishInstalledIndex(itemType);
    return;
  }
  final repos = ref.watch(extensionsRepoStateProvider(itemType));
  final androidProxyServer = ref.watch(androidProxyServerStateProvider);

  if (id != null) {
    final existingSource = await sourceRepository.findByIdAsync(id);
    if (existingSource != null && (existingSource.isAdded ?? false)) {
      await installExtensionUpdate(
        installed: existingSource,
        repos: repos,
        androidProxyServer: androidProxyServer,
        itemType: itemType,
      );
      _publishInstalledIndex(itemType);
      return;
    }
    if (existingSource != null &&
        (existingSource.sourceCodeUrl ?? '').isNotEmpty) {
      // Direct install: download the extension binary directly and configure it.
      // Avoids fetching and parsing all remote repository indexes!
      await updateSource(
        existingSource,
        androidProxyServer,
        existingSource.repo,
        itemType,
      );
      _publishInstalledIndex(itemType);
      return;
    }
    // Not known here yet: the first repository that lists it.
    for (final repo in repos) {
      final listing = (await fetchRepoSources(
        repo: repo,
        itemType: itemType,
      )).where((s) => s.id == id).firstOrNull;
      if (listing == null || (listing.sourceCodeUrl ?? '').isEmpty) continue;
      await updateSource(listing, androidProxyServer, repo, itemType);
      _publishInstalledIndex(itemType);
      return;
    }
    return;
  }

  // Hide pending rows until the installed versions and this index agree.
  extensionUpdateIndex.begin(itemType);
  var published = false;

  // Every repository is read before any update is chosen, so the choice is
  // made among all of them rather than by whichever was read first.
  final offers = <int, List<ExtensionOffer>>{};
  final readRepos = <String>{};
  for (final repo in repos) {
    try {
      final listed = await fetchRepoSources(repo: repo, itemType: itemType);
      await recordRepoSources(listed, repo, itemType);
      readRepos.add(repo.jsonUrl!);
      for (final source in listed) {
        if (source.id == null) continue;
        (offers[source.id!] ??= []).add(ExtensionOffer(repo, source));
      }
    } catch (e, st) {
      // The user just sees no sources for the repo.
      AppLogger.log(
        'fetchItemSources: repo fetch failed: $e\n$st',
        logLevel: LogLevel.error,
      );
    }
  }
  try {
    await followMovedRepos(repos: repos, offers: offers, itemType: itemType);
    await removeListingsOfRemovedRepos(
      repos: repos,
      offeredIds: offers.keys.toSet(),
      itemType: itemType,
    );
    await applyExtensionUpdates(
      offers: offers,
      readRepos: readRepos,
      autoUpdate: ref.watch(autoUpdateExtensionsStateProvider),
      androidProxyServer: androidProxyServer,
      itemType: itemType,
    );
    _publishReconciledIndex(
      itemType: itemType,
      offers: offers,
      readRepos: readRepos,
    );
    published = true;
  } finally {
    // A failed refresh must not leave the pending list hidden for good.
    if (!published) _publishInstalledIndex(itemType);
  }
}

/// Publishes the latest index version for each installed extension, using
/// the installed version just re-read from the database.
void _publishReconciledIndex({
  required ItemType itemType,
  required Map<int, List<ExtensionOffer>> offers,
  required Set<String> readRepos,
}) {
  final latest = <int, String>{};
  for (final snapshot in sourceRepository.getAddedByItemType(itemType)) {
    final installed = sourceRepository.getById(snapshot.id!) ?? snapshot;
    final id = installed.id;
    if (id == null || (installed.isLocal ?? false)) continue;
    final offer = chooseUpdate(installed, offers[id] ?? const []);
    if (offer != null) {
      latest[id] = offer.listing.version ?? installed.version ?? '';
      continue;
    }
    final from = (installed.updateRepo ?? installed.repo)?.jsonUrl;
    final unread = from != null && from.isNotEmpty && !readRepos.contains(from);
    final storedNewer =
        compareVersions(installed.version ?? '', installed.versionLast ?? '') <
        0;
    latest[id] = unread && storedNewer
        ? (installed.versionLast ?? installed.version ?? '')
        : (installed.version ?? '');
  }
  extensionUpdateIndex.publish(itemType, latest);
}

/// No index was fetched. The installed rows are re-read and their stored
/// latest version is used only after that read.
void _publishInstalledIndex(ItemType itemType) {
  final latest = <int, String>{};
  for (final snapshot in sourceRepository.getAddedByItemType(itemType)) {
    final installed = sourceRepository.getById(snapshot.id!) ?? snapshot;
    final id = installed.id;
    if (id == null) continue;
    latest[id] = installed.versionLast ?? installed.version ?? '';
  }
  extensionUpdateIndex.publish(itemType, latest);
}
