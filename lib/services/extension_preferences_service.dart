import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/services/episode_pages.dart';

import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/get_source_preference.dart';
import 'package:mangayomi/services/isolate_service.dart';

import 'package:mangayomi/eval/aidoku/aidoku_ext_dart.dart' as aidoku;

final _preferenceLoads = <int>{};
final asianPlaybackRevision = ValueNotifier<int>(0);

bool changesAsianPlayback(int? id, String? key) =>
    id == asianSourceId &&
    (key == 'asian_98t_playback' || key == 'asian_stremio_local');

Future<void> setPreferenceSetting(
  SourcePreference sourcePreference,
  Source source, {
  bool userChange = true,
}) async {
  final sourcePref = sourcePreferenceRepository.findByKey(
    source.id,
    sourcePreference.key,
  );
  try {
    await sourcePreferenceRepository.save(sourcePreference, source, sourcePref);
    if (userChange && changesAsianPlayback(source.id, sourcePreference.key)) {
      getIsolateService.clearSourceCaches(source.id!);
      asianPlaybackRevision.value++;
    }
    // Optional hook. A source that does not define it returns immediately.
    unawaited(_notifyPreferenceChanged(source, sourcePreference));
  } catch (error) {
    recordDiagnosis(
      kind: 'preference',
      sourceName: source.name,
      message: error.toString(),
    );
  }

  if ((source.sourceCodeLanguage == SourceCodeLanguage.aidoku ||
          source.sourceCodeLanguage == SourceCodeLanguage.lnreader) &&
      sourcePreference.key != null) {
    final key = sourcePreference.key!;
    dynamic val;
    if (sourcePreference.listPreference != null) {
      final p = sourcePreference.listPreference!;
      val =
          (p.entryValues != null &&
              p.valueIndex != null &&
              p.valueIndex! < p.entryValues!.length)
          ? p.entryValues![p.valueIndex!]
          : p.valueIndex;
    } else if (sourcePreference.checkBoxPreference != null) {
      val = sourcePreference.checkBoxPreference!.value;
    } else if (sourcePreference.switchPreferenceCompat != null) {
      val = sourcePreference.switchPreferenceCompat!.value;
    } else if (sourcePreference.multiSelectListPreference != null) {
      val = sourcePreference.multiSelectListPreference!.values;
    } else if (sourcePreference.editTextPreference != null) {
      val = sourcePreference.editTextPreference!.value;
    }
    if (val != null) {
      if (source.sourceCodeLanguage == SourceCodeLanguage.aidoku) {
        aidoku.SettingsStore.shared.setValue(key, val);
      } else if (source.sourceCodeLanguage == SourceCodeLanguage.lnreader &&
          source.id != null) {
        final str = val is String ? val : jsonEncode(val);
        final existing = sourcePreferenceRepository.findStringValueByKey(
          source.id,
          key,
        );
        unawaited(
          sourcePreferenceRepository
              .saveStringValue(source.id!, key, str, existing)
              .catchError((_) {}),
        );
      }
    }
  }
}

dynamic getPreferenceValue(int sourceId, String key, {Source? source}) {
  final sourcePreference = getSourcePreferenceEntry(
    key,
    sourceId,
    source: source,
  );

  if (sourcePreference.listPreference != null) {
    final pref = sourcePreference.listPreference!;
    return pref.entryValues![pref.valueIndex!];
  } else if (sourcePreference.checkBoxPreference != null) {
    return sourcePreference.checkBoxPreference!.value;
  } else if (sourcePreference.switchPreferenceCompat != null) {
    return sourcePreference.switchPreferenceCompat!.value;
  } else if (sourcePreference.editTextPreference != null) {
    return sourcePreference.editTextPreference!.value;
  } else if (sourcePreference.buttonPreference != null) {
    return null;
  }
  return sourcePreference.multiSelectListPreference?.values;
}

/// [source], when given, is the source asking for its own setting. Its
/// defaults come from its code, and while it is being installed the stored
/// copy has none yet: a source that read a setting in getHeaders() could
/// never be installed, the button just stopping without a word (#1064).
SourcePreference getSourcePreferenceEntry(
  String key,
  int sourceId, {
  Source? source,
}) {
  SourcePreference? sourcePreference = sourcePreferenceRepository.findByKey(
    sourceId,
    key,
  );
  if (sourcePreference == null) {
    final withCode = (source?.sourceCode?.isNotEmpty ?? false)
        ? source!
        : sourceRepository.getById(sourceId)!;
    if (!_preferenceLoads.add(sourceId)) {
      throw StateError(
        'Preference "$key" was read while settings were still loading',
      );
    }
    try {
      sourcePreference = getSourcePreference(source: withCode).firstWhere(
        (element) => element.key == key,
        orElse: () => throw StateError('Error when getting source preference'),
      );
      unawaited(
        setPreferenceSetting(sourcePreference, withCode, userChange: false),
      );
    } finally {
      _preferenceLoads.remove(sourceId);
    }
  }

  return sourcePreference;
}

String getSourcePreferenceStringValue(
  int sourceId,
  String key,
  String defaultValue,
) {
  SourcePreferenceStringValue? sourcePreferenceStringValue =
      sourcePreferenceRepository.findStringValueByKey(sourceId, key);
  if (sourcePreferenceStringValue == null) {
    setSourcePreferenceStringValue(sourceId, key, defaultValue);
    return defaultValue;
  }

  return sourcePreferenceStringValue.value ?? "";
}

Future<void> _notifyPreferenceChanged(
  Source source,
  SourcePreference preference,
) async {
  if (source.sourceCodeLanguage != SourceCodeLanguage.javascript) return;
  try {
    await getIsolateService.get<bool>(
      source: source,
      serviceType: 'onPreferenceChanged',
      query: preference.key,
      url: jsonEncode(
        getPreferenceValue(source.id!, preference.key!, source: source),
      ),
      proxyServer: '',
    );
  } catch (_) {}
}

Future<void> setSourcePreferenceStringValue(
  int sourceId,
  String key,
  String value,
) async {
  final sourcePref = sourcePreferenceRepository.findStringValueByKey(
    sourceId,
    key,
  );
  await sourcePreferenceRepository.saveStringValue(
    sourceId,
    key,
    value,
    sourcePref,
  );
}
