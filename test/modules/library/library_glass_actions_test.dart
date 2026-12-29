import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/library/widgets/library_glass_actions.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('iOS library actions sit in a glass container', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LibraryGlassActions(
            circle: true,
            child: Icon(Icons.filter_list),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byIcon(Icons.filter_list), findsOneWidget);
  });
}
