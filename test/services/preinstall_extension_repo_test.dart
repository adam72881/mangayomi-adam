import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/preinstall_extension_repo.dart';

void main() {
  late Directory databaseDirectory;
  late Directory documentsDirectory;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });

  setUp(() async {
    databaseDirectory = await Directory.systemTemp.createTemp(
      'mangayomi-preinstall-repo-',
    );
    documentsDirectory = await Directory.systemTemp.createTemp(
      'mangayomi-preinstall-docs-',
    );
    app.isar = await Isar.open(
      [SettingsSchema, SourceSchema],
      directory: databaseDirectory.path,
      name: 'preinstall_${databaseDirectory.path.hashCode}',
    );
    app.isar.writeTxnSync(() {
      app.isar.settings.putSync(
        Settings()
          ..showNSFW = false
          ..checkForExtensionUpdates = true
          ..animeExtensionsRepo = [
            Repo(name: 'Existing', jsonUrl: 'https://example.com/anime.json'),
          ],
      );
    });
  });

  tearDown(() async {
    await app.isar.close(deleteFromDisk: true);
    if (await databaseDirectory.exists()) {
      await databaseDirectory.delete(recursive: true);
    }
    if (await documentsDirectory.exists()) {
      await documentsDirectory.delete(recursive: true);
    }
  });

  test('adds the owner anime repo once and leaves content filters unchanged', () async {
    await preinstallOwnerExtensionRepo(
      settings: settingsRepository,
      documentsDirectory: () async => documentsDirectory,
    );

    final settings = app.isar.settings.getSync(227)!;
    expect(settings.showNSFW, isFalse);
    expect(settings.checkForExtensionUpdates, isTrue);
    expect(
      settings.animeExtensionsRepo!.map((repo) => repo.jsonUrl),
      [
        'https://example.com/anime.json',
        preinstalledAnimeRepoUrl,
      ],
    );
    expect(settings.mangaExtensionsRepo, isNull);
    expect(settings.novelExtensionsRepo, isNull);

    settings.animeExtensionsRepo = [
      Repo(name: 'Existing', jsonUrl: 'https://example.com/anime.json'),
    ];
    app.isar.writeTxnSync(() {
      app.isar.settings.putSync(settings);
    });

    await preinstallOwnerExtensionRepo(
      settings: settingsRepository,
      documentsDirectory: () async => documentsDirectory,
    );

    expect(
      app.isar.settings.getSync(227)!.animeExtensionsRepo!.single.jsonUrl,
      'https://example.com/anime.json',
    );
  });
}
