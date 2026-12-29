import 'package:mangayomi/modules/anime/widgets/player_overlay_surface.dart';
import 'package:mangayomi/services/torrent_server.dart';
import 'package:mangayomi/services/torrent_status.dart';
import 'package:material_ui/material_ui.dart';

/// Samples torrent peer counts and download speed for the player overlay.
/// Info-hash of the video track currently playing, or empty when it is not a torrent.
String torrentInfoHash(String? trackId) =>
    Uri.tryParse(trackId ?? '')?.queryParameters['infohash'] ?? '';

class TorrentStatusSampler {
  TorrentStatus? status;
  int bytesPerSecond = 0;
  int _bytesAtLastSample = 0;
  DateTime? _sampleAt;

  Future<bool> refresh(String hash) async {
    final next = await MTorrentServer().status(hash);
    if (next == null) return false;
    final now = DateTime.now();
    final previousAt = _sampleAt;
    if (previousAt != null) {
      final seconds = now.difference(previousAt).inMilliseconds / 1000;
      if (seconds > 0) {
        bytesPerSecond = ((next.bytesDownloaded - _bytesAtLastSample) / seconds)
            .round();
      }
    }
    _bytesAtLastSample = next.bytesDownloaded;
    _sampleAt = now;
    status = next;
    return true;
  }
}

/// Peer and buffer line shown only while the current video is a torrent.
class TorrentStatusOverlay extends StatelessWidget {
  const TorrentStatusOverlay({
    super.key,
    required this.status,
    required this.bytesPerSecond,
    required this.left,
    required this.top,
  });

  final TorrentStatus status;
  final int bytesPerSecond;
  final double left;
  final double top;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      top: top,
      child: PlayerOverlaySurface(
        child: Text(
          'Peer ${status.activePeers}/${status.peers}'
          ' · ${(bytesPerSecond / 1024).toStringAsFixed(0)} KB/s'
          ' · buffer ${status.bufferPercent}%'
          '${status.files.isEmpty ? '' : ' · ${status.files.length} file'}',
        ),
      ),
    );
  }
}
