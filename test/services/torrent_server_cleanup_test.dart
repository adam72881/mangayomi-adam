import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/services/torrent_server.dart';

void main() {
  test('140: il motore ritarda i metadati, il magnet non viene aggiunto due volte', () async {
    const hash = '1111111111111111111111111111111111111111';
    final magnet = Uri.parse('http://127.0.0.1:8080/torrent/play?magnet=prova');
    final calls = <Uri>[];
    final playlist = await readTorrentPlaylist(
      url: magnet,
      infoHash: hash,
      read: (url) async {
        calls.add(url);
        if (calls.length == 1) return http.Response('attesa', 504);
        return http.Response(
          '#EXTM3U\n#EXTINF:-1,prova.mp4\nhttp://127.0.0.1:8080/torrent/stream?infohash=$hash',
          200,
        );
      },
    );
    expect(playlist, contains('prova.mp4'));
    expect(calls, [
      magnet,
      magnet.replace(queryParameters: {'infohash': hash}),
    ]);
    expect(
      activeTorrentHashes({
        'Torrents': [
          {'InfoHash': hash},
        ],
      }),
      [hash],
    );
    expect(
      activeTorrentHashes([
        {'infoHash': hash},
      ]),
      [hash],
    );
  });

  test('140: nessun nuovo tentativo su errore definitivo o dopo l’uscita, attesa limitata', () async {
    var calls = 0;
    var stop = false;
    Future<String> play(int status, {bool close = false}) =>
        readTorrentPlaylist(
          url: Uri.parse('http://127.0.0.1:8080/torrent/play'),
          infoHash: '1111111111111111111111111111111111111111',
          cancelled: () => stop,
          read: (url) async {
            calls++;
            stop = close;
            return http.Response('nessun dato', status);
          },
        );
    await expectLater(
      play(404),
      throwsA(predicate((e) => '$e'.contains('404'))),
    );
    expect(calls, 1);
    calls = 0;
    await expectLater(
      play(504),
      throwsA(predicate((e) => '$e'.contains('peer'))),
    );
    expect(calls, 7);
    calls = 0;
    await expectLater(
      play(504, close: true),
      throwsA(predicate((e) => '$e'.contains('annullata'))),
    );
    expect(calls, 1);
  });

  group('MTorrentServer.normalizeInfoHash', () {
    test('normalizes 40-character hex hash to lowercase', () {
      const hexUpper = '4C811CA573A16A00F742512F58900609B2DE4190';
      const hexLower = '4c811ca573a16a00f742512f58900609b2de4190';
      expect(MTorrentServer.normalizeInfoHash(hexUpper), hexLower);
      expect(MTorrentServer.normalizeInfoHash(hexLower), hexLower);
      expect(MTorrentServer.normalizeInfoHash('  $hexUpper  '), hexLower);
    });

    test('converts 32-character base32 hash to 40-character hex', () {
      const base32 = 'JSCBJJTTSFWQB52CKEXVRQAGBGZNYQMQ';
      final hex = MTorrentServer.normalizeInfoHash(base32);
      expect(hex.length, 40);
      expect(RegExp(r'^[0-9a-f]{40}$').hasMatch(hex), isTrue);
    });

    test('leaves non-standard strings untouched', () {
      expect(MTorrentServer.normalizeInfoHash(''), '');
      expect(MTorrentServer.normalizeInfoHash('short'), 'short');
    });
  });

  group('Torrent stream infohash extraction logic', () {
    test('extracts infohash query parameter from stream URL', () {
      final uri = Uri.parse(
        'http://127.0.0.1:5000/torrent/stream?infohash=4c811ca573a16a00f742512f58900609b2de4190&file=0',
      );
      final infoHash = uri.queryParameters['infohash'];
      expect(infoHash, '4c811ca573a16a00f742512f58900609b2de4190');
    });

    test('extracts infohash from magnet URI with urn:btih', () {
      const magnetUrl =
          'magnet:?xt=urn:btih:4c811ca573a16a00f742512f58900609b2de4190&dn=Test';
      final match = RegExp(
        r'urn:btih:([a-zA-Z0-9]+)',
        caseSensitive: false,
      ).firstMatch(magnetUrl);
      expect(match, isNotNull);
      final hash = MTorrentServer.normalizeInfoHash(match!.group(1)!);
      expect(hash, '4c811ca573a16a00f742512f58900609b2de4190');
    });
  });
}
