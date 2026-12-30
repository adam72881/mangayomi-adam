import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/isolate_service.dart';

/// One background getCover call per failed cover URL.
class CoverRefresh {
  final Set<String> _attempted = {};
  final Map<String, String> _fresh = {};

  String? cached(String failedUrl) => _fresh[failedUrl];

  /// Returns a replacement cover, or null when this URL was already retried.
  Future<String?> refreshOnce({
    required Source source,
    required String entryLink,
    required String failedUrl,
  }) async {
    final key = '${source.id}|$failedUrl';
    if (!_attempted.add(key)) return _fresh[failedUrl];
    try {
      final generated = await getIsolateService.get<String?>(
        url: entryLink,
        source: source,
        serviceType: 'getCover',
        priority: IsolateCallPriority.background,
      );
      final next = generated?.trim() ?? '';
      if (next.isEmpty || next == failedUrl) return null;
      _fresh[failedUrl] = next;
      return next;
    } catch (_) {
      return null;
    }
  }
}

final coverRefresh = CoverRefresh();

bool coverFailureLooksExpired(Object? error, {int? statusCode}) {
  if (statusCode == 403 || statusCode == 404 || statusCode == 410) return true;
  final text = '${error ?? ''}'.toLowerCase();
  return text.contains('403') ||
      text.contains('404') ||
      text.contains('410') ||
      text.contains('expired');
}
