import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/profile_data.dart';
import '../../core/data/watch_look_data.dart';
import '../../ui/logo.dart';
import '../../ui/look.dart';
import '../popout.dart' show leavePage;
import '../tv_shell.dart' show TvRailKey;

/// Movies & Shows' own app icon: a play key in its accent, with Vesper's evening
/// star beside the triangle. White, the default accent, would read as nothing, so it takes
/// Vesper's own gold (the owner's call, 2026-11-05).
class WatchAppIcon extends StatelessWidget {
  const WatchAppIcon({super.key, this.size = 40});
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: WatchMark(_tileTint(context))),
  );
}

Color _tileTint(BuildContext context) {
  final a = context.store.watchLook.accent;
  return a == WAccent.white ? logoGold : a.color;
}

/// The icon, drawn on a 100 unit square so it stays sharp at any size.
class WatchMark extends CustomPainter {
  const WatchMark(this.color);
  final Color color;

  // The star's gold, lifted so it shows on every accent.
  static final _star = Color.lerp(logoGold, Colors.white, 0.5)!;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final u = s / 100;
    // Soft effects blur to mud on a tiny icon, so they come in from 30.
    final rich = s >= 30;
    final box = RRect.fromRectAndRadius(Offset.zero & Size.square(s), Radius.circular(s * 0.28));
    if (rich) {
      canvas.drawRRect(
        box.shift(Offset(0, 9 * u)).deflate(6 * u),
        Paint()
          ..color = color.withValues(alpha: 0.34)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 7 * u),
      );
    }
    final rect = box.outerRect;
    canvas.drawRRect(
      box,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(color, Colors.white, 0.14)!, color, Color.lerp(color, Colors.black, 0.58)!],
          stops: const [0, 0.42, 1],
        ).createShader(rect),
    );
    // A sheen from the top left, as on glass.
    canvas.drawRRect(
      box,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.7, -0.9),
          radius: 1.0,
          colors: [Colors.white.withValues(alpha: 0.24), Colors.white.withValues(alpha: 0)],
        ).createShader(rect),
    );
    // A bright top edge, fading before the middle.
    canvas.drawRRect(
      box.deflate(math.max(0.5, 1.2 * u)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 1.8 * u)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.34), Colors.white.withValues(alpha: 0)],
          stops: const [0, 0.5],
        ).createShader(rect),
    );

    canvas.save();
    canvas.scale(u);
    final play = _rounded(const [Offset(31, 29), Offset(70, 52), Offset(31, 75)], 8);
    if (rich) {
      canvas.drawPath(
        play.shift(const Offset(0, 3)),
        Paint()
          ..color = Color.lerp(color, Colors.black, 0.7)!.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
      );
    }
    canvas.drawPath(
      play,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFFFFF), Color(0xFFF1ECEE)],
        ).createShader(const Rect.fromLTRB(31, 29, 70, 75)),
    );

    // Vesper's star, above the triangle's point. Larger on a small icon, so it still reads.
    final k = rich ? 0.62 : 0.74;
    final star = vesperStar().transform((Matrix4.identity()
          ..translateByDouble(76 - 50 * k, 25 - 31 * k, 0, 1)
          ..scaleByDouble(k, k, 1, 1))
        .storage);
    if (rich) {
      canvas.drawPath(
        star,
        Paint()
          ..color = logoGold.withValues(alpha: 0.75)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    canvas.drawPath(star, Paint()..color = color == logoGold ? Colors.white : _star);
    canvas.restore();
  }

  /// A triangle with its corners rounded by [r].
  static Path _rounded(List<Offset> p, double r) {
    final path = Path();
    for (var i = 0; i < p.length; i++) {
      final at = p[i];
      final before = p[(i + p.length - 1) % p.length];
      final after = p[(i + 1) % p.length];
      final a = at + (before - at) / (before - at).distance * r;
      final b = at + (after - at) / (after - at).distance * r;
      i == 0 ? path.moveTo(a.dx, a.dy) : path.lineTo(a.dx, a.dy);
      path.quadraticBezierTo(at.dx, at.dy, b.dx, b.dy);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(WatchMark old) => old.color != color;
}

/// The tile under the Vesper logo on a PC: Movies & Shows as its own app.
/// With the menu folded to icons, only the app icon shows. Kids profiles have none.
class WatchAppTile extends StatelessWidget {
  const WatchAppTile({super.key, required this.labels});
  final bool labels;
  @override
  Widget build(BuildContext context) {
    if (context.store.kidsMode) return const SizedBox.shrink();
    final tint = _tileTint(context);
    void open() => leavePage(() => context.go('/watch'));
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
      child: Semantics(
        label: 'Movies & Shows',
        button: true,
        child: Tooltip(
          message: labels ? '' : 'Movies & Shows',
          child: Card0(
            onTap: open,
            instant: true,
            radius: 14,
            pad: EdgeInsets.all(labels ? 9 : 6),
            color: tint.withValues(alpha: 0.16),
            hoverColor: tint.withValues(alpha: 0.26),
            edge: tint.withValues(alpha: 0.45),
            child: ExcludeSemantics(
              child: labels
                  ? Row(
                      children: [
                        const WatchAppIcon(size: 36),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Movies & Shows', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w700)),
                              const SizedBox(height: 1),
                              Text('Films and series', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, c: Ink0.dim)),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, size: 18, color: Ink0.text.withValues(alpha: 0.7)),
                      ],
                    )
                  : const Center(child: WatchAppIcon(size: 32)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Movies & Shows, first in a TV's rail under the Vesper logo, with its own
/// icon so it reads as its own app. Named while the rail is [open].
class WatchTvTile extends StatelessWidget {
  const WatchTvTile({super.key, required this.node, required this.onTap, this.open = false});
  final FocusNode node;
  final VoidCallback onTap;
  final bool open;
  @override
  Widget build(BuildContext context) {
    if (context.store.kidsMode) return const SizedBox.shrink();
    return TvRailKey(label: 'Movies & Shows', icon: const WatchAppIcon(size: 26), node: node, on: false, open: open, onTap: onTap);
  }
}
