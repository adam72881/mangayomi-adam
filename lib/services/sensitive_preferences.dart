import 'package:mangayomi/eval/model/source_preference.dart';

final _sensitiveKey = RegExp(
  r'password|token|secret|cookie|session|auth|api[_-]?key',
  caseSensitive: false,
);

/// Preferences that must not leave the device in a settings export.
bool preferenceIsSensitive(SourcePreference preference) {
  if (preference.sensitive == true) return true;
  final key = preference.key ?? '';
  if (_sensitiveKey.hasMatch(key)) return true;
  final edit = preference.editTextPreference;
  if (edit == null) return false;
  final text =
      '${edit.dialogTitle ?? ''} ${edit.title ?? ''} ${edit.text ?? ''}';
  return _sensitiveKey.hasMatch(text);
}

/// Export payload with sensitive values removed. The key stays, the value does not.
List<Map<String, dynamic>> exportablePreferences(
  List<SourcePreference> preferences,
) {
  return [
    for (final preference in preferences)
      if (!preferenceIsSensitive(preference)) preference.toJson(),
  ];
}

/// Import must not replace a sensitive value that is already stored.
bool importMayWritePreference(SourcePreference incoming) {
  return !preferenceIsSensitive(incoming);
}
