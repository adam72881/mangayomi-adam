/// Playlist detection uses the URI path, lowercased, and ignores the query.
bool isHlsPlaylistUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  final path = (uri?.path.isNotEmpty == true ? uri!.path : url.split('?').first)
      .toLowerCase();
  return path.endsWith('.m3u8') || path.endsWith('.m3u');
}
