import 'dart:convert';

import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/services/extension_preferences_service.dart';

const _filterKey = '__saved_filters';

/// Last applied filter values for one extension.
Future<void> saveSourceFilters(int sourceId, List<dynamic> filters) {
  return setSourcePreferenceStringValue(
    sourceId,
    _filterKey,
    jsonEncode(filterValuesListToJson(filters)),
  );
}

List<dynamic> restoreSourceFilters(int sourceId, List<dynamic> fresh) {
  try {
    final raw = getSourcePreferenceStringValue(sourceId, _filterKey, '');
    if (raw.isEmpty) return fresh;
    final saved = fromJsonFilterValuesToList(jsonDecode(raw) as List);
    final byName = <String, dynamic>{
      for (final filter in saved)
        if (_filterName(filter) != null) _filterName(filter)!: filter,
    };
    return [
      for (final filter in fresh) _mergeFilter(filter, byName[_filterName(filter)]),
    ];
  } catch (_) {
    return fresh;
  }
}

String? _filterName(dynamic filter) {
  try {
    return filter.name as String?;
  } catch (_) {
    return null;
  }
}

dynamic _mergeFilter(dynamic fresh, dynamic saved) {
  if (saved == null) return fresh;
  try {
    fresh.state = saved.state;
  } catch (_) {}
  return fresh;
}

/// A dependent filter stays hidden until its parent matches [showWhen].
bool filterIsVisible(dynamic filter, List<dynamic> all) {
  String? dependsOn;
  String? showWhen;
  try {
    dependsOn = filter.dependsOn as String?;
    showWhen = filter.showWhen as String?;
  } catch (_) {
    return true;
  }
  if (dependsOn == null || dependsOn.isEmpty) return true;
  for (final other in all) {
    if (_filterName(other) != dependsOn) continue;
    final state = '${other.state}';
    return showWhen == null || showWhen.isEmpty || state == showWhen;
  }
  return false;
}
