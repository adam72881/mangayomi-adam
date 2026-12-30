import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/listing_filters.dart';
import 'package:mangayomi/services/listing_filter_key.dart';
import 'package:mangayomi/services/listing_page_cache.dart';
import 'package:mangayomi/services/local_source_page.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'get_popular.g.dart';

@riverpod
Future<MPages?> getPopular(
  Ref ref, {
  required Source source,
  required int page,
}) async {
  if (source.name == "local" && source.lang == "") {
    return localSourcePage(
      (offset, limit) => mangaRepository.getLocalByItemTypeSortedByName(
        source.itemType,
        offset,
        limit,
      ),
      page,
    );
  }

  final filters = activeListingFilters[source.id] ?? const [];
  final cacheKey =
      '${source.id}|popular|$page|${listingFilterCacheKey(filters)}';
  if (!bypassListingCache) {
    final cached = listingPageCache.get(cacheKey);
    if (cached != null) return cached;
  }
  bypassListingCache = false;
  // Page 2 and global search read this provider once. keepAlive stops that
  // read from disposing the provider and cancelling the listing call.
  final keepAlive = ref.keepAlive();
  final cancelToken = IsolateCancelToken();
  ref.onDispose(cancelToken.cancel);
  try {
    final pages = await getIsolateService.get<MPages?>(
      page: page,
      source: source,
      filterList: filters,
      serviceType: 'getPopular',
      proxyServer: ref.read(androidProxyServerStateProvider),
      cancelToken: cancelToken,
    );
    if (pages != null) listingPageCache.set(cacheKey, pages);
    return pages;
  } finally {
    keepAlive.close();
  }
}
