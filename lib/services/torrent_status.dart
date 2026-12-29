/// Live torrent counters shown over the player.
class TorrentStatus {
  const TorrentStatus({
    required this.peers,
    required this.activePeers,
    required this.bytesDownloaded,
    required this.fileSizeBytes,
    required this.files,
  });

  final int peers;
  final int activePeers;
  final int bytesDownloaded;
  final int fileSizeBytes;
  final List<String> files;

  int get bufferPercent {
    if (fileSizeBytes <= 0) return 0;
    final percent = ((bytesDownloaded / fileSizeBytes) * 100).round();
    if (percent < 0) return 0;
    if (percent > 100) return 100;
    return percent;
  }

  factory TorrentStatus.fromJson(Map<String, dynamic> json) {
    final torrents = json['Torrents'] ?? json['torrents'];
    final first = torrents is List && torrents.isNotEmpty && torrents.first is Map
        ? Map<String, dynamic>.from(torrents.first as Map)
        : json;
    final files = first['Files'] ?? first['files'];
    final onDisk = files is Map ? (files['OnDisk'] ?? files['onDisk']) : null;
    var downloaded = 0;
    var size = 0;
    final names = <String>[];
    if (onDisk is List) {
      for (final file in onDisk) {
        if (file is! Map) continue;
        downloaded += (file['BytesDownloaded'] as num?)?.toInt() ?? 0;
        size += (file['FileSizeBytes'] as num?)?.toInt() ?? 0;
        final name = file['FileName']?.toString();
        if (name != null && name.isNotEmpty) names.add(name);
      }
    }
    return TorrentStatus(
      peers: (first['TotalPeers'] as num?)?.toInt() ?? 0,
      activePeers: (first['ActivePeers'] as num?)?.toInt() ?? 0,
      bytesDownloaded: downloaded,
      fileSizeBytes: size,
      files: names,
    );
  }
}
