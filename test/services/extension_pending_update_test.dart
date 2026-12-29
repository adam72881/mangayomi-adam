import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/extension_update_index.dart';

Source _installed({
  required int id,
  required String version,
  required String versionLast,
}) => Source(id: id, version: version, versionLast: versionLast)
  ..isAdded = true
  ..isObsolete = false
  ..itemType = ItemType.anime;

void main() {
  test('a stale versionLast is not pending before the index is reconciled', () {
    final index = ExtensionUpdateIndex();
    final asian = _installed(id: 1, version: '1.8.0', versionLast: '1.9.0');

    expect(sourceHasPendingUpdate(asian, index: index), isFalse);
    expect(extensionVersionLabel(asian, index: index), '1.8.0');
  });

  test('pending uses the installed version and the fetched index', () {
    final index = ExtensionUpdateIndex()
      ..publish(ItemType.anime, {1: '1.9.0', 2: '2.8.0'});
    final asian = _installed(id: 1, version: '1.8.0', versionLast: '1.8.0');
    final gofile = _installed(id: 2, version: '2.8.0', versionLast: '2.7.0');

    expect(sourceHasPendingUpdate(asian, index: index), isTrue);
    expect(extensionVersionLabel(asian, index: index), '1.8.0 → 1.9.0');
    // Already up to date in the database, even though versionLast is old.
    expect(sourceHasPendingUpdate(gofile, index: index), isFalse);
    expect(extensionVersionLabel(gofile, index: index), '2.8.0');
  });

  test('a refresh hides pending rows until the index is published again', () {
    final index = ExtensionUpdateIndex()..publish(ItemType.anime, {1: '1.9.0'});
    final asian = _installed(id: 1, version: '1.8.0', versionLast: '1.9.0');
    expect(sourceHasPendingUpdate(asian, index: index), isTrue);

    index.begin(ItemType.anime);
    expect(sourceHasPendingUpdate(asian, index: index), isFalse);

    // The installed record was re-read and is already current.
    asian.version = '1.9.0';
    index.publish(ItemType.anime, {1: '1.9.0'});
    expect(sourceHasPendingUpdate(asian, index: index), isFalse);
    expect(extensionVersionLabel(asian, index: index), '1.9.0');
  });
}
