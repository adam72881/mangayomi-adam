import 'dart:async';

import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';

/// Latest remote version of each extension, published only after the
/// installed records have been re-read and reconciled with that index.
///
/// The extensions list and the badges compare the installed version from the
/// database with this index. They do not use a stored `versionLast` while a
/// refresh is still writing, which is what flashed extensions that were
/// already up to date.
class ExtensionUpdateIndex {
  final _ready = <ItemType>{};
  final _latest = <ItemType, Map<int, String>>{};
  final _revisions = StreamController<int>.broadcast();
  var _revision = 0;

  Stream<int> get revisions => _revisions.stream;

  bool isReady(ItemType itemType) => _ready.contains(itemType);

  String? latestVersion(ItemType itemType, int? id) {
    if (id == null || !_ready.contains(itemType)) return null;
    return _latest[itemType]?[id];
  }

  /// A refresh is about to rewrite installed rows. Pending updates stay
  /// hidden until [publish] so a half-written row is never shown.
  void begin(ItemType itemType) {
    if (_ready.remove(itemType)) _notify();
  }

  void publish(ItemType itemType, Map<int, String> latest) {
    _latest[itemType] = Map<int, String>.unmodifiable(latest);
    _ready.add(itemType);
    _notify();
  }

  void _notify() {
    _revision++;
    if (!_revisions.isClosed) _revisions.add(_revision);
  }
}

final extensionUpdateIndex = ExtensionUpdateIndex();

/// Whether [source] has an update in the reconciled index.
///
/// False until that index is published, and false when the installed version
/// already matches it, even if a stored `versionLast` is still ahead.
bool sourceHasPendingUpdate(Source source, {ExtensionUpdateIndex? index}) {
  if (!(source.isAdded ?? false) || (source.isObsolete ?? false)) return false;
  final latest = (index ?? extensionUpdateIndex).latestVersion(
    source.itemType,
    source.id,
  );
  if (latest == null || latest.isEmpty) return false;
  return compareVersions(source.version ?? '', latest) < 0;
}

/// Installed version, and the index version when an update is pending.
String extensionVersionLabel(Source source, {ExtensionUpdateIndex? index}) {
  final installed = source.version ?? '';
  if (!sourceHasPendingUpdate(source, index: index)) return installed;
  final latest = (index ?? extensionUpdateIndex).latestVersion(
    source.itemType,
    source.id,
  );
  if (latest == null || latest.isEmpty || latest == installed) return installed;
  return '$installed → $latest';
}
