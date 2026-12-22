import 'package:flutter/material.dart';

import '../core/data/sports_data.dart';
import '../core/data/team_colors.dart';
import '../ui/team_split.dart';

import '../core/brain/league_table.dart';
import '../core/data/table_data.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show Press0;
import 'match_sections.dart';

const _win = Color(0xFF1F9D55);
const _draw = Color(0xFF6E6E73);
const _loss = Color(0xFFD93A3A);

// Narrower than this, the table drops its form and next game.
const _roomForForm = 700.0;

// Wider than this, the table does not grow, so a team's line stays easy to follow.
const _widest = 980.0;

/// The competition's whole table, as a football site lays it out: rank and a
/// bar in the color of the place it leads to, played, won, drawn, lost, goals,
/// difference, points, the last five results and the next opponent. Until it
/// comes, or when ESPN has none, [fallback] shows instead.
class LeagueTablePart extends StatefulWidget {
  const LeagueTablePart({super.key, required this.league, required this.teams, required this.fallback, this.onTeam});
  final String league;

  /// The names of this game's teams, marked in the table.
  final Set<String> teams;
  final Widget fallback;
  final ValueChanged<String>? onTeam;
  @override
  State<LeagueTablePart> createState() => _LeagueTablePartState();
}

class _LeagueTablePartState extends State<LeagueTablePart> {
  // The table kept from last time comes first, then the fresh one.
  late Stream<List<TableGroup>?> _table = leagueTable(widget.league, context.storeOnce.supportDir);

  // Each team's colour on its line, as on the TV and the phone (the owner, 2026-12-06).
  Map<String, String> _colors = const {};

  @override
  void initState() {
    super.initState();
    _paint();
  }

  // the schedule's colours at once, ESPN's team list over them when it answers
  void _paint() {
    _colors = context.storeOnce.leagueTeamColors(widget.league);
    teamColors(widget.league).then((m) {
      if (mounted && m.isNotEmpty) setState(() => _colors = {..._colors, ...m});
    });
  }

  /// Strong at the left, fading out to the right, as the TV's table (the owner, 2026-12-06).
  static LinearGradient _fade(Color c0) {
    // a white or pale side taken darker, so the white name on it still reads
    final l = c0.computeLuminance();
    final c = l > 0.4 ? Color.lerp(c0, const Color(0xFF1B2345), 0.45)! : (l < 0.03 ? Color.lerp(c0, const Color(0xFF8A8F98), 0.35)! : c0);
    return LinearGradient(
    colors: [c, c.withValues(alpha: 0.75), c.withValues(alpha: 0.25), c.withValues(alpha: 0)],
    stops: const [0, 0.25, 0.6, 1],
  );
  }

  @override
  void didUpdateWidget(LeagueTablePart old) {
    super.didUpdateWidget(old);
    if (old.league != widget.league) {
      _table = leagueTable(widget.league, context.storeOnce.supportDir);
      _paint();
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<TableGroup>?>(
    stream: _table,
    builder: (_, got) {
      final groups = got.data;
      if (groups == null || groups.isEmpty) return widget.fallback;
      return LayoutBuilder(
        builder: (_, box) {
          final wide = box.maxWidth >= _roomForForm;
          // Kept to a width the eye can follow along a line, from team to form.
          return Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _widest),
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, g) in groups.indexed) ...[
                if (i > 0) const SizedBox(height: 18),
                if (g.title.isNotEmpty && groups.length > 1) partHeading(g.title),
                Group0(
                  children: [
                    _head(wide, _colsOf(g.lines)),
                    for (final (k, l) in g.lines.indexed) _line(l, wide, _colsOf(g.lines), k + 1),
                  ],
                ),
                if (g.zones.isNotEmpty) _zones(g.zones),
              ],
            ],
              ),
            ),
          );
        },
      );
    },
  );

  static Color? _color(String? hex) {
    final h = hex?.replaceFirst('#', '');
    if (h == null || h.length != 6) return null;
    final v = int.tryParse(h, radix: 16);
    return v == null ? null : Color(0xFF000000 | v);
  }

  /// Which columns a table needs (the owner, 2026-12-08: the NBA's "2710-2671" didn't fit): played and drawn only
  /// when any is there, for-against only when it's short, as football's are.
  static ({bool p, bool d, bool f}) _colsOf(List<TableLine> l) => (
    p: l.any((x) => x.played > 0),
    d: l.any((x) => x.drawn > 0),
    f: l.every((x) => '${x.goalsFor}-${x.goalsAgainst}'.length <= 7),
  );

  Widget _num(String v, TextStyle style, {double width = 34}) => SizedBox(width: width, child: Text(v, textAlign: TextAlign.center, style: style));

  Widget _cells({required Widget rank, required Widget team, required List<String> values, required Widget form, required Widget next, required TextStyle style, required bool wide, required ({bool p, bool d, bool f}) cols}) => Row(
    children: [
      SizedBox(width: 34, child: rank),
      Expanded(child: team),
      if (cols.p) _num(values[0], style),
      _num(values[1], style),
      if (cols.d) _num(values[2], style),
      _num(values[3], style),
      if (cols.f) _num(values[4], style, width: 62),
      _num(values[5], style, width: 44),
      _num(values[6], style.copyWith(fontWeight: FontWeight.w700), width: 44),
      if (wide) ...[const SizedBox(width: 14), SizedBox(width: 146, child: form), SizedBox(width: 60, child: Center(child: next))],
    ],
  );

  Widget _head(bool wide, ({bool p, bool d, bool f}) cols) {
    final style = ts(13, w: FontWeight.w600, c: Ink0.faint);
    // The same edge as the lines' color bar, so the columns line up.
    return Container(
      decoration: const BoxDecoration(border: Border(left: BorderSide(color: Colors.transparent, width: 3))),
      child: partRow(
      _cells(
        rank: Text('#', style: style),
        // over the names, past the crests (the owner, 2026-12-22: the space looked empty)
        team: Padding(padding: const EdgeInsets.only(left: 34), child: Text('Team', style: style)),
        values: const ['P', 'W', 'D', 'L', '+/-', 'GD', 'PTS'],
        form: Text('Form', style: style),
        next: Text('Next', style: style),
        style: style,
        wide: wide,
        cols: cols,
        ),
      ),
    );
  }

  Widget _result(String r) => Container(
    width: 24,
    height: 24,
    margin: const EdgeInsets.only(right: 5),
    alignment: Alignment.center,
    decoration: ShapeDecoration(color: r == 'W' ? _win : (r == 'L' ? _loss : _draw), shape: squircle(6)),
    child: Text(r, style: ts(12, w: FontWeight.w700, c: Colors.white)),
  );

  Widget _line(TableLine l, bool wide, ({bool p, bool d, bool f}) cols, int at) {
    final mine = widget.teams.contains(l.team);
    final hex = _colors[l.team];
    final style = ts(14.5, w: mine ? FontWeight.w700 : FontWeight.w500, c: hex != null || mine ? Ink0.text : Ink0.dim);
    final bar = _color(l.zone);
    final row = Container(
      margin: hex == null ? null : const EdgeInsets.symmetric(vertical: 1.5),
      decoration: BoxDecoration(
        color: hex == null && mine ? Ink0.raised : null,
        gradient: hex == null ? null : _fade(teamColor(hex, l.team)),
        borderRadius: hex == null ? null : BorderRadius.circular(6),
        // the teams of this game ringed in Lumen's colour, not white (the owner, 2026-12-21)
        border: mine && hex != null
            ? Border.all(color: context.accent, width: 2)
            : Border(left: BorderSide(color: bar ?? Colors.transparent, width: 3)),
      ),
      child: partRow(
        _cells(
          // a feed with no rank (all 0, the NBA's): the place in the list
          rank: Text('${l.rank > 0 ? l.rank : at}', style: style.copyWith(fontWeight: FontWeight.w600)),
          // Only the crest and name open the team's game, not the whole line.
          team: Align(alignment: Alignment.centerLeft, child: _teamKey(l, style)),
          values: ['${l.played}', '${l.won}', '${l.drawn}', '${l.lost}', '${l.goalsFor}-${l.goalsAgainst}', l.difference > 0 ? '+${l.difference}' : '${l.difference}', '${l.points}'],
          // Newest on the right, with room kept on the left for teams with fewer games.
          form: Row(mainAxisAlignment: MainAxisAlignment.end, children: [for (final r in l.form) if (r.isNotEmpty) _result(r)]),
          next: l.next == null ? const SizedBox.shrink() : Tooltip(message: l.next!, child: TeamCrest(l.nextLogo, l.next!, size: 24)),
          style: style,
          wide: wide,
          cols: cols,
        ),
      ),
    );
    return row;
  }

  Widget _teamKey(TableLine l, TextStyle style) {
    final words = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TeamCrest(l.logo, l.team, size: 24),
        const SizedBox(width: 10),
        Flexible(child: Text(l.team, maxLines: 1, overflow: TextOverflow.ellipsis, style: style.copyWith(color: Ink0.text))),
      ],
    );
    final open = widget.onTeam;
    if (open == null) return words;
    // On a TV the crest and name take focus, and OK opens the team's game.
    return Press0(
      onTap: () => open(l.team),
      radius: 8,
      child: MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => open(l.team), child: words)),
    );
  }

  Widget _zones(List<({String color, String label})> zones) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
    child: Wrap(
      spacing: 18,
      runSpacing: 6,
      children: [
        for (final z in zones)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: _color(z.color) ?? Ink0.faint, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 6),
              Text(z.label, style: ts(12.5, c: Ink0.dim)),
            ],
          ),
      ],
    ),
  );
}
