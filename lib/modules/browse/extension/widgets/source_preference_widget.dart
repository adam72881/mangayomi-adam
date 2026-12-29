import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/modules/browse/extension/providers/extension_preferences_providers.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/source_preference_visibility.dart';

/// An extension's own settings, as it declares them: text, a box to tick, a
/// switch, one value of a list, or several.
class SourcePreferenceWidget extends StatefulWidget {
  final List<SourcePreference> sourcePreference;
  final Source source;
  const SourcePreferenceWidget({
    super.key,
    required this.sourcePreference,
    required this.source,
  });

  @override
  State<SourcePreferenceWidget> createState() => _SourcePreferenceWidgetState();
}

class _SourcePreferenceWidgetState extends State<SourcePreferenceWidget> {
  final Set<String> _busyButtons = {};

  Future<void> _save(SourcePreference preference, VoidCallback change) async {
    setState(change);
    await setPreferenceSetting(preference, widget.source);
  }

  Future<void> _runButton(SourcePreference preference) async {
    final key = preference.key ?? '';
    if (key.isEmpty || _busyButtons.contains(key)) return;
    setState(() => _busyButtons.add(key));
    try {
      final service = getCachedExtensionService(widget.source, '');
      Object? result;
      if (service is JsExtensionService) {
        result = await service.runPreferenceAction(key);
        final refreshed = service.refreshPreferences();
        if (refreshed.isNotEmpty && mounted) {
          final merged = mergePreferenceValues(
            refreshed,
            widget.sourcePreference,
          );
          widget.sourcePreference
            ..clear()
            ..addAll(merged);
        }
      }
      if (!mounted) return;
      final text = result == null ? 'Azione completata' : '$result';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Azione non riuscita: $error')),
      );
    } finally {
      if (mounted) setState(() => _busyButtons.remove(key));
    }
  }

  Widget _row(SourcePreference preference) {
    if (!preferenceIsVisible(preference, widget.sourcePreference)) {
      return const SizedBox.shrink();
    }
    if (preference.buttonPreference case final pref?) {
      final busy = _busyButtons.contains(preference.key);
      return ShioriSettingRow(
        title: pref.title ?? preference.key ?? '',
        subtitle: pref.summary,
        onTap: busy ? null : () => _runButton(preference),
        trailing: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(pref.buttonText ?? 'Esegui'),
      );
    }
    if (preference.editTextPreference case final pref?) {
      return ShioriSettingRow(
        title: pref.title!,
        subtitle: pref.summary,
        onTap: () async {
          final message = pref.dialogMessage ?? '';
          final value = await showShioriPrompt(
            context,
            title: (pref.dialogTitle?.isNotEmpty ?? false)
                ? pref.dialogTitle!
                : pref.title!,
            message: message.isEmpty ? null : message,
            confirmLabel: context.l10n.ok,
            initialValue: pref.value ?? '',
            allowEmpty: true,
          );
          if (value != null) _save(preference, () => pref.value = value);
        },
      );
    }
    if (preference.checkBoxPreference case final pref?) {
      return ShioriSwitchRow(
        title: pref.title!,
        subtitle: pref.summary,
        value: pref.value ?? false,
        onChanged: (v) => _save(preference, () => pref.value = v),
      );
    }
    if (preference.switchPreferenceCompat case final pref?) {
      return ShioriSwitchRow(
        title: pref.title!,
        subtitle: pref.summary,
        value: pref.value!,
        onChanged: (v) => _save(preference, () => pref.value = v),
      );
    }
    if (preference.listPreference case final pref?) {
      return ShioriValueRow<int>(
        title: pref.title!,
        description: (pref.summary?.isNotEmpty ?? false) ? pref.summary : null,
        value: pref.valueIndex!,
        options: [
          for (final (i, entry) in pref.entries!.indexed)
            ShioriChoice(i, entry),
        ],
        onChanged: (i) => _save(preference, () => pref.valueIndex = i),
      );
    }
    if (preference.multiSelectListPreference case final pref?) {
      return ShioriSettingRow(
        title: pref.title!,
        subtitle: pref.summary,
        onTap: () async {
          // Saved on confirm, so dismissing the sheet changes nothing.
          final picked = await showShioriMultiChoice<String>(
            context,
            title: pref.title!,
            selected: {...?pref.values},
            options: [
              for (final (i, entry) in pref.entries!.indexed)
                ShioriChoice(pref.entryValues![i], entry),
            ],
          );
          if (picked == null) return;
          _save(preference, () => pref.values = picked.toList());
        },
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final preference in widget.sourcePreference) _row(preference),
      ],
    );
  }
}
