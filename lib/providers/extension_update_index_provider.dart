import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/extension_update_index.dart';

/// Bumps whenever the reconciled extension index is published or withdrawn.
final extensionUpdateIndexRevisionProvider = StreamProvider<int>((ref) {
  return extensionUpdateIndex.revisions;
});
