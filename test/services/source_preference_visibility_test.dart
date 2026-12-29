import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/services/source_preference_visibility.dart';

void main() {
  test('button preference round-trips through JSON', () {
    final preference = SourcePreference(
      key: 'clear',
      buttonPreference: ButtonPreference(
        title: 'Svuota cache',
        summary: 'Cancella la cache',
        buttonText: 'Svuota',
      ),
      dependsOn: 'server',
      showWhen: 'main',
    );

    final restored = SourcePreference.fromJson(preference.toJson());
    expect(restored.buttonPreference?.title, 'Svuota cache');
    expect(restored.buttonPreference?.buttonText, 'Svuota');
    expect(restored.dependsOn, 'server');
    expect(restored.showWhen, 'main');
  });

  test('dependent setting stays hidden until the parent value matches', () {
    final parent = SourcePreference(
      key: 'server',
      listPreference: ListPreference(
        title: 'Server',
        valueIndex: 0,
        entries: ['Principale', 'Mirror'],
        entryValues: ['main', 'mirror'],
      ),
    );
    final child = SourcePreference(
      key: 'mirror_token',
      dependsOn: 'server',
      showWhen: 'mirror',
      editTextPreference: EditTextPreference(title: 'Token', value: ''),
    );

    expect(preferenceIsVisible(child, [parent, child]), isFalse);
    parent.listPreference!.valueIndex = 1;
    expect(preferenceIsVisible(child, [parent, child]), isTrue);
  });

  test('saved values are kept when preferences are refreshed', () {
    final fresh = [
      SourcePreference(
        key: 'hd',
        switchPreferenceCompat: SwitchPreferenceCompat(
          title: 'HD',
          value: false,
        ),
      ),
    ];
    final stored = [
      SourcePreference(
        key: 'hd',
        switchPreferenceCompat: SwitchPreferenceCompat(title: 'HD', value: true),
      ),
    ];

    final merged = mergePreferenceValues(fresh, stored);
    expect(merged.single.switchPreferenceCompat?.value, isTrue);
  });
}
