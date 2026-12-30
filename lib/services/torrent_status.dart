/// Dati del motore locale. Peer noti, connessioni e fonti complete non sono equivalenti.
class TorrentStatus {
  const TorrentStatus({
    required this.peers,
    required this.activePeers,
    required this.bytesDownloaded,
    required this.fileSizeBytes,
    required this.files,
    this.seeders,
    this.received,
  });

  final int peers;
  final int activePeers;
  final int? seeders;
  final int? received;
  final int bytesDownloaded;
  final int fileSizeBytes;
  final List<String> files;

  // Compatibile con il vecchio motore che comunicava solo i byte su disco.
  int get transferred => received ?? bytesDownloaded;
  int get bufferPercent => fileSizeBytes <= 0
      ? 0
      : ((bytesDownloaded / fileSizeBytes) * 100).round().clamp(0, 100);

  factory TorrentStatus.fromJson(Map<String, dynamic> json) {
    final torrents = json['Torrents'] ?? json['torrents'];
    final first =
        torrents is List && torrents.isNotEmpty && torrents.first is Map
        ? Map<String, dynamic>.from(torrents.first as Map)
        : json;
    final files = first['Files'] ?? first['files'];
    final onDisk = files is Map ? (files['OnDisk'] ?? files['onDisk']) : null;
    final onTorrent = files is Map
        ? (files['OnTorrent'] ?? files['onTorrent'])
        : null;
    var downloaded = 0;
    var size = 0;
    final names = <String>[];
    final all = onTorrent is List && onTorrent.isNotEmpty ? onTorrent : onDisk;
    if (all is List) {
      for (final file in all.whereType<Map>()) {
        size += (file['FileSizeBytes'] as num?)?.toInt() ?? 0;
        final name = file['FileName']?.toString();
        if (name != null && name.isNotEmpty) names.add(name);
      }
    }
    if (onDisk is List) {
      for (final file in onDisk.whereType<Map>()) {
        downloaded += (file['BytesDownloaded'] as num?)?.toInt() ?? 0;
      }
    }
    return TorrentStatus(
      peers: (first['TotalPeers'] as num?)?.toInt() ?? 0,
      activePeers: (first['ActivePeers'] as num?)?.toInt() ?? 0,
      seeders: (first['ConnectedSeeders'] as num?)?.toInt(),
      received: (first['BytesReadUsefulData'] as num?)?.toInt(),
      bytesDownloaded: downloaded,
      fileSizeBytes: size,
      files: names,
    );
  }
}
