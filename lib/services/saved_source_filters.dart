import 'dart:convert';

import 'package:mangayomi/eval/model/filter.dart';

import 'package:mangayomi/repositories/source_preference_repository.dart';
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

/// True when this source already has a saved filter selection.
///
/// Reads the stored row directly. The usual getter writes an empty default.
bool sourceHasSavedFilters(int sourceId) {
  final raw =
      sourcePreferenceRepository
          .findStringValueByKey(sourceId, _filterKey)
          ?.value ??
      '';
  return raw.trim().isNotEmpty;
}

List<dynamic> restoreSourceFilters(int sourceId, List<dynamic> fresh) {
  try {
    final raw =
        sourcePreferenceRepository
            .findStringValueByKey(sourceId, _filterKey)
            ?.value ??
        '';
    if (raw.isEmpty) return fresh;
    final saved = fromJsonFilterValuesToList(jsonDecode(raw) as List);
    return mergeSavedFilterList(fresh, saved);
  } catch (_) {
    return fresh;
  }
}

// Il foglio modifica le selezioni sul posto. La ricerca osservata e i
// valori usati da Ripristina devono avere oggetti distinti, anche nei gruppi.
List<dynamic> copySourceFilters(List<dynamic> filters) =>
    fromJsonFilterValuesToList(filterValuesListToJson(filters));

List<dynamic> mergeSavedFilterList(List<dynamic> fresh, List<dynamic> saved) {
  final byName = <String, dynamic>{
    for (final filter in saved)
      if (_filterName(filter) != null) _filterName(filter)!: filter,
  };
  return [
    for (final filter in fresh)
      _mergeFilter(filter, byName[_filterName(filter)]),
  ];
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
  if (fresh is GroupFilter && saved is GroupFilter) {
    fresh.state = mergeSavedFilterList(fresh.state, saved.state);
    return fresh;
  }
  try {
    if (fresh is SelectFilter && saved is SelectFilter) {
      fresh.state = _selectIndex(fresh, saved);
      return fresh;
    }
    if (fresh is SortFilter && saved is SortFilter) {
      fresh.state.index = _sortIndex(fresh, saved);
      fresh.state.ascending = saved.state.ascending;
      return fresh;
    }
    fresh.state = saved.state;
  } catch (_) {}
  return fresh;
}

/// Prefer the saved option value, then its name, then the old index.
int _selectIndex(SelectFilter fresh, SelectFilter saved) {
  final savedIndex = saved.state;
  String? savedValue;
  String? savedName;
  if (savedIndex >= 0 && savedIndex < saved.values.length) {
    final option = saved.values[savedIndex];
    if (option is SelectFilterOption) {
      savedValue = option.value;
      savedName = option.name;
    }
  }
  if (savedValue != null) {
    for (var i = 0; i < fresh.values.length; i++) {
      final option = fresh.values[i];
      if (option is SelectFilterOption && option.value == savedValue) return i;
    }
  }
  if (savedName != null) {
    for (var i = 0; i < fresh.values.length; i++) {
      final option = fresh.values[i];
      if (option is SelectFilterOption && option.name == savedName) return i;
    }
  }
  if (savedIndex >= 0 && savedIndex < fresh.values.length) return savedIndex;
  return fresh.state;
}

int _sortIndex(SortFilter fresh, SortFilter saved) {
  final savedIndex = saved.state.index;
  String? savedValue;
  String? savedName;
  if (savedIndex >= 0 && savedIndex < saved.values.length) {
    final option = saved.values[savedIndex];
    if (option is SelectFilterOption) {
      savedValue = option.value;
      savedName = option.name;
    }
  }
  if (savedValue != null) {
    for (var i = 0; i < fresh.values.length; i++) {
      final option = fresh.values[i];
      if (option is SelectFilterOption && option.value == savedValue) return i;
    }
  }
  if (savedName != null) {
    for (var i = 0; i < fresh.values.length; i++) {
      final option = fresh.values[i];
      if (option is SelectFilterOption && option.name == savedName) return i;
    }
  }
  if (savedIndex >= 0 && savedIndex < fresh.values.length) return savedIndex;
  return fresh.state.index;
}

/// True when [current] is not the extension's default selection.
bool listingFiltersActive(List<dynamic> current, List<dynamic> defaults) {
  if (current.isEmpty) return false;
  return jsonEncode(filterValuesListToJson(current)) !=
      jsonEncode(filterValuesListToJson(defaults));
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
