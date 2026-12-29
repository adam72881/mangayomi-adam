import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga/detail/widgets/entry_action_row.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void main() {
  testWidgets('entry actions stay on one row and have no grid toggle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var random = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildShioriTheme(
          brightness: Brightness.light,
          colors: FlexColor.schemesList[2].light,
          tintSurfaces: false,
          blendLevel: 10,
          density: ShioriDensity.phone,
        ),
        home: Scaffold(
          body: SizedBox(
            width: 393,
            child: EntryActionRow(
              unwatchedOnly: false,
              paused: false,
              newestFirst: true,
              onUnwatchedOnly: () {},
              onPaused: () {},
              onNewestFirst: () {},
              onRandom: () => random = true,
            ),
          ),
        ),
      ),
    );

    final labels = ['Solo non visti', 'Pausa', 'Più recenti', 'Casuale'];
    final tops = [
      for (final label in labels) tester.getTopLeft(find.text(label)).dy,
    ];
    expect(tops.toSet(), hasLength(1));
    expect(find.text('Griglia'), findsNothing);
    expect(find.text('Lista'), findsNothing);
    expect(find.byType(Wrap), findsNothing);
    expect(
      tester.getRect(find.byType(EntryActionRow)).height,
      ShioriDensity.phone.minTarget,
    );

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(-280, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Casuale'));
    expect(random, isTrue);
  });
}
