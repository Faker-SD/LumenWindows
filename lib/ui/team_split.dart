import 'package:flutter/material.dart';

import 'look.dart';

/// A team's colour: the feed's own, else one made from its name so a team
/// always gets the same one. Held back toward the dark so crests and text
/// stay the brightest thing on it.
Color teamColor(String? hex, String name) {
  final v = hex == null ? null : int.tryParse(hex, radix: 16);
  final c = v != null ? Color(0xFF000000 | v) : HSLColor.fromAHSL(1, (_hash(name) % 360).toDouble(), 0.45, 0.42).toColor();
  return Color.lerp(c, Ink0.bg, 0.1)!;
}

/// Two teams side by side on a slanted split of their colours, each crest
/// on its own colour. The band at the top of a game card on a PC.
class TeamSplit extends StatelessWidget {
  const TeamSplit({super.key, required this.left, required this.right, required this.leftCrest, required this.rightCrest, this.height = 76});
  final Color left;
  final Color right;
  final Widget leftCrest;
  final Widget rightCrest;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: CustomPaint(
      painter: _Split(left, right),
      child: Row(
        children: [
          Expanded(child: Center(child: leftCrest)),
          Expanded(child: Center(child: rightCrest)),
        ],
      ),
    ),
  );
}

class _Split extends CustomPainter {
  _Split(this.left, this.right);
  final Color left;
  final Color right;

  @override
  void paint(Canvas canvas, Size size) {
    final slant = size.height * 0.32;
    final mid = size.width / 2;
    canvas.drawRect(Offset.zero & size, Paint()..color = right);
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(mid + slant, 0)
        ..lineTo(mid - slant, size.height)
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = left,
    );
    // A soft shade along the bottom, so the band sits into the card.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x33000000)]).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_Split old) => old.left != left || old.right != right;
}

/// A race, a golf round or another field event: a wash in a colour made from
/// the event's name, a large faint mark of the sport, and the event's name.
class EventWash extends StatelessWidget {
  const EventWash({super.key, required this.name, required this.icon, this.height = 76});
  final String name;
  final IconData icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = teamColor(null, name);
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: LinearGradient(colors: [c, Color.lerp(c, Ink0.bg, 0.55)!])),
        child: Stack(
          children: [
            Positioned(right: -8, top: -14, child: Icon(icon, size: height * 1.35, color: const Color(0x1FFFFFFF))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: Ink0.text),
                  const SizedBox(width: 10),
                  Expanded(child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w600))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// The same number for the same name on every run and every device.
int _hash(String s) {
  var h = 7;
  for (final u in s.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return h;
}
