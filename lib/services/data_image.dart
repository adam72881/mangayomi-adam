import 'dart:convert';
import 'dart:typed_data';

final _decodedImages = <String, Uint8List>{};

/// Bytes of a data-image URL or a raw base64 image, or null otherwise.
///
/// Decoded bytes stay in a small memory cache so a list does not decode the
/// same cover again. The caller still paints lazily.
Uint8List? decodeDataImage(String? url) {
  if (url == null || url.isEmpty) return null;
  final cached = _decodedImages[url];
  if (cached != null) return cached;
  Uint8List? bytes;
  if (url.startsWith('data:image')) {
    final comma = url.indexOf(',');
    if (comma < 0) return null;
    try {
      bytes = base64Decode(url.substring(comma + 1));
    } catch (_) {
      return null;
    }
  } else if (_looksLikeRawBase64(url)) {
    try {
      final decoded = base64Decode(url.replaceAll(RegExp(r'\s+'), ''));
      if (_isImageBytes(decoded)) bytes = decoded;
    } catch (_) {
      return null;
    }
  }
  if (bytes == null) return null;
  if (_decodedImages.length > 80) _decodedImages.remove(_decodedImages.keys.first);
  _decodedImages[url] = bytes;
  return bytes;
}

bool _looksLikeRawBase64(String value) {
  if (value.length < 16 || value.contains('://') || value.contains('/')) {
    return false;
  }
  return RegExp(r'^[A-Za-z0-9+/=\s]+$').hasMatch(value);
}

bool _isImageBytes(Uint8List bytes) {
  if (bytes.length < 4) return false;
  final jpeg = bytes[0] == 0xFF && bytes[1] == 0xD8;
  final png = bytes[0] == 0x89 && bytes[1] == 0x50;
  final gif = bytes[0] == 0x47 && bytes[1] == 0x49;
  final webp = bytes.length > 11 && bytes[8] == 0x57 && bytes[9] == 0x45;
  return jpeg || png || gif || webp;
}
