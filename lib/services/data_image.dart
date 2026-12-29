import 'dart:convert';
import 'dart:typed_data';

/// Bytes of a `data:image/...;base64,...` cover, or null when [url] is not one.
Uint8List? decodeDataImage(String? url) {
  if (url == null || !url.startsWith('data:image')) return null;
  final comma = url.indexOf(',');
  if (comma < 0) return null;
  try {
    return base64Decode(url.substring(comma + 1));
  } catch (_) {
    return null;
  }
}
