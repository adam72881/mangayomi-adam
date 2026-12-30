import 'dart:async';

import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/episode_page_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'get_detail.g.dart';

@riverpod
Future<MManga> getDetail(
  Ref ref, {
  required String url,
  required Source source,
}) async {
  final proxyServer = ref.read(androidProxyServerStateProvider);
  final cancelToken = IsolateCancelToken();
  final releaseKeepAlive = keepSourceCallAlive(ref, cancelToken);
  try {
    return await getIsolateService.get<MManga>(
      url: url,
      source: source,
      serviceType: 'getDetail',
      query: episodePageStore.resumeFor(source.id, url),
      proxyServer: proxyServer,
      cancelToken: cancelToken,
    );
  } finally {
    releaseKeepAlive();
  }
}
