/// A video is a torrent when the URL is a magnet or a .torrent file, or when
/// the extension marks that video. The source type is only a fallback for
/// older torrent sources whose URLs are not magnets.
bool videoIsTorrent({
  required String url,
  bool? isTorrent,
  String? type,
  bool sourceIsTorrent = false,
}) {
  if (isTorrent == true) return true;
  final kind = (type ?? '').trim().toLowerCase();
  if (kind == 'torrent' || kind == 'magnet') return true;
  final lower = url.trim().toLowerCase();
  if (lower.startsWith('magnet:')) return true;
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? lower;
  if (path.endsWith('.torrent')) return true;
  if (isTorrent == false || kind == 'http' || kind == 'hls') return false;
  return sourceIsTorrent;
}
