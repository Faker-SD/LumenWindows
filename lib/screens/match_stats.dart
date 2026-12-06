import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import 'match_momentum.dart';
import 'match_sections.dart' show TimelinePart;
import 'side_colors.dart';


/// A game's team stats: possession as one wide split bar, then each stat as
/// the two numbers either side of its name, the better one marked. Away is on
/// the left, as on the board above.
class StatsPart extends StatelessWidget {
  const StatsPart(this.v, this.g, {super.key});
  final MatchData v;
  final Row0 g;

  static bool _isShare(StatPair s) => s.label.toLowerCase().contains('possession');

  // The side ahead gets a lit pill; level stats get none.
  Widget _value(BuildContext context, String text, bool ahead, TextAlign align) {
    // the side ahead lit in its own colour (the owner, 2026-12-06)
    final (l, r) = sideColors(g);
    final fill = align == TextAlign.left ? l : r;
    final t = Text(text, textAlign: align, style: ts(15, w: FontWeight.w600, c: ahead ? inkOn(fill) : Ink0.text));
    return SizedBox(
      width: 76,
      child: Align(
        alignment: align == TextAlign.left ? Alignment.centerLeft : Alignment.centerRight,
        child: ahead ? Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3), decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()), child: t) : t,
      ),
    );
  }

  // The side shown on the left, its value, and its share of the bar.
  bool get _homeLeft => homeFirst(g);
  String _left(StatPair s) => _homeLeft ? s.home : s.away;
  String _right(StatPair s) => _homeLeft ? s.away : s.home;
  double _leftShare(StatPair s) => _homeLeft ? 1 - s.awayShare : s.awayShare;

  // With turnovers and the like, the smaller number is the one marked.
  Widget _row(BuildContext context, StatPair s) {
    final lead = s.fewer ? 1 - _leftShare(s) : _leftShare(s);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          _value(context, _left(s), lead > 0.5, TextAlign.left),
          Expanded(child: Text(s.label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, c: Ink0.dim))),
          _value(context, _right(s), lead < 0.5, TextAlign.right),
        ],
      ),
    );
  }

  // Possession reads best as one bar split in two, each half with its share.
  Widget _share(BuildContext context, StatPair s) {
    final away = (_leftShare(s) * 1000).round().clamp(1, 999);
    Widget half(String text, int flex, Color fill, Color ink, bool left) => Expanded(
      flex: flex,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: left ? Alignment.centerLeft : Alignment.centerRight,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.horizontal(left: Radius.circular(left ? 18 : 0), right: Radius.circular(left ? 0 : 18)),
        ),
        child: Text(text, maxLines: 1, overflow: TextOverflow.clip, style: ts(15, w: FontWeight.w600, c: ink)),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          Text(s.label, style: ts(14, w: FontWeight.w500, c: Ink0.dim)),
          const SizedBox(height: 10),
          Row(
            children: [
              half(_left(s), away, sideColors(g).$1, inkOn(sideColors(g).$1), true),
              const SizedBox(width: 3),
              half(_right(s), 1000 - away, sideColors(g).$2, inkOn(sideColors(g).$2), false),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final share = v.stats.where(_isShare).firstOrNull;
    return Card0(
      pad: const EdgeInsets.fromLTRB(20, 16, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // the two crests, not their short names (the owner, 2026-12-06)
              sideCrests(g, size: 40).$1,
              Expanded(child: Text(v.statsTitle, textAlign: TextAlign.center, style: ts(16, w: FontWeight.w600))),
              sideCrests(g, size: 40).$2,
            ],
          ),
          const SizedBox(height: 16),
          if (share != null) _share(context, share),
          for (final s in v.stats)
            if (s != share) _row(context, s),
        ],
      ),
    );
  }
}

/// The Stats tab: momentum beside the team stats when there is room, above
/// them when not, and the stats alone when the feed has no run of play.
class StatsTab extends StatelessWidget {
  const StatsTab(this.v, this.g, {super.key});
  final MatchData v;
  final Row0 g;

  @override
  Widget build(BuildContext context) {
    final stats = v.stats.isEmpty ? null : StatsPart(v, g);
    if (v.beats.isEmpty) return stats ?? const SizedBox.shrink();
    final swing = MomentumCard(v, finished: (v.state ?? g['state']) == 'post', up: sidesInOrder(g).$1, g: g);
    if (stats == null) return swing;
    return LayoutBuilder(
      builder: (_, box) => box.maxWidth >= 900
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: swing),
                const SizedBox(width: 12),
                Expanded(child: stats),
              ],
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [swing, const SizedBox(height: 12), stats]),
    );
  }
}

/// A soccer game once it has begun: the timeline on the left, and on the
/// right the momentum, smaller, with the team stats under it, on one page.
class SummaryTab extends StatelessWidget {
  const SummaryTab(this.v, this.g, {super.key, this.momentumAside = false});
  final MatchData v;
  final Row0 g;

  /// The momentum is drawn elsewhere on the page (beside the preview), so the timeline and the team stats sit
  /// side by side (the owner, 2026-12-06).
  final bool momentumAside;

  @override
  Widget build(BuildContext context) {
    final timeline = v.moments.isEmpty && v.winHome.isEmpty ? null : TimelinePart(v, g);
    final swing = v.beats.isEmpty || momentumAside ? null : MomentumCard(v, finished: (v.state ?? g['state']) == 'post', up: sidesInOrder(g).$1, g: g);
    final stats = v.stats.isEmpty ? null : StatsPart(v, g);
    final right = [?swing, if (swing != null && stats != null) const SizedBox(height: 12), ?stats];
    if (timeline == null) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right);
    if (right.isEmpty) return timeline;
    return LayoutBuilder(
      builder: (_, box) => box.maxWidth >= 900
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 11, child: timeline),
                const SizedBox(width: 12),
                Expanded(flex: 9, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
              ],
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [timeline, const SizedBox(height: 12), ...right]),
    );
  }
}
