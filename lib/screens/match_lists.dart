import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/data/match_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show Press0, isTv;
import 'match_sections.dart';
import 'sports.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _boardFirst = 15;

String _date(int? s) {
  if (s == null) return '';
  final t = DateTime.fromMillisecondsSinceEpoch(s * 1000);
  return '${_months[t.month - 1]} ${t.day}';
}

class StandingsPart extends StatelessWidget {
  const StandingsPart(this.groups, {super.key, this.onTeam});
  final List<StandingGroup> groups;

  /// Pressing a team opens its game from the same round, when there is one.
  final ValueChanged<String>? onTeam;

  Widget _cells(String rank, Widget team, List<String> values, TextStyle style) => Row(
    children: [
      SizedBox(width: 28, child: Text(rank, style: style)),
      Expanded(child: team),
      for (final v in values) SizedBox(width: partColumn, child: Text(v, maxLines: 1, textAlign: TextAlign.right, style: style)),
    ],
  );

  Widget _team(StandingRow r) {
    final style = ts(14.5, w: r.mine ? FontWeight.w600 : FontWeight.w400, c: r.mine ? Ink0.text : Ink0.dim);
    final row = _row(r, style);
    final open = onTeam;
    // The pointing hand says a team can be pressed to open its game.
    if (open == null) return row;
    // On a TV the row takes focus through Press0, with the usual rim, rather than the ink's faint wash.
    return Press0(
      onTap: () => open(r.team),
      radius: 8,
      child: MouseRegion(cursor: SystemMouseCursors.click, child: InkWell(canRequestFocus: !isTv, mouseCursor: SystemMouseCursors.click, onTap: () => open(r.team), child: row)),
    );
  }

  Widget _row(StandingRow r, TextStyle style) {
    return partRow(
      _cells(
        '${r.rank}',
        Row(
          children: [
            TeamCrest(r.logo, r.team, size: 22),
            const SizedBox(width: 8),
            Expanded(child: Text(r.team, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
          ],
        ),
        r.values,
        style,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, g) in groups.indexed) ...[
        if (i > 0) const SizedBox(height: 18),
        if (g.title.isNotEmpty) partHeading(g.title),
        Group0(
          children: [
            partRow(_cells('', const SizedBox.shrink(), g.columns, ts(13, c: Ink0.faint))),
            for (final r in g.rows) _team(r),
          ],
        ),
      ],
    ],
  );
}

class FormPart extends StatelessWidget {
  const FormPart(this.v, {super.key});
  final MatchData v;

  Widget _result(String r) => Container(
    width: 24,
    height: 24,
    margin: const EdgeInsets.only(right: 5),
    alignment: Alignment.center,
    decoration: ShapeDecoration(color: Ink0.raised, shape: squircle(7)),
    child: Text(r, style: ts(12.5, w: FontWeight.w600, c: r == 'W' ? Ink0.good : Ink0.dim)),
  );

  Widget _team(TeamForm t) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      partHeading(t.team),
      Row(children: [for (final g in t.games.reversed) _result(g.result)]),
      const SizedBox(height: 10),
      Group0(
        children: [
          for (final g in t.games)
            partRow(
              Row(
                children: [
                  Expanded(child: Text('${g.home ? 'vs' : 'at'} ${g.opponent}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14))),
                  if (g.score != null) ...[const SizedBox(width: 8), Text(g.score!, style: ts(14, w: FontWeight.w500))],
                ],
              ),
            ),
        ],
      ),
    ],
  );

  Widget _meeting(Meeting m) => partRow(
    Row(
      children: [
        SizedBox(width: 58, child: Text(_date(m.at), style: ts(13.5, c: Ink0.dim))),
        Expanded(child: Text(m.away, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('${m.awayScore} - ${m.homeScore}', style: ts(14, w: FontWeight.w600))),
        Expanded(child: Text(m.home, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14))),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final teams = v.form.where((t) => t.games.isNotEmpty).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (teams.length > 1) PartPair(_team(teams[0]), _team(teams[1])) else if (teams.isNotEmpty) _team(teams[0]),
        if (v.meetings.isNotEmpty) ...[
          if (teams.isNotEmpty) const SizedBox(height: 18),
          partHeading('Head to head'),
          if (v.series != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(v.series!, style: ts(13.5, c: Ink0.dim))),
          Group0(children: [for (final m in v.meetings) _meeting(m)]),
        ],
      ],
    );
  }
}

class BoardPart extends StatefulWidget {
  const BoardPart(this.board, {super.key});
  final Leaderboard board;
  @override
  State<BoardPart> createState() => _BoardPartState();
}

class _BoardPartState extends State<BoardPart> {
  bool _all = false;

  Widget _line(BoardRow r) => partRow(
    Row(
      children: [
        SizedBox(width: 38, child: Text(r.pos, style: ts(14, c: Ink0.dim))),
        TeamCrest(r.logo, r.name, size: 22),
        const SizedBox(width: 10),
        Expanded(child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5))),
        if (r.today != null) SizedBox(width: partColumn, child: Text(r.today!, textAlign: TextAlign.right, style: ts(14, c: Ink0.dim))),
        if (r.thru != null) SizedBox(width: partColumn, child: Text(r.thru!, textAlign: TextAlign.right, style: ts(14, c: Ink0.faint))),
        if (r.total != null) SizedBox(width: partColumn, child: Text(r.total!, textAlign: TextAlign.right, style: ts(14.5, w: FontWeight.w600))),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final b = widget.board;
    final many = b.rows.length > _boardFirst;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        partHeading(b.title),
        Group0(children: [for (final r in _all || !many ? b.rows : b.rows.take(_boardFirst)) _line(r)]),
        if (many)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextButton(onPressed: () => setState(() => _all = !_all), child: Text(_all ? 'Show fewer' : 'Show all ${b.rows.length}', style: ts(14, c: context.accent))),
          ),
      ],
    );
  }
}

/// The other bouts on a card or matches in a tennis round. Rows come from
/// [cardRows], which leaves results out while scores are hidden.
class CardPart extends StatelessWidget {
  const CardPart(this.rows, this.v, this.g, {super.key});
  final List<CardRow> rows;
  final MatchData v;
  final Row0 g;

  String? _fact(String side) {
    final name = '${g[side] ?? ''}';
    final record = v.records[side];
    final rank = v.ranks[name];
    if (record != null) return '$name, $record';
    return rank == null ? null : '$name, world No. $rank';
  }

  Widget _name(String name, bool won) => Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: won ? FontWeight.w600 : FontWeight.w400, c: won ? Ink0.text : Ink0.dim));

  Widget _line(BuildContext context, CardRow r) {
    final any = r.winner != null;
    final right = r.startAt != null ? gameWhen(r.startAt!) : (r.sets ?? r.status ?? '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card0(
        onTap: r.here ? null : () => openGame(context, r.id),
        color: r.here ? Ink0.raised : Ink0.panel,
        pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _name(r.away, !any || r.winner == 'away'),
                  const SizedBox(height: 2),
                  _name(r.home, !any || r.winner == 'home'),
                  if (r.note != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(r.note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.faint))),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(right, style: ts(13.5, c: Ink0.dim)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final facts = [?_fact('away'), ?_fact('home')];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (facts.isNotEmpty) ...[
          Group0(children: [for (final f in facts) partRow(Text(f, style: ts(14.5)))]),
          const SizedBox(height: 14),
        ],
        if (rows.length > 1)
          for (final r in rows) _line(context, r),
      ],
    );
  }
}
