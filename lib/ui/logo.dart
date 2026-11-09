import 'package:flutter/material.dart';

import 'look.dart';

/// The logo's antique gold, for a dark look.
const logoGold = Color(0xFFC9A45C);

/// The same gold taken down to bronze, and near-black words, for a light look,
/// where the gold would wash out.
const logoBronze = Color(0xFF8A6A2E);
const logoInk = Color(0xFF1E1A14);

/// The logo's colors for a look: the star's, then the words'.
(Color, Color) logoColors(Tone tone) => tone.bg.computeLuminance() < 0.4 ? (logoGold, logoGold) : (logoBronze, logoInk);

/// The evening star over still water, with VESPER beside it in the app's own font.
/// Without [words], the star alone, for a narrow bar. Its colors follow the look.
class VesperLogo extends StatelessWidget {
  const VesperLogo({super.key, this.height = 26, this.words = true});
  final double height;
  final bool words;
  @override
  Widget build(BuildContext context) {
    final (star, ink) = logoColors(context.tone);
    return Semantics(
      label: 'Vesper',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CustomPaint(size: Size.square(height), painter: _Mark(star)),
            if (words) ...[
              SizedBox(width: height * 0.3),
              Text('VESPER', style: ts(height * 0.56, w: FontWeight.w600, c: ink).copyWith(letterSpacing: height * 0.12, height: 1)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Vesper's four-point star, on the logo's 100 unit square: 40 wide and 50
/// tall, from (30, 6) to (70, 56), its arms at 35. Movies & Shows' icon wears it too.
Path vesperStar() => Path()
  ..moveTo(50, 6)
  ..cubicTo(52, 27, 54, 33, 70, 35)
  ..cubicTo(54, 37, 52, 43, 50, 56)
  ..cubicTo(48, 43, 46, 37, 30, 35)
  ..cubicTo(46, 33, 48, 27, 50, 6)
  ..close();

/// Drawn on a 100 unit square, from the logo's SVG.
class _Mark extends CustomPainter {
  const _Mark(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    final fill = Paint()..color = color;
    final star = vesperStar();
    final horizon = Path()
      ..moveTo(6, 64)
      ..quadraticBezierTo(50, 60, 94, 64)
      ..quadraticBezierTo(50, 68, 6, 64)
      ..close();
    canvas
      ..drawPath(star, fill)
      ..drawPath(horizon, fill);
    final ripple = Paint()
      ..color = color
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final (y, half) in const [(72.0, 12.0), (79.0, 8.0), (86.0, 4.5), (93.0, 1.5)]) {
      canvas.drawLine(Offset(50 - half, y), Offset(50 + half, y), ripple);
    }
  }

  @override
  bool shouldRepaint(_Mark old) => old.color != color;
}
