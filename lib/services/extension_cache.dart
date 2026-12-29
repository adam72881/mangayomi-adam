/// Per-extension key/value cache with a time limit and a size cap.
class ExtensionCache {
  ExtensionCache({this.maxEntries = 200, this.maxBytes = 512 * 1024});

  final int maxEntries;
  final int maxBytes;
  final Map<int, Map<String, _CacheEntry>> _stores = {};

  String? get(int sourceId, String key) {
    final entry = _stores[sourceId]?[key];
    if (entry == null) return null;
    if (entry.expiresAt != null && DateTime.now().isAfter(entry.expiresAt!)) {
      _stores[sourceId]!.remove(key);
      return null;
    }
    return entry.value;
  }

  void set(int sourceId, String key, String value, {Duration? ttl}) {
    final store = _stores.putIfAbsent(sourceId, () => <String, _CacheEntry>{});
    store[key] = _CacheEntry(
      value,
      ttl == null ? null : DateTime.now().add(ttl),
    );
    _trim(sourceId);
  }

  void remove(int sourceId, String key) {
    _stores[sourceId]?.remove(key);
  }

  void clear(int sourceId) {
    _stores.remove(sourceId);
  }

  void _trim(int sourceId) {
    final store = _stores[sourceId];
    if (store == null) return;
    while (store.length > maxEntries || _bytes(store) > maxBytes) {
      store.remove(store.keys.first);
    }
  }

  int _bytes(Map<String, _CacheEntry> store) {
    var total = 0;
    for (final entry in store.entries) {
      total += entry.key.length + entry.value.value.length;
    }
    return total;
  }
}

class _CacheEntry {
  _CacheEntry(this.value, this.expiresAt);
  final String value;
  final DateTime? expiresAt;
}

final extensionCache = ExtensionCache();
