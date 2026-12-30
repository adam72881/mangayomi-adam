import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/services/saved_source_filters.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/services/playback_error.dart';
import 'package:mangayomi/services/torrent_status.dart';

void main() {
  test('141: i peer noti non sono fonti complete, i byte su disco non sono il buffer', () {
    TorrentStatus state(int active, int bytes) => TorrentStatus.fromJson({
      'TotalPeers': 43,
      'ActivePeers': active,
      'ConnectedSeeders': 0,
      'BytesReadUsefulData': bytes,
      'Files': {
        'OnDisk': [],
        'OnTorrent': [
          {'FileName': 'A.mp4', 'FileSizeBytes': 1000},
          {'FileName': 'B.mp4', 'FileSizeBytes': 1200},
        ],
      },
    });
    final waiting = state(1, 0);
    expect(waiting.activePeers, 1);
    expect(waiting.seeders, 0);
    expect(waiting.fileSizeBytes, 2200);
    expect(waiting.files.length, 2);
    const message =
        'Failed to open http://127.0.0.1:52110/torrent/stream?infohash=prova&file=privato';
    expect(
      torrentPlaybackError(message, waiting).reason,
      contains('Non sono ancora arrivati'),
    );
    expect(
      torrentPlaybackError(message, waiting).detail,
      isNot(contains('privato')),
    );
    expect(
      torrentPlaybackError(message, state(0, 0)).reason,
      contains('Nessuno è connesso'),
    );
    expect(
      torrentPlaybackError(message, state(1, 900)).reason,
      contains('Sono arrivati dati'),
    );
    expect(
      torrentPlaybackError('decoder error', waiting).reason,
      contains('formato'),
    );
    expect(
      describePlaybackError('connection refused: motore torrent').reason,
      contains('non risponde'),
    );
    expect(
      describePlaybackError('Errore torrent').reason,
      isNot(contains('abbastanza fonti')),
    );
  });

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

  test('a partial episode page keeps its cursor and page counts', () {
    final page = MEpisodePage.fromJson({
      'episodes': [
        {'id': 'ep-1', 'name': 'Uno', 'url': '/1', 'duration': '24 min'},
      ],
      'partial': true,
      'pagesDone': 1,
      'pagesTotal': 4,
      'cursor': '2',
    });
    expect(page.partial, isTrue);
    expect(page.pagesTotal, 4);
    expect(page.episodes.single.id, 'ep-1');
  });

  test('playback errors name the playlist, the link, and a timeout', () {
    expect(
      describePlaybackError('Failed to load master playlist').reason,
      contains('playlist principale'),
    );
    expect(describePlaybackError('HTTP 403').reason, contains('rifiutato'));
    expect(
      describePlaybackError('HTTP 410 expired').reason,
      contains('scaduto'),
    );
    expect(
      describePlaybackError('connection timeout').reason,
      contains('troppo tempo'),
    );
  });

  test('a dependent filter stays hidden until its parent matches', () {
    final parent = SelectFilter(null, 'Tipo', 1, const [], 'SelectFilter');
    final child = SelectFilter(
      null,
      'Stato',
      0,
      const [],
      'SelectFilter',
      dependsOn: 'Tipo',
      showWhen: '1',
    );
    expect(filterIsVisible(child, [parent, child]), isTrue);
    parent.state = 0;
    expect(filterIsVisible(child, [parent, child]), isFalse);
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
