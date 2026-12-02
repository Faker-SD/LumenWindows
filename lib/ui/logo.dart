import 'package:flutter/material.dart';

import 'look.dart';

/// The logo's antique gold, for a dark look.
const logoGold = Color(0xFFC9A45C);

/// The same gold taken down to bronze, and near-black words, for a light look,
/// where the gold would wash out.
const logoBronze = Color(0xFF8A6A2E);
const logoInk = Color(0xFF1E1A14);

/// The logo's colors for a look: the star's, then the words'.
(Color, Color) logoColors(Tone tone) => tone.bg.computeLuminance() < 0.4 ? (logoGold, logoWhite) : (logoBronze, logoInk);

/// LUMEN's words on a dark look: white, as the phone's.
const logoWhite = Color(0xFFF5F5F7);

/// Lumen's round mark, with LUMEN beside it in the app's own font (the owner's
/// ask, 2026-12-01: Vesper's logo out, Lumen's in). Without [words], the mark
/// alone, for a narrow bar.
class VesperLogo extends StatelessWidget {
  const VesperLogo({super.key, this.height = 26, this.words = true});
  final double height;
  final bool words;
  @override
  Widget build(BuildContext context) {
    final (_, ink) = logoColors(context.tone);
    return Semantics(
      label: 'Lumen',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/lumen_mark.png', width: height * 1.15, height: height * 1.15, filterQuality: FilterQuality.medium),
            if (words) ...[
              SizedBox(width: height * 0.3),
              Text('LUMEN', style: ts(height * 0.56, w: FontWeight.w600, c: ink).copyWith(letterSpacing: height * 0.12, height: 1)),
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
