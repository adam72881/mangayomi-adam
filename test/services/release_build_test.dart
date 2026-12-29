import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/modules/more/about/providers/check_for_update.dart';
import 'package:mangayomi/services/listing_page_cache.dart';

void main() {
  test('same version with a higher build is a newer release', () {
    expect(
      releaseIsNewer(
        remoteVersion: '0.9.98',
        remoteBuild: '135',
        localVersion: '0.9.98',
        localBuild: '134',
      ),
      isTrue,
    );
    expect(
      releaseIsNewer(
        remoteVersion: '0.9.98',
        remoteBuild: '134',
        localVersion: '0.9.98',
        localBuild: '134',
      ),
      isFalse,
    );
    expect(
      releaseIsNewer(
        remoteVersion: '0.9.99',
        remoteBuild: '1',
        localVersion: '0.9.98',
        localBuild: '200',
      ),
      isTrue,
    );
  });

  test('clearing the listing cache drops every stored page', () {
    final cache = ListingPageCache();
    cache.set('1|popular|1|0', MPages(list: [], hasNextPage: false));
    expect(cache.length, 1);
    cache.clear();
    expect(cache.length, 0);
  });
}
