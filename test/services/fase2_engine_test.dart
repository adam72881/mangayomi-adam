import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/services/playback_error.dart';
import 'package:mangayomi/services/torrent_status.dart';

void main() {
  test('episode pages read chapters, cursor, and the next-page flag', () {
    final page = MEpisodePage.fromJson({
      'episodes': [
        {'name': 'Episodio 1', 'url': '/e/1'},
      ],
      'hasNextPage': true,
      'cursor': 'next-2',
    });
    expect(page.episodes.single.name, 'Episodio 1');
    expect(page.hasNextPage, isTrue);
    expect(page.cursor, 'next-2');
  });

  test('playback errors name the playlist, the link, and a timeout', () {
    expect(
      describePlaybackError('Failed to load master playlist').reason,
      contains('playlist principale'),
    );
    expect(
      describePlaybackError('HTTP 403').reason,
      contains('rifiutato'),
    );
    expect(
      describePlaybackError('HTTP 410 expired').reason,
      contains('scaduto'),
    );
    expect(
      describePlaybackError('connection timeout').reason,
      contains('troppo tempo'),
    );
  });

  test('torrent status reports peers and buffer percent', () {
    final status = TorrentStatus.fromJson({
      'Torrents': [
        {
          'TotalPeers': 8,
          'ActivePeers': 3,
          'Files': {
            'OnDisk': [
              {
                'FileName': 'ep1.mkv',
                'BytesDownloaded': 50,
                'FileSizeBytes': 100,
              },
            ],
          },
        },
      ],
    });
    expect(status.activePeers, 3);
    expect(status.peers, 8);
    expect(status.bufferPercent, 50);
    expect(status.files, ['ep1.mkv']);
  });
}
