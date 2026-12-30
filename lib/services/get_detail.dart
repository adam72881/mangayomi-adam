import 'dart:async';

import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'get_detail.g.dart';

@riverpod
Future<MManga> getDetail(
  Ref ref, {
  required String url,
  required Source source,
}) async {
  // ref.read closes its subscription immediately. Without keepAlive the
  // autoDispose provider is torn down on the next microtask and onDispose
  // cancels the source call while the detail page is still opening.
  final keepAlive = ref.keepAlive();
  final proxyServer = ref.read(androidProxyServerStateProvider);
  final cancelToken = IsolateCancelToken();
  ref.onDispose(cancelToken.cancel);

  try {
    return await getIsolateService.get<MManga>(
      url: url,
      source: source,
      serviceType: 'getDetail',
      proxyServer: proxyServer,
      cancelToken: cancelToken,
    );
  } finally {
    keepAlive.close();
  }
}
