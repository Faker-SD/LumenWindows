import 'package:flutter/material.dart';

import '../core/brain/teams.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';

/// A game on Home's spotlight, as a broadcast's scoreboard: each team's colour on its own side, the crests big with
/// the names under them, the score in a glass board in the middle, the competition over it and Watch under it
/// (the owner, 2026-12-21: the old one, names at the left, didn't look good).
class SpotlightGame extends StatelessWidget {
  const SpotlightGame(this.r, {super.key, required this.height, required this.onWatch, this.sides = const ('away', 'home'), this.watch = 'Watch live', this.onDetails});
  final Row0 r;
  final double height;
  final VoidCallback onWatch;

  /// Which side shows at the left and which at the right (soccer: the home side first).
  final (String, String) sides;
  final String watch;
  final VoidCallback? onDetails;

  String _n(String side) => '${r[side] ?? ''}';

  Widget _backdrop() {
    final a = teamColor(r['${sides.$1}_color'] as String?, _n(sides.$1)), h = teamColor(r['${sides.$2}_color'] as String?, _n(sides.$2));
    Color deep(Color c, double k) => Color.lerp(c, const Color(0xFF05060A), k)!;
    Widget faint(String side) => Opacity(
      opacity: 0.1,
      child: TeamCrest(r['${side}_logo'] as String?, _n(side), short: r['${side}_short'] as String?, size: height * 0.95),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        // each side in its team's colour, meeting dark in the middle
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [deep(a, 0.15), deep(a, 0.62), const Color(0xFF07080D), deep(h, 0.62), deep(h, 0.15)], stops: const [0, 0.3, 0.5, 0.7, 1]),
          ),
        ),
        Positioned(
          left: -height * 0.28,
          top: 0,
          bottom: 0,
          child: Center(child: faint(sides.$1)),
        ),
        Positioned(
          right: -height * 0.28,
          top: 0,
          bottom: 0,
          child: Center(child: faint(sides.$2)),
        ),
        // light from above, dark below, so the words read
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1AFFFFFF), Color(0x00000000), Color(0xB305060A)], stops: [0, 0.4, 1]),
          ),
        ),
      ],
    );
  }

  Widget _team(String side, bool dim) {
    final crest = height * 0.27;
    return Opacity(
      opacity: dim ? 0.55 : 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 40, offset: const Offset(0, 14))],
            ),
            child: TeamCrest(r['${side}_logo'] as String?, _n(side), short: r['${side}_short'] as String?, size: crest),
          ),
          const SizedBox(height: 14),
          Text(
            _n(side),
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: ts(26, w: FontWeight.w800).copyWith(height: 1.1),
          ),
        ],
      ),
    );
  }

  Widget _board(BuildContext context) {
    final state = '${r['state'] ?? ''}';
    final hide = context.store.hideScores;
    final scored = state != 'pre' && !hide && r['${sides.$1}_score'] != null && r['${sides.$2}_score'] != null;
    final big = ts(height * 0.15, w: FontWeight.w900).copyWith(height: 1, fontFeatures: const [FontFeature.tabularFigures()]);
    final Widget middle = scored
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${r['${sides.$1}_score']}', style: big),
              Container(width: 2, height: height * 0.11, margin: const EdgeInsets.symmetric(horizontal: 26), color: Colors.white.withValues(alpha: 0.25)),
              Text('${r['${sides.$2}_score']}', style: big),
            ],
          )
        : Text(state == 'pre' && r['start_at'] is int ? clock(r['start_at'] as int) : 'VS', style: ts(height * 0.085, w: FontWeight.w800).copyWith(height: 1));
    final Widget under = switch (state) {
      'in' => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: const Color(0xFFE5304A), borderRadius: BorderRadius.circular(20)),
            child: Text('LIVE', style: ts(12.5, w: FontWeight.w800)),
          ),
          if ('${r['clock'] ?? ''}'.isNotEmpty) ...[const SizedBox(width: 10), Text('${r['clock']}', style: ts(16, w: FontWeight.w700))],
        ],
      ),
      'post' => Text(
        'Final',
        style: ts(15, w: FontWeight.w700, c: Ink0.dim),
      ),
      _ => Text(
        'Starts',
        style: ts(15, w: FontWeight.w600, c: Ink0.dim),
      ),
    };
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 34, vertical: height * 0.04),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 1.5),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [middle, const SizedBox(height: 12), under]),
    );
  }

  Widget _league() {
    final league = '${r['league'] ?? ''}';
    final logo = leagueLogo(league);
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // a white plate, so a dark badge still shows
          Container(
            width: 30,
            height: 30,
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: logo == null
                ? const Icon(Icons.emoji_events_rounded, size: 17, color: Color(0xFF1B1E28))
                : Art(
                    logo,
                    cache: 72,
                    fit: BoxFit.contain,
                    fallback: const Icon(Icons.emoji_events_rounded, size: 17, color: Color(0xFF1B1E28)),
                  ),
          ),
          const SizedBox(width: 10),
          Text(league, style: ts(14.5, w: FontWeight.w700)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final over = r['state'] == 'post' && !context.store.hideScores;
    final a = int.tryParse('${r['${sides.$1}_score'] ?? ''}'), h = int.tryParse('${r['${sides.$2}_score'] ?? ''}');
    final nets = '${r['networks'] ?? ''}';
    return Stack(
      fit: StackFit.expand,
      children: [
        _backdrop(),
        Padding(
          padding: EdgeInsets.fromLTRB(80, height * 0.07, 80, height * 0.08),
          child: Column(
            children: [
              _league(),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: SizedBox(width: height * 0.6, child: _team(sides.$1, over && a != null && h != null && a < h)),
                    ),
                    const SizedBox(width: 24),
                    _board(context),
                    const SizedBox(width: 24),
                    Flexible(
                      child: SizedBox(width: height * 0.6, child: _team(sides.$2, over && a != null && h != null && h < a)),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Action0(watch, main: true, start: true, icon: Icons.play_arrow_rounded, onTap: onWatch),
                  if (onDetails != null) ...[const SizedBox(width: 12), Action0('Details', icon: Icons.bar_chart_rounded, onTap: onDetails)],
                  if (nets.isNotEmpty) ...[const SizedBox(width: 16), Text(nets, style: ts(14, c: Ink0.dim))],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
