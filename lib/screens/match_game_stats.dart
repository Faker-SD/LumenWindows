import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import 'match_stats.dart';
import 'side_colors.dart';

// The Stats tab for every sport but soccer: the score by quarter, period or
// inning across the top, then the game's leaders beside the team stats. Like
// the soccer pieces, it only ever draws what MatchData.shown lets through, so
// Hide scores and the score delay hold here too.

String _short(Row0 g, String side) => '${g['${side}_short'] ?? g[side] ?? ''}';

// Wider than this, leaders and team stats sit side by side.
const _sideBySide = 900.0;

/// A line score: one row per team, its points in each period, then its total.
/// Away is on top, as on the board, unless the sport reads home first. It
/// shrinks to fit rather than scroll, so a remote never has to reach into it.
class LineScorePart extends StatelessWidget {
  const LineScorePart(this.line, this.g, {super.key});
  final LineScore line;
  final Row0 g;

  static const _teamWidth = 92.0;
  static const _cell = 36.0;
  static const _total = 42.0;

  Widget _cells(Widget team, List<String> periods, List<String> totals, {required bool head}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(width: _teamWidth, child: team),
      for (final p in periods) SizedBox(width: _cell, child: Text(p, maxLines: 1, textAlign: TextAlign.center, style: ts(head ? 13 : 14.5, c: head ? Ink0.faint : Ink0.dim))),
      const SizedBox(width: 10),
      for (final t in totals) SizedBox(width: _total, child: Text(t, maxLines: 1, textAlign: TextAlign.center, style: ts(head ? 13 : 15.5, w: head ? FontWeight.w600 : FontWeight.w700, c: head ? Ink0.dim : Ink0.text))),
    ],
  );

  Widget _team(LineRow r) {
    final name = r.team.isNotEmpty ? r.team : _short(g, r.side);
    return Row(
      children: [
        TeamCrest(g['${r.side}_logo'] as String?, '${g[r.side] ?? name}', size: 22),
        const SizedBox(width: 8),
        Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w600))),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final (first, second) = sidesInOrder(g);
    final rows = [for (final s in [first, second]) ?line.rows.where((r) => r.side == s).firstOrNull];
    return Card0(
      pad: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(line.title, style: ts(15, w: FontWeight.w600)),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _cells(const SizedBox.shrink(), line.heads, line.totalHeads, head: true),
                  for (final r in rows) Padding(padding: const EdgeInsets.only(top: 8), child: _cells(_team(r), r.periods, r.totals, head: false)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Each side's best in a few categories, the two either side of what is
/// counted, as the team stats are laid out.
class LeadersPart extends StatelessWidget {
  const LeadersPart(this.v, this.g, {super.key});
  final MatchData v;
  final Row0 g;

  Widget _who(Leader? l, bool left) {
    if (l == null) return const SizedBox.shrink();
    final align = left ? TextAlign.left : TextAlign.right;
    return Column(
      crossAxisAlignment: left ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: align, style: ts(14.5, w: FontWeight.w500)),
        const SizedBox(height: 2),
        Text(l.value, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: align, style: ts(13, c: Ink0.dim)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final (first, second) = sidesInOrder(g);
    final kinds = <String>[];
    for (final l in v.leaders) {
      if (!kinds.contains(l.category)) kinds.add(l.category);
    }
    Leader? of(String side, String kind) => v.leaders.where((l) => l.side == side && l.category == kind).firstOrNull;
    final before = (v.state ?? g['state']) == 'pre';
    return Card0(
      pad: const EdgeInsets.fromLTRB(20, 16, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // the two crests, so whose leaders they are shows (the owner, 2026-12-06)
              sideCrests(g, size: 36).$1,
              Expanded(child: Text(before ? 'Season leaders' : 'Game leaders', textAlign: TextAlign.center, style: ts(16, w: FontWeight.w600))),
              sideCrests(g, size: 36).$2,
            ],
          ),
          const SizedBox(height: 12),
          for (final k in kinds)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  Expanded(child: _who(of(first, k), true)),
                  SizedBox(
                    width: 112,
                    child: Text(k, maxLines: 2, textAlign: TextAlign.center, style: ts(13.5, c: Ink0.dim)),
                  ),
                  Expanded(child: _who(of(second, k), false)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Basketball while it is played: the five on the floor for each team, with
/// their points, shots, rebounds, assists and fouls, above the leaders.
class OnCourtPart extends StatelessWidget {
  const OnCourtPart(this.tables, this.g, {super.key});
  final List<PlayerTable> tables;
  final Row0 g;

  static const _cols = ['PTS', 'FG', 'REB', 'AST', 'PF'];

  /// Null unless the game is on and the box score says who is on the floor.
  static OnCourtPart? of(MatchData v, Row0 g) {
    if (g['sport'] != 'Basketball' || (v.state ?? g['state']) != 'in') return null;
    final t = [for (final x in v.box) if (x.rows.any((r) => r.onCourt)) x];
    return t.isEmpty ? null : OnCourtPart(t, g);
  }

  @override
  Widget build(BuildContext context) {
    final (first, second) = sidesInOrder(g);
    final ordered = [...tables.where((t) => t.side == first), ...tables.where((t) => t.side == second)];
    Widget cell(String t, {bool strong = false}) => SizedBox(width: 48, child: Text(t, textAlign: TextAlign.right, style: ts(strong ? 15 : 14, w: strong ? FontWeight.w700 : FontWeight.w400, c: strong ? Ink0.text : Ink0.dim)));
    return Card0(
      pad: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('On the court', style: ts(16, w: FontWeight.w600)),
          for (final t in ordered) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                TeamCrest(g['${t.side}_logo'] as String?, '${g[t.side] ?? ''}', size: 28),
                const SizedBox(width: 10),
                Text('${g[t.side] ?? ''}', style: ts(15, w: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 8),
            Row(children: [Expanded(child: Text('PLAYER', style: ts(12, w: FontWeight.w600, c: Ink0.faint))), for (final c in _cols) SizedBox(width: 48, child: Text(c, textAlign: TextAlign.right, style: ts(12, w: FontWeight.w600, c: Ink0.faint)))]),
            const Divider(height: 14),
            for (final r in t.rows.where((r) => r.onCourt))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: Ink0.solidRaised,
                      child: r.photo == null ? Text(r.name.isEmpty ? '?' : r.name[0], style: ts(14, c: Ink0.dim)) : ClipOval(child: Art(r.photo, cache: 120, fallback: const SizedBox())),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
                          Text([if (r.jersey != null) '#${r.jersey}', ?r.position].join(' · '), style: ts(12.5, c: Ink0.faint)),
                        ],
                      ),
                    ),
                    for (final c in _cols) cell(t.columns.contains(c) ? r.values[t.columns.indexOf(c)] : '', strong: c == 'PTS'),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// The Stats tab off the soccer pitch: the line score, then team stats and
/// leaders side by side when there is room, one above the other when not.
class GameStatsTab extends StatelessWidget {
  const GameStatsTab(this.v, this.g, {super.key, this.inLeaders});
  final MatchData v;
  final Row0 g;

  /// The page shows the leaders beside its preview: this goes in their place (each side's next game).
  final Widget? inLeaders;

  @override
  Widget build(BuildContext context) {
    final stats = v.stats.isEmpty && v.beats.isEmpty ? null : StatsTab(v, g);
    final leaders = inLeaders ?? (v.leaders.isEmpty ? null : LeadersPart(v, g));
    final line = v.line == null ? null : LineScorePart(v.line!, g);
    final court = OnCourtPart.of(v, g);
    return LayoutBuilder(
      builder: (_, box) {
        final both = stats != null && leaders != null && box.maxWidth >= _sideBySide;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (line != null) ...[line, if (stats != null || leaders != null || court != null) const SizedBox(height: 12)],
            // Above the leaders, as the sports sites have it.
            if (court != null) ...[court, if (stats != null || leaders != null) const SizedBox(height: 12)],
            if (both)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: stats),
                  const SizedBox(width: 12),
                  Expanded(child: leaders),
                ],
              )
            else ...[
              ?leaders,
              if (stats != null && leaders != null) const SizedBox(height: 12),
              ?stats,
            ],
          ],
        );
      },
    );
  }
}
