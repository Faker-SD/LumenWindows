import 'package:flutter/material.dart';

/// A menu place's icon. Sports' is every sport's balls together, soccer's, basketball's and American
/// football's, so it isn't read as soccer alone (the owner, 2026-12-22, as on the phone).
Widget placeIcon(IconData icon, {required double size, required Color color}) {
  final sports = icon == Icons.sports_soccer_rounded || icon == Icons.sports_soccer_outlined;
  if (!sports) return Icon(icon, size: size, color: color);
  return Center(child: SportsBalls(size: size, color: color));
}

/// Three balls in a small heap: soccer at the top, American football and basketball under it.
class SportsBalls extends StatelessWidget {
  const SportsBalls({super.key, this.size = 24, this.color = Colors.white});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final small = size * 0.6;
    return SizedBox(
      width: size * 1.15,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 0, bottom: 0, child: Icon(Icons.sports_football_rounded, size: small, color: color)),
          Positioned(right: 0, bottom: 0, child: Icon(Icons.sports_basketball_rounded, size: small, color: color)),
          Positioned(left: (size * 1.15 - small) / 2, top: 0, child: Icon(Icons.sports_soccer_rounded, size: small, color: color)),
        ],
      ),
    );
  }
}
