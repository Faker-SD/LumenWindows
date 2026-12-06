import 'package:flutter/material.dart';

import '../core/data/sports_data.dart' show sidesInOrder;
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';

/// The two sides' own colours, left side first as the board shows them (the owner, 2026-12-06: Arsenal's red,
/// Tottenham's white, not the page's orange and white). A colour too dark for the page is lifted, and when the
/// two are too alike the right one goes white, so they can always be told apart.
(Color, Color) sideColors(Row0 g) {
  final (a, b) = sidesInOrder(g);
  Color of(String side) {
    var c = teamColor(g['${side}_color'] as String?, '${g[side] ?? side}');
    if (c.computeLuminance() < 0.04) c = Color.lerp(c, Colors.white, 0.35)!;
    return c;
  }

  final l = of(a);
  var r = of(b);
  double gap(Color x, Color y) => (x.r - y.r).abs() + (x.g - y.g).abs() + (x.b - y.b).abs();
  if (gap(l, r) < 0.35) r = l.computeLuminance() > 0.6 ? const Color(0xFF8A8F98) : Colors.white;
  return (l, r);
}

/// Dark or light text, whichever reads on [c].
Color inkOn(Color c) => c.computeLuminance() > 0.45 ? Ink0.bg : Colors.white;

/// The two sides' crests, left side first, for a part's heading.
(Widget, Widget) sideCrests(Row0 g, {double size = 26}) {
  final (a, b) = sidesInOrder(g);
  Widget crest(String s) => TeamCrest(g['${s}_logo'] as String?, '${g[s] ?? ''}', short: g['${s}_short'] as String?, size: size);
  return (crest(a), crest(b));
}
