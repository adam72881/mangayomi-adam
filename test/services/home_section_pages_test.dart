import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_home_section.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/services/home_section_pages.dart';

void main() {
  test('getSection paging appends new links and keeps hasNextPage', () {
    final first = MHomeSection(
      id: 'top',
      title: 'In evidenza',
      layout: 'grid',
      items: [MManga(name: 'One', link: '/1')],
      hasNextPage: true,
    );
    final second = MHomeSection(
      id: 'top',
      title: 'In evidenza',
      layout: 'grid',
      items: [
        MManga(name: 'One again', link: '/1'),
        MManga(name: 'Two', link: '/2'),
      ],
      hasNextPage: false,
    );

    final merged = appendSectionPage(first, second);
    expect(merged.items.map((item) => item.link), ['/1', '/2']);
    expect(merged.hasNextPage, isFalse);
    expect(merged.layout, 'grid');
  });
}
