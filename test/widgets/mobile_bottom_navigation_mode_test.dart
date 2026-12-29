import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/main_view/widgets/mobile_bottom_navigation.dart';
import 'package:mangayomi/modules/widgets/floating_nav_bar.dart';

void main() {
  late GoRouter router;

  setUp(() {
    router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const SizedBox()),
      ],
    );
  });

  tearDown(() => router.dispose());

  Widget app({required bool useFloatingNav}) {
    const destinations = ['/browse', '/more'];
    return ProviderScope(
      child: Consumer(
        builder: (context, ref, child) => MaterialApp(
          home: Scaffold(
            bottomNavigationBar: MainMobileBottomNavigation(
              isLongPressed: false,
              location: '/browse',
              currentIndex: 0,
              dest: destinations,
              route: router,
              ref: ref,
              useFloatingNav: useFloatingNav,
              buildNavigationWidgetsMobile: (ref, dest, context) => const [
                NavigationDestination(
                  icon: Icon(Icons.explore_outlined),
                  label: 'Browse',
                ),
                NavigationDestination(
                  icon: Icon(Icons.more_horiz),
                  label: 'More',
                ),
              ],
              onDestinationSelected: (_) {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('uses the standard attached bar when the preference is off', (
    tester,
  ) async {
    await tester.pumpWidget(app(useFloatingNav: false));

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(FloatingNavBar), findsNothing);
  });

  testWidgets('uses the floating bar when the preference is on', (
    tester,
  ) async {
    await tester.pumpWidget(app(useFloatingNav: true));

    expect(find.byType(FloatingNavBar), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets(
    'iOS bar matches the v0.9.5 NavigationBar height and home inset',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(393 * 3, 852 * 3);
      tester.view.devicePixelRatio = 3;
      tester.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
      tester.view.viewPadding = const FakeViewPadding(
        top: 59 * 3,
        bottom: 34 * 3,
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);

      await tester.pumpWidget(app(useFloatingNav: false));

      final host = tester.getRect(find.byType(MainMobileBottomNavigation));
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      final label = tester.getRect(find.text('Browse'));
      // v0.9.5 leaves height unset. Material's default content height is 80,
      // and the bar's SafeArea adds the 34 pt home indicator once.
      expect(bar.height, isNull);
      expect(bar.labelBehavior, isNull);
      expect(host.height, 114);
      expect(find.text('Browse'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);
      expect(label.bottom, lessThanOrEqualTo(host.bottom - 34));
    },
  );
}
