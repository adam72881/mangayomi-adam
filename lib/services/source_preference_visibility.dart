import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/services/extension_preferences_service.dart';

/// A dependent setting stays hidden until the preference named by [dependsOn]
/// has the value [showWhen]. An empty [showWhen] shows the row for any value.
bool preferenceIsVisible(
  SourcePreference preference,
  List<SourcePreference> all,
) {
  final dependsOn = preference.dependsOn?.trim() ?? '';
  if (dependsOn.isEmpty) return true;
  for (final other in all) {
    if (other.key != dependsOn) continue;
    final value = preferenceValueText(other);
    final showWhen = preference.showWhen ?? '';
    return showWhen.isEmpty || value == showWhen;
  }
  return false;
}

/// The value a dependent setting compares with [showWhen].
String preferenceValueText(SourcePreference preference) {
  if (preference.listPreference != null) {
    final pref = preference.listPreference!;
    final index = pref.valueIndex ?? 0;
    final values = pref.entryValues ?? const <String>[];
    if (index >= 0 && index < values.length) return values[index];
    return '$index';
  }
  if (preference.checkBoxPreference != null) {
    return '${preference.checkBoxPreference!.value ?? false}';
  }
  if (preference.switchPreferenceCompat != null) {
    return '${preference.switchPreferenceCompat!.value ?? false}';
  }
  if (preference.editTextPreference != null) {
    return preference.editTextPreference!.value ?? '';
  }
  if (preference.multiSelectListPreference != null) {
    return (preference.multiSelectListPreference!.values ?? const <String>[])
        .join(',');
  }
  return '';
}

/// Copies saved values onto a freshly declared preference list.
List<SourcePreference> mergePreferenceValues(
  List<SourcePreference> fresh,
  List<SourcePreference> stored,
) {
  final byKey = {for (final pref in stored) pref.key: pref};
  for (final pref in fresh) {
    final previous = byKey[pref.key];
    if (previous == null) continue;
    pref.id = previous.id;
    pref.sourceId = previous.sourceId;
    if (pref.editTextPreference != null &&
        previous.editTextPreference?.value != null) {
      pref.editTextPreference!.value = previous.editTextPreference!.value;
    }
    if (pref.checkBoxPreference != null &&
        previous.checkBoxPreference?.value != null) {
      pref.checkBoxPreference!.value = previous.checkBoxPreference!.value;
    }
    if (pref.switchPreferenceCompat != null &&
        previous.switchPreferenceCompat?.value != null) {
      pref.switchPreferenceCompat!.value =
          previous.switchPreferenceCompat!.value;
    }
    if (pref.listPreference != null &&
        previous.listPreference?.valueIndex != null) {
      pref.listPreference!.valueIndex = previous.listPreference!.valueIndex;
    }
    if (pref.multiSelectListPreference != null &&
        previous.multiSelectListPreference?.values != null) {
      pref.multiSelectListPreference!.values =
          previous.multiSelectListPreference!.values;
    }
  }
  return fresh;
}

/// Saved values, with the declared sensitive flag copied by key.
List<SourcePreference> preferencesForExport(
  List<SourcePreference> declared,
  List<SourcePreference> stored,
) {
  final merged = mergePreferenceValues(declared, stored);
  final byKey = {for (final pref in declared) pref.key: pref};
  for (final pref in merged) {
    final declaredPref = byKey[pref.key];
    if (declaredPref?.sensitive != null) {
      pref.sensitive = declaredPref!.sensitive;
    }
  }
  return merged;
}

/// Reads one preference value without throwing when the key is a button.
Object? preferenceValueOrNull(SourcePreference preference) {
  try {
    return getPreferenceValue(preference.sourceId ?? 0, preference.key ?? '');
  } catch (_) {
    return preferenceValueText(preference);
  }
}
