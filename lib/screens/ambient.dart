import 'package:flutter/material.dart';

import '../ui/look.dart';

/// The window's backdrop. Barely there, but it gives the glass something to hold.
class Ambient extends StatelessWidget {
  const Ambient({super.key});
  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(context.accent);
    final tone = context.tone;
    Widget glow(Alignment at, double radius, double hue, double strength) {
      final alpha = strength * tone.glow;
      final c = hsl.withHue((hsl.hue + hue * tone.spread) % 360).withSaturation((hsl.saturation * 0.9).clamp(0.0, 1.0)).toColor();
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: at,
            radius: radius,
            colors: [
              c.withValues(alpha: alpha),
              c.withValues(alpha: 0),
            ],
          ),
        ),
      );
    }

    // Three soft lights in neighbouring hues, so the color has depth rather than a flat wash.
    return RepaintBoundary(
      child: ColoredBox(
        color: tone.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [glow(const Alignment(-0.95, -1.1), 1.25, 0, 0.34), glow(const Alignment(1.1, -0.35), 1.1, 42, 0.17), glow(const Alignment(0.15, 1.3), 1.15, -46, 0.16)],
        ),
      ),
    );
  }
}
