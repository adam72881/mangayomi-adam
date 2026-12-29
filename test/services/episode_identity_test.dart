import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/episode_identity.dart';

void main() {
  test('a stable id is the primary key and a missing id falls back to the URL', () {
    expect(
      episodeIdentityKey(extensionId: 'ep-9', url: '/e/9'),
      'id:ep-9',
    );
    expect(episodeIdentityKey(url: '/e/9'), '/e/9');
  });

  test('0.9.7 history still matches by URL, then the stable id is stored', () {
    final stored = Chapter(
      mangaId: 1,
      name: 'Episodio 1',
      url: '/e/1',
      isRead: true,
      lastPageRead: '4',
    );
    final matched = matchStoredEpisode(
      [stored],
      extensionId: 'stable-1',
      url: '/e/1',
    );
    expect(matched, same(stored));
    expect(matched!.isRead, isTrue);
    expect(matched.lastPageRead, '4');

    stored.extensionId = 'stable-1';
    final byId = matchStoredEpisode(
      [stored],
      extensionId: 'stable-1',
      url: '/e/1-moved',
    );
    expect(byId, same(stored));
  });
}
