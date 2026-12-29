/// Cookies kept separately for each source's web view session.
///
/// A session for one source is never read for another source, even when both
/// talk to the same host.
class WebViewSessionStore {
  final Map<int, Map<String, String>> _sessions = {};

  Map<String, String> cookiesFor(int sourceId) =>
      Map.unmodifiable(_sessions[sourceId] ?? const {});

  void save(int sourceId, Map<String, String> cookies) {
    _sessions[sourceId] = Map<String, String>.from(cookies);
  }

  void clear(int sourceId) => _sessions.remove(sourceId);
}

final webViewSessionStore = WebViewSessionStore();
