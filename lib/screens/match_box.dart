import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import 'match_sections.dart';

// The Box score tab: one team at a time, picked at the top, every player's
// line in that team's tables. Only what MatchData.shown lets through is drawn,
// so it is empty while scores are hidden.

// A player's name keeps at least this much room; columns past it are left off.
const _nameRoom = 132.0;
const _cellLeast = 40.0;
// Roughly one figure's width at the row's size, for sizing a column to its widest value.
const _figure = 8.2;

/// Every player's line for the team picked above. A remote moves between the
/// two teams on the picker, and the page scrolls past the rows, which hold
/// nothing to press.
class BoxScorePart extends StatefulWidget {
  const BoxScorePart(this.v, this.g, {super.key});
  final MatchData v;
  final Row0 g;
  @override
  State<BoxScorePart> createState() => _BoxScorePartState();
}

class _BoxScorePartState extends State<BoxScorePart> {
  String? _side;

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final (first, second) = sidesInOrder(g);
    final sides = [first, second].where((s) => widget.v.box.any((t) => t.side == s)).toList();
    if (sides.isEmpty) return const SizedBox.shrink();
    final side = sides.contains(_side) ? _side! : sides.first;
    final tables = widget.v.box.where((t) => t.side == side).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (sides.length > 1) ...[
          Picker0<String>(items: {for (final s in sides) s: '${g[s] ?? g['${s}_short'] ?? s}'}, value: side, onPick: (s) => setState(() => _side = s)),
          const SizedBox(height: 12),
        ],
        for (final (i, t) in tables.indexed) ...[
          if (i > 0) const SizedBox(height: 16),
          // A table without starters names itself in its first row.
          if (t.split && tables.length > 1) partHeading(t.title),
          BoxTable(t),
        ],
      ],
    );
  }
}

/// One table of a box score. As many columns as fit are shown, best first, so
/// a phone keeps minutes and points and a wide screen has the lot.
class BoxTable extends StatelessWidget {
  const BoxTable(this.t, {super.key});
  final PlayerTable t;

  double _width(int i) {
    var most = t.columns[i].length;
    for (final r in t.rows) {
      if (i < r.values.length && r.values[i].length > most) most = r.values[i].length;
    }
    final total = t.totals;
    if (total != null && i < total.length && total[i].length > most) most = total[i].length;
    final w = most * _figure + 10;
    return w < _cellLeast ? _cellLeast : w;
  }

  List<int> _fit(double room) {
    final out = <int>[];
    var used = 0.0;
    for (var i = 0; i < t.columns.length; i++) {
      final w = _width(i);
      if (used + w > room && out.isNotEmpty) break;
      used += w;
      out.add(i);
    }
    return out;
  }

  Widget _line(Widget name, List<String> values, List<int> shown, List<double> widths, TextStyle style) => partRow(
    Row(
      children: [
        Expanded(child: name),
        for (final (k, i) in shown.indexed)
          SizedBox(width: widths[k], child: Text(i < values.length ? values[i] : '', maxLines: 1, textAlign: TextAlign.right, style: style)),
      ],
    ),
  );

  Widget _name(PlayerRow r) => Row(
    children: [
      Flexible(child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5))),
      if (r.position != null) ...[const SizedBox(width: 6), Text(r.position!, style: ts(12.5, c: Ink0.faint))],
    ],
  );

  Widget _head(String title, List<int> shown, List<double> widths) =>
      _line(Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, w: FontWeight.w600, c: Ink0.dim)), t.columns, shown, widths, ts(13, c: Ink0.faint));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      // partRow pads each side by 14.
      final shown = _fit(box.maxWidth - 28 - _nameRoom);
      final widths = [for (final i in shown) _width(i)];
      final played = t.rows.where((r) => r.note == null).toList();
      final out = t.rows.where((r) => r.note != null).toList();
      final starters = t.split ? played.where((r) => r.starter).toList() : played;
      final bench = t.split ? played.where((r) => !r.starter).toList() : const <PlayerRow>[];
      final rows = <Widget>[
        _head(t.split ? 'Starters' : t.title, shown, widths),
        for (final r in starters) _line(_name(r), r.values, shown, widths, ts(14.5)),
        if (bench.isNotEmpty) ...[
          _head('Bench', shown, widths),
          for (final r in bench) _line(_name(r), r.values, shown, widths, ts(14.5)),
        ],
        for (final r in out)
          partRow(
            Row(
              children: [
                Expanded(child: _name(r)),
                const SizedBox(width: 12),
                Flexible(child: Text(r.note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.faint))),
              ],
            ),
          ),
        if (t.totals != null) _line(Text('Team', style: ts(14.5, w: FontWeight.w600)), t.totals!, shown, widths, ts(14.5, w: FontWeight.w600)),
      ];
      return Group0(children: rows);
    },
  );
}
