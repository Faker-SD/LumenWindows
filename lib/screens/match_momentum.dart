import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/db.dart';
import '../ui/look.dart';
import 'side_colors.dart';

// Momentum is not in the feed, so it is drawn from what each side did: every
// goal, shot and corner pushes its side's curve up (away) or down (home) for a
// few minutes around it. A side on top for a while has been attacking.

const _weight = {'goal': 4.0, 'onTarget': 3.0, 'shot': 2.0, 'corner': 1.0};

/// The curve from -1 (the other side pressing) to 1 ([up] pressing), one point every
/// [step] minutes from kickoff to [end].
List<double> momentum(List<Beat> beats, {required double end, double step = 0.5, double spread = 2.5, String up = 'away'}) {
  final n = (end / step).ceil() + 1;
  final out = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    final t = i * step;
    var v = 0.0;
    for (final b in beats) {
      final d = (t - b.minute) / spread;
      if (d.abs() > 3) continue;
      final w = math.exp(-d * d / 2) * (_weight[b.kind] ?? 1);
      v += b.side == up ? w : -w;
    }
    out[i] = v;
  }
  final top = out.fold(0.0, (m, v) => math.max(m, v.abs()));
  return top == 0 ? out : [for (final v in out) v / top];
}

class MomentumCard extends StatelessWidget {
  const MomentumCard(this.v, {super.key, required this.finished, this.up = 'away', this.g});
  final MatchData v;

  /// The game, for its sides' own colours; without it, the page's gold and white.
  final Row0? g;
  final bool finished;

  /// The side drawn above the line in gold: the one shown on the left.
  final String up;

  static const _chartH = 190.0;

  @override
  Widget build(BuildContext context) {
    final away = v.lineups.where((l) => l.side == up).firstOrNull;
    final home = v.lineups.where((l) => l.side != up).firstOrNull;
    // each side in its own colour (side_colors.dart), the one above the line first; else the page's gold and white
    final game = g;
    final (awayColor, homeColor) = game == null ? (context.accent, Ink0.text) : sideColors(game);
    final last = v.beats.isEmpty ? 0.0 : v.beats.last.minute;
    final end = math.max(90.0, last.ceilToDouble());
    final curve = momentum(v.beats, end: end, up: up);
    final goals = v.beats.where((b) => b.kind == 'goal').toList();
    return Card0(
      pad: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Momentum', textAlign: TextAlign.center, style: ts(16, w: FontWeight.w600)),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (l, c) in [(away, awayColor), (home, homeColor)])
                if (l != null) ...[
                  Container(width: 9, height: 9, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text(l.team, style: ts(12.5, c: Ink0.dim)),
                  const SizedBox(width: 14),
                ],
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (_, box) {
              final w = box.maxWidth;
              return SizedBox(
                height: _chartH,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(child: CustomPaint(painter: _Curve(curve, end: end, away: awayColor, home: homeColor))),
                    // Goals sit at the edge of the scorer's half of the chart.
                    for (final g in goals)
                      Positioned(
                        left: (w * g.minute / end - 8).clamp(0, w - 16),
                        top: g.side == up ? 0 : _chartH - 16,
                        child: const Icon(Icons.sports_soccer_rounded, size: 16, color: Ink0.text),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (_, box) => SizedBox(
              height: 16,
              child: Stack(
                children: [
                  Positioned(left: 0, child: Text("0'", style: ts(12, w: FontWeight.w600, c: Ink0.dim))),
                  Positioned(left: box.maxWidth * 45 / end - 10, child: Text('HT', style: ts(12, w: FontWeight.w600, c: Ink0.dim))),
                  Positioned(right: 0, child: Text(finished ? 'FT' : "${last.floor()}'", style: ts(12, w: FontWeight.w600, c: Ink0.dim))),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Curve extends CustomPainter {
  _Curve(this.points, {required this.end, required this.away, required this.home});
  final List<double> points;
  final double end;
  final Color away;
  final Color home;

  @override
  void paint(Canvas c, Size s) {
    final mid = s.height / 2;
    final reach = mid - 18;
    final dots = Paint()
      ..color = const Color(0x33FFFFFF)
      ..strokeWidth = 1;
    for (var x = 0.0; x < s.width; x += 6) {
      c.drawLine(Offset(x, mid), Offset(x + 2, mid), dots);
    }
    final half = s.width * 45 / end;
    for (var y = 0.0; y < s.height; y += 6) {
      c.drawLine(Offset(half, y), Offset(half, y + 2), dots);
    }
    if (points.length < 2) return;
    Path side(bool up) {
      final p = Path()..moveTo(0, mid);
      for (final (i, v) in points.indexed) {
        final x = s.width * i / (points.length - 1);
        final part = up ? math.max(v, 0.0) : math.min(v, 0.0);
        p.lineTo(x, mid - part * reach);
      }
      return p
        ..lineTo(s.width, mid)
        ..close();
    }

    c.drawPath(side(true), Paint()..color = away);
    c.drawPath(side(false), Paint()..color = home);
  }

  @override
  bool shouldRepaint(_Curve old) => old.points != points || old.away != away || old.home != home;
}
