import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/services/listing_page_cache.dart';

void main() {
  test('a cached listing reopens without another fetch', () {
    final cache = ListingPageCache(ttl: const Duration(minutes: 3));
    final pages = MPages(list: [], hasNextPage: false);
    cache.set('1|popular|1|0', pages);

    final miss = Stopwatch()..start();
    final first = cache.get('1|popular|1|0');
    miss.stop();

    expect(first, same(pages));
    expect(miss.elapsedMicroseconds, lessThan(5000));
    cache.clearSource(1);
    expect(cache.get('1|popular|1|0'), isNull);
  });
}
