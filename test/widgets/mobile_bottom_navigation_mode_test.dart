import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/main_view/widgets/mobile_bottom_navigation.dart';
import 'package:mangayomi/modules/widgets/floating_nav_bar.dart';
import 'package:mangayomi/utils/platform_utils.dart';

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

  testWidgets('iOS glass capsule matches the measured Tachimanga proportions', (
    tester,
  ) async {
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

    await tester.pumpWidget(app(useFloatingNav: true));
    await tester.pumpAndSettle();

    final host = tester.getRect(find.byType(MainMobileBottomNavigation));
    final capsule = tester.getRect(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.byType(ClipRRect),
      ),
    );
    final label = tester.getRect(find.text('Browse'));
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Browse'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    expect(capsule.height, FloatingNavBar.iosCapsuleHeight);
    expect(capsule.left, closeTo(FloatingNavBar.iosMargin, 0.5));
    expect(393 - capsule.right, closeTo(FloatingNavBar.iosMargin, 0.5));
    expect(host.bottom - capsule.bottom, FloatingNavBar.iosBottomGap);
    expect(label.bottom, lessThanOrEqualTo(capsule.bottom));
    expect(find.byType(BackdropFilter), findsOneWidget);
    final icon = tester.widget<IconTheme>(
      find
          .descendant(
            of: find.byType(FloatingNavBar),
            matching: find.byType(IconTheme),
          )
          .first,
    );
    expect(icon.data.size, FloatingNavBar.iosIconSize);
    final labelStyle = tester.widget<Text>(find.text('Browse')).style;
    expect(labelStyle?.fontSize, FloatingNavBar.iosLabelSize);
    expect(labelStyle?.fontWeight, FontWeight.w600);
    final pill = tester.getRect(
      find.descendant(
        of: find.byType(AnimatedPositioned),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(pill.width, FloatingNavBar.iosPillWidth);
    expect(pill.top - capsule.top, closeTo(FloatingNavBar.iosPillInset, 0.5));
    expect(
      capsule.bottom - pill.bottom,
      closeTo(FloatingNavBar.iosPillInset, 0.5),
    );
  });

  testWidgets('content scrolled to the end stays above the iOS capsule', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);

    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, ref, child) => MaterialApp(
            home: FloatingNavigationScope(
              enabled: true,
              child: Scaffold(
                extendBody: true,
                bottomNavigationBar: MainMobileBottomNavigation(
                  isLongPressed: false,
                  location: '/browse',
                  currentIndex: 0,
                  dest: const ['/browse', '/more'],
                  route: router,
                  ref: ref,
                  useFloatingNav: true,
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
                body: Builder(
                  builder: (context) => ListView.builder(
                    controller: controller,
                    padding: pageBottomInsets(context),
                    itemCount: 30,
                    itemBuilder: (context, index) => SizedBox(
                      key: ValueKey('row-$index'),
                      height: 80,
                      child: Text('Row $index'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();

    final last = tester.getRect(find.byKey(const ValueKey('row-29')));
    final capsule = tester.getRect(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.byType(ClipRRect),
      ),
    );
    expect(last.bottom, lessThanOrEqualTo(capsule.top));
    expect(
      FloatingNavBar.iosContentPadding,
      FloatingNavBar.iosCapsuleHeight +
          FloatingNavBar.iosBottomGap +
          FloatingNavBar.iosContentGap,
    );
  });
}
