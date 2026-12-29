import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/widgets/floating_nav_bar.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';

class MainMobileBottomNavigation extends StatelessWidget {
  const MainMobileBottomNavigation({
    super.key,
    required this.isLongPressed,
    required this.location,
    required this.currentIndex,
    required this.dest,
    required this.route,
    required this.ref,
    required this.buildNavigationWidgetsMobile,
    required this.onDestinationSelected,
    required this.useFloatingNav,
    this.shrink = 0,
    this.onWake,
  });

  final bool isLongPressed;
  final String? location;
  final int currentIndex;
  final List<String> dest;
  final GoRouter route;
  final WidgetRef ref;
  final List<Widget> Function(WidgetRef, List<String>, BuildContext)
  buildNavigationWidgetsMobile;
  final Function(String) onDestinationSelected;
  final bool useFloatingNav;
  final double shrink;
  final VoidCallback? onWake;

  @override
  Widget build(BuildContext context) {
    final height = _getBottomNavigationHeight(isLongPressed, location);
    if (height == 0) {
      return const SizedBox.shrink();
    }

    if (useFloatingNav) {
      return SizedBox(
        width: context.width(1),
        height: height,
        child: FloatingNavBar(
          destinations: buildNavigationWidgetsMobile(
            ref,
            dest,
            context,
          ).cast<NavigationDestination>(),
          currentIndex: currentIndex,
          onSelected: (newIndex) => onDestinationSelected(dest[newIndex]),
          showLabels: context.isLandscape,
          shrink: shrink,
          onWake: onWake,
        ),
      );
    }

    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    // 0.9.7 left the height unset, which is the Material default of 80.
    // Pinning it on iOS keeps a later theme from growing the bar.
    const contentHeight = 80.0;
    final bar = NavigationBarTheme(
      data: NavigationBarThemeData(
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final themed = Theme.of(context).navigationBarTheme.labelTextStyle
              ?.resolve(states);
          final base =
              themed ??
              Theme.of(context).textTheme.labelMedium ??
              const TextStyle();
          return base.copyWith(overflow: TextOverflow.ellipsis);
        }),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ShioriShape.sheet),
        ),
      ),
      child: NavigationBar(
        height: ios ? contentHeight : null,
        animationDuration: ShioriMotion.exitSlow,
        selectedIndex: currentIndex,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: buildNavigationWidgetsMobile(ref, dest, context),
        onDestinationSelected: (newIndex) {
          onDestinationSelected(dest[newIndex]);
        },
      ),
    );

    if (!ios) {
      return SizedBox(width: context.width(1), height: height, child: bar);
    }

    // NavigationBar already pads for the home indicator. Strip that inset
    // before the bar sees it, then add the same inset once underneath, so
    // the indicator is never counted twice.
    final inset = MediaQuery.paddingOf(context).bottom;
    final background =
        Theme.of(context).navigationBarTheme.backgroundColor ??
        Theme.of(context).colorScheme.surfaceContainer;
    return SizedBox(
      width: context.width(1),
      height: height ?? contentHeight + inset,
      child: ColoredBox(
        color: background,
        child: Padding(
          padding: EdgeInsets.only(bottom: inset),
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: bar,
          ),
        ),
      ),
    );
  }

  static double? _getBottomNavigationHeight(
    bool isLongPressed,
    String? location,
  ) {
    if (isLongPressed) return 0;

    const validLocations = {
      '/MangaLibrary',
      '/AnimeLibrary',
      '/NovelLibrary',
      '/history',
      '/updates',
      '/browse',
      '/more',
      '/trackerLibrary',
    };

    return (location == null || validLocations.contains(location)) ? null : 0;
  }
}
