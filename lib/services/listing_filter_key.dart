import 'dart:convert';

import 'package:mangayomi/eval/model/filter.dart';

/// Stable cache fragment for the filters a listing request will send.
///
/// The previous key used only the filter count, so two different selections
/// of the same length reused the wrong page.
String listingFilterCacheKey(List<dynamic> filters) {
  if (filters.isEmpty) return '0';
  final encoded = jsonEncode(_canonical(filterValuesListToJson(filters)));
  return _fnv1a(encoded);
}

Object? _canonical(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => '$key').toList()..sort();
    return {for (final key in keys) key: _canonical(value[key])};
  }
  if (value is List) {
    return [for (final item in value) _canonical(item)];
  }
  return value;
}

String _fnv1a(String input) {
  var hash = 0x811c9dc5;
  for (final unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
