import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/eval/model/m_manga.dart';

void main() {
  test(
    '139: blocchi delle vecchie versioni e testo tradotto una volta sola',
    () {
      final page = MForumPage.fromJson({
        'pagesTotal': '174',
        'posts': [
          {
            'originalUrl': '/messaggio',
            'avatarUrl': '/utente',
            'dateUpload': 1710000000,
            'text': 'Ciao',
            'blocks': [
              {'type': 'text', 'text': 'Ciao'},
              {
                'type': 'video',
                'episode': {
                  'url': '/video',
                  'name': 'Titolo',
                  'thumbnailUrl': '/foto',
                  'id': 'ep',
                },
              },
              {'type': 'link', 'text': 'Album', 'url': '/album'},
              {'type': 'spoiler', 'text': 'Non mostrare'},
            ],
          },
        ],
      });
      final post = page.posts.single;
      expect(page.totalPages, 174);
      expect(post.plainText, 'Ciao');
      expect(post.url, '/messaggio');
      expect(post.avatar, '/utente');
      expect(post.videoFor('/video')?.episodeId, 'ep');
      expect(post.videoFor('/video')?.title, 'Titolo');
      expect(post.videoFor('/video')?.thumbnailUrl, '/foto');
      expect(forumDateLabel(post.date), forumDateLabel('1710000000000'));
      expect(forumDateLabel(post.date), contains('mar 2024'));
      expect(forumDateLabel('Ieri'), 'Ieri');
    },
  );

  test('parses a forum page with blocks, attachments, and cursor', () {
    final page = MForumPage.fromJson({
      'posts': [
        {
          'id': 'p1',
          'author': 'Ada',
          'avatar': 'https://example.com/a.png',
          'date': '1710000000000',
          'text': 'Ciao',
          'html': '<p>Ciao</p>',
          'url': 'https://example.com/t/1#p1',
          'blocks': [
            {'type': 'text', 'text': 'Ciao'},
            {'type': 'quote', 'author': 'Bob', 'text': 'Prima'},
            {'type': 'video', 'url': 'https://example.com/watch/1'},
            {
              'type': 'spoiler',
              'text': 'Segreto',
              'blocks': [
                {'type': 'text', 'text': 'dentro'},
              ],
            },
          ],
          'attachments': [
            {'url': 'https://example.com/a.mp4', 'mime': 'video/mp4'},
          ],
        },
      ],
      'hasNextPage': true,
      'cursor': '2',
      'page': 1,
      'totalPages': 4,
    });

    expect(page.posts, hasLength(1));
    expect(page.hasNextPage, isTrue);
    expect(page.cursor, '2');
    expect(page.page, 1);
    expect(page.totalPages, 4);
    final post = page.posts.single;
    expect(post.id, 'p1');
    expect(post.author, 'Ada');
    expect(post.hasVideo, isTrue);
    expect(post.videoUrl, 'https://example.com/watch/1');
    expect(post.blocks.map((b) => b.type), [
      'text',
      'quote',
      'video',
      'spoiler',
    ]);
    expect(post.plainText, contains('Ciao'));
  });

  test('video-only filter keeps posts that contain a video', () {
    final posts = [
      MForumPost(id: '1', text: 'solo testo'),
      MForumPost(
        id: '2',
        blocks: [MForumBlock(type: 'video', url: 'https://v.example/1')],
      ),
    ];
    expect(forumPostsWithVideo(posts).map((p) => p.id), ['2']);
  });

  test('Vai a pagina accepts a page inside the known range', () {
    expect(parseForumPageNumber('3', totalPages: 4), 3);
    expect(parseForumPageNumber('0', totalPages: 4), isNull);
    expect(parseForumPageNumber('5', totalPages: 4), isNull);
    expect(parseForumPageNumber('abc'), isNull);
    expect(parseForumPageNumber('2'), 2);
  });

  test('detail payload reads hasDiscussion', () {
    final manga = MManga.fromJson({
      'name': 'Thread',
      'link': '/t/1',
      'hasDiscussion': true,
    });
    expect(manga.hasDiscussion, isTrue);
    expect(MManga.fromJson({'name': 'Other'}).hasDiscussion, isFalse);
  });
}
