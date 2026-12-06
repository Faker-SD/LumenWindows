import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import 'side_colors.dart';

// A soccer game's events down a centre line: the minute in a round bubble, each
// side's events on the half the board above shows it on, home on the left. Half time splits the two halves with the score at the break.

const _bubble = 40.0;
const _in = Color(0xFF30D158);

/// The minute a moment happened, and any added time: 45'+2' is (45, 2).
(int, int) momentMinute(String when) {
  final m = RegExp(r"(\d+)'?(?:\s*\+\s*(\d+))?").firstMatch(when);
  if (m == null) return (0, 0);
  return (int.parse(m[1]!), int.tryParse(m[2] ?? '') ?? 0);
}

class SoccerTimeline extends StatelessWidget {
  const SoccerTimeline(this.moments, this.g, {super.key, required this.finished});
  final List<Moment> moments;
  final Row0 g;
  final bool finished;

  @override
  Widget build(BuildContext context) {
    final (leftSide, _) = sidesInOrder(g);
    // Scores read left side first, as on the board.
    var left = 0;
    var right = 0;
    var halfDone = false;
    final rows = <Widget>[];
    for (final m in moments) {
      final (minute, _) = momentMinute(m.when);
      if (!halfDone && minute > 45) {
        halfDone = true;
        rows.add(_Break('HT  $left - $right'));
      }
      String? score;
      if (m.kind == 'score') {
        if (m.side == leftSide) {
          left++;
        } else if (m.side != null) {
          right++;
        }
        score = '$left - $right';
      }
      rows.add(_Event(m, score: score, onLeft: m.side == leftSide, ring: m.side == null ? null : (m.side == leftSide ? sideColors(g).$1 : sideColors(g).$2)));
    }
    if (finished && moments.isNotEmpty) rows.add(_Break('FT  $left - $right'));
    return Card0(
      pad: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // each side's crest over its half
          Row(children: [sideCrests(g, size: 40).$1, Expanded(child: Text('Events', textAlign: TextAlign.center, style: ts(16, w: FontWeight.w600))), sideCrests(g, size: 40).$2]),
          const SizedBox(height: 14),
          ...rows,
        ],
      ),
    );
  }
}

class _Break extends StatelessWidget {
  const _Break(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        const Expanded(child: Divider(color: Ink0.line, height: 1)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(text, style: ts(13.5, w: FontWeight.w600))),
        const Expanded(child: Divider(color: Ink0.line, height: 1)),
      ],
    ),
  );
}

class _Event extends StatelessWidget {
  const _Event(this.m, {this.score, required this.onLeft, this.ring});
  final Moment m;
  final bool onLeft;

  /// Its side's colour round the icon, so whose it is shows at a glance (the owner, 2026-12-06).
  final Color? ring;

  /// The score after a goal, away first.
  final String? score;

  Widget _icon() => Container(
    width: 28,
    height: 28,
    alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, color: Ink0.raised, border: ring == null ? null : Border.all(color: ring!, width: 2.5)),
    child: switch (m.kind) {
      'score' => const Icon(Icons.sports_soccer_rounded, size: 17, color: Ink0.text),
      'yellow' => _card(const Color(0xFFFFD60A)),
      'red' => _card(Ink0.live),
      'sub' => const Icon(Icons.swap_horiz_rounded, size: 18, color: Ink0.text),
      'miss' => const Icon(Icons.close_rounded, size: 16, color: Ink0.dim),
      _ => const SizedBox.shrink(),
    },
  );

  static Widget _card(Color c) => Container(width: 11, height: 15, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)));

  // A substitution reads in two colors: who came on, then who went off.
  Widget _words(bool left) {
    final align = left ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final textAlign = left ? TextAlign.right : TextAlign.left;
    final List<Widget> lines;
    if (m.kind == 'sub') {
      final off = (m.note ?? '').replaceFirst('Replaces ', '');
      lines = [
        Text(m.who ?? '', textAlign: textAlign, style: ts(14, w: FontWeight.w600, c: _in)),
        if (off.isNotEmpty) Text(off, textAlign: textAlign, style: ts(14, w: FontWeight.w600, c: Ink0.live)),
      ];
    } else {
      final name = m.who ?? m.title;
      lines = [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: name, style: ts(14, w: FontWeight.w600)),
              if (score != null) TextSpan(text: '  ($score)', style: ts(14, w: FontWeight.w600, c: Ink0.dim)),
            ],
          ),
          textAlign: textAlign,
        ),
        if (m.note != null) Text(m.note!.replaceFirst('Assist from', 'assist by'), textAlign: textAlign, style: ts(13, c: Ink0.dim)),
        // A missed penalty says what happened under the taker's name.
        if (m.kind == 'miss' && m.who != null) Text(m.title, textAlign: textAlign, style: ts(13, c: Ink0.dim)),
      ];
    }
    return Column(crossAxisAlignment: align, mainAxisSize: MainAxisSize.min, children: lines);
  }

  @override
  Widget build(BuildContext context) {
    final (minute, added) = momentMinute(m.when);
    final left = onLeft;
    final side = Row(
      mainAxisAlignment: left ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: left
          ? [Flexible(child: _words(true)), const SizedBox(width: 10), _icon(), const SizedBox(width: 12)]
          : [const SizedBox(width: 12), _icon(), const SizedBox(width: 10), Flexible(child: _words(false))],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(child: left ? side : const SizedBox.shrink()),
          SizedBox(
            width: _bubble,
            height: _bubble,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Ink0.hover),
                  child: Text(m.when.isEmpty ? '' : "$minute'", style: ts(13, w: FontWeight.w600)),
                ),
                if (added > 0)
                  Positioned(
                    right: -8,
                    bottom: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(color: Ink0.solidRaised, borderRadius: BorderRadius.circular(8)),
                      child: Text('+$added', style: ts(10.5, w: FontWeight.w600)),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(child: left ? const SizedBox.shrink() : side),
        ],
      ),
    );
  }
}
