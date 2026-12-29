import 'package:material_ui/material_ui.dart';

/// The lit top and bottom edges of the floating navigation bar.
///
/// A hairline stroke following the whole outline, caps included. A horizontal
/// band cannot reach the far left and right points of a stadium at all, since
/// those sit at mid height, which left the ends unlit. Stroking the path fixes
/// that and is thinner besides.
///
/// It is dimmest around the equator and brightest along the top, so the caps
/// keep some light without the stroke reading as a drawn border, and it varies
/// along its length the way glass catches light in patches.
class FloatingNavGlassEdge extends StatelessWidget {
  const FloatingNavGlassEdge({
    super.key,
    required this.color,
    required this.light,
    required this.radius,
  });

  final Color color;
  final bool light;
  final double radius;

  /// Hairline. Anything heavier stops reading as glass and starts reading as
  /// a border.
  static const glassStrokeWidth = 1.0;

  static const glassPatchStops = [0.0, 0.13, 0.27, 0.44, 0.58, 0.71, 0.86, 1.0];

  static const glassPatchAlphas = [
    1.0,
    0.42,
    0.92,
    0.34,
    0.86,
    0.38,
    0.98,
    0.50,
  ];

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          for (final a in glassPatchAlphas) Colors.white.withValues(alpha: a),
        ],
        stops: glassPatchStops,
      ).createShader(rect),
      child: CustomPaint(
        painter: FloatingNavGlassEdgePainter(
          color: color,
          light: light,
          radius: radius,
        ),
      ),
    );
  }
}

class FloatingNavGlassEdgePainter extends CustomPainter {
  const FloatingNavGlassEdgePainter({
    required this.color,
    required this.light,
    required this.radius,
  });

  final Color color;
  final bool light;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = FloatingNavGlassEdge.glassStrokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: light ? 0.34 : 0.36),
          // Never zero: this is where the caps are, and they should keep a
          // trace of light rather than breaking the outline.
          color.withValues(alpha: light ? 0.08 : 0.07),
          color.withValues(alpha: light ? 0.20 : 0.18),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        // Inset by half the stroke so it lands inside the clip rather than
        // being shaved in half by it.
        rect.deflate(FloatingNavGlassEdge.glassStrokeWidth / 2),
        Radius.circular(radius),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(FloatingNavGlassEdgePainter old) =>
      old.color != color || old.light != light || old.radius != radius;
}

/// Specular rim of the iOS capsule: brighter at the top-left, faint at the
/// bottom. Drawn as a stroke so it does not cover the glass.
class FloatingNavSpecularRim extends StatelessWidget {
  const FloatingNavSpecularRim({
    super.key,
    required this.radius,
    required this.light,
  });

  final double radius;
  final bool light;

  static const strokeWidth = 0.75;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _SpecularRimPainter(radius: radius, light: light),
    );
  }
}

class _SpecularRimPainter extends CustomPainter {
  const _SpecularRimPainter({required this.radius, required this.light});

  final double radius;
  final bool light;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = FloatingNavSpecularRim.strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: light ? 0.60 : 0.42),
          Colors.white.withValues(alpha: light ? 0.10 : 0.08),
        ],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(FloatingNavSpecularRim.strokeWidth / 2),
        Radius.circular(radius),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(_SpecularRimPainter old) =>
      old.radius != radius || old.light != light;
}

/// Saturation boost used with the iOS backdrop blur.
List<double> iosGlassSaturationMatrix([double saturation = 1.6]) {
  const r = 0.213;
  const g = 0.715;
  const b = 0.072;
  final inv = 1 - saturation;
  return <double>[
    r * inv + saturation,
    g * inv,
    b * inv,
    0,
    0,
    r * inv,
    g * inv + saturation,
    b * inv,
    0,
    0,
    r * inv,
    g * inv,
    b * inv + saturation,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];
}
