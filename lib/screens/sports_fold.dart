import 'package:flutter/material.dart';

import '../core/brain/teams.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show Press0;

/// A section title on Sports that folds its games away when pressed, and
/// opens them again on the next press. The arrow points up while open and
/// down while folded. A remote reaches it too, with the usual rim, though a TV
/// page keeps its sections open, one row each.
class FoldTitle extends StatelessWidget {
  const FoldTitle(this.label, {super.key, required this.open, required this.onTap, this.size = 22, this.color, this.leading});
  final String label;
  final bool open;
  final VoidCallback onTap;
  final double size;
  final Color? color;

  /// A small picture before the words, such as a league's flag.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final big = size > 18;
    return Row(
      children: [
        Flexible(
          child: Press0(
            onTap: onTap,
            radius: 8,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (leading != null) ...[leading!, const SizedBox(width: 8)],
                    Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size, w: big ? FontWeight.w600 : FontWeight.w500, c: color ?? Ink0.text))),
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: motion(context, quick),
                      curve: ease,
                      child: Icon(Icons.keyboard_arrow_down_rounded, size: big ? 24 : 20, color: Ink0.dim),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A league's flag, or a competition's own logo, at [size], or null when it
/// has none. A picture that fails to load leaves the space empty.
Widget? leagueBadge(String? league, {double size = 18, IconData? orIcon}) {
  final url = league == null ? null : leagueMark(league);
  // [orIcon] in a round mark for one with neither (Club Friendlies: the owner, 2026-12-22)
  if (url == null) {
    return orIcon == null
        ? null
        : Container(
            width: size,
            height: size,
            decoration: const BoxDecoration(color: Ink0.raised, shape: BoxShape.circle),
            child: Icon(orIcon, size: size * 0.55, color: Ink0.dim),
          );
  }
  final px = (size * 3).round();
  final blank = SizedBox(width: size, height: size);
  return SizedBox(
    width: size,
    height: size,
    child: url.contains('/leaguelogos/soccer/500/')
        // ESPN keeps a version for dark backgrounds beside each: that one first, the usual one if it's missing
        ? Art(url.replaceFirst('/500/', '/500-dark/'), cache: px, fit: BoxFit.contain, fallback: blank, failed: Art(url, cache: px, fit: BoxFit.contain, fallback: blank))
        : Art(sizedLogo(url, px), cache: px, fit: BoxFit.contain, fallback: blank, failed: Art(url, cache: px, fit: BoxFit.contain, fallback: blank)),
  );
}
