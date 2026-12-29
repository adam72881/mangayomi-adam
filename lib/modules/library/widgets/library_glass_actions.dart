import 'dart:ui';

import 'package:mangayomi/modules/widgets/floating_nav/glass_edge.dart';
import 'package:mangayomi/modules/widgets/floating_nav_bar.dart';
import 'package:material_ui/material_ui.dart';

/// Small glass circle or capsule for the iOS library header actions.
class LibraryGlassActions extends StatelessWidget {
  const LibraryGlassActions({
    super.key,
    required this.child,
    this.circle = false,
  });

  final Widget child;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    final radius = circle ? 18.0 : 18.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.compose(
            outer: ImageFilter.blur(
              sigmaX: FloatingNavBar.iosBlurSigma,
              sigmaY: FloatingNavBar.iosBlurSigma,
            ),
            inner: ColorFilter.matrix(
              iosGlassSaturationMatrix(FloatingNavBar.iosSaturation),
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: (light ? Colors.white : Colors.black).withValues(
                alpha: light
                    ? FloatingNavBar.iosLightTint
                    : FloatingNavBar.iosDarkTint,
              ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: Colors.white.withValues(alpha: light ? 0.45 : 0.22),
                width: FloatingNavBar.iosBorderWidth,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
