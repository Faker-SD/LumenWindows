import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/db.dart';
import '../ui/look.dart';
import 'match_timeline.dart';

const partColumn = 46.0;
const partGap = 24.0;

String _sideName(Row0 g, String side) => '${g['${side}_short'] ?? g[side] ?? ''}';

/// A small title over a block.
Widget partHeading(String t) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w600)),
);

/// One row's padding inside a [Group0].
Widget partRow(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: child);

/// Two blocks side by side, or one under the other when there is little room.
class PartPair extends StatelessWidget {
  const PartPair(this.left, this.right, {super.key});
  final Widget left;
  final Widget right;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => box.maxWidth < 460
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, const SizedBox(height: partGap), right])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Expanded(child: left), const SizedBox(width: partGap), Expanded(child: right)],
          ),
  );
}

class TimelinePart extends StatelessWidget {
  const TimelinePart(this.v, this.g, {super.key});
  final MatchData v;
  final Row0 g;
  @override
  Widget build(BuildContext context) {
    // While it is live the newest moment matters most.
    final list = v.state == 'in' || g['state'] == 'in' ? v.moments.reversed.toList() : v.moments;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (v.winHome.isNotEmpty) ...[_WinChart(v.winHome, home: '${g['home'] ?? 'Home'}', away: '${g['away'] ?? 'Away'}'), const SizedBox(height: 18)],
        // Soccer reads down a centre line, in the order it happened.
        if (list.isNotEmpty && g['sport'] == 'Soccer')
          SoccerTimeline(v.moments, g, finished: (v.state ?? g['state']) == 'post')
        else if (list.isNotEmpty) ...[
          partHeading(v.momentsTitle),
          // Plays that say their quarter or period read under one heading each.
          if (list.every((m) => m.period != null))
            for (final (i, run) in _byPeriod(list).indexed) ...[
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 2 : 14, bottom: 6),
                child: Text(run.first.period!, style: ts(13.5, w: FontWeight.w500, c: Ink0.dim)),
              ),
              Group0(children: [for (final m in run) _MomentRow(m, g, grouped: true)]),
            ]
          else
            Group0(children: [for (final m in list) _MomentRow(m, g)]),
        ],
      ],
    );
  }

  static List<List<Moment>> _byPeriod(List<Moment> list) {
    final out = <List<Moment>>[];
    for (final m in list) {
      if (out.isEmpty || out.last.first.period != m.period) out.add([]);
      out.last.add(m);
    }
    return out;
  }
}

class _MomentRow extends StatelessWidget {
  const _MomentRow(this.m, this.g, {this.grouped = false});
  final Moment m;
  final Row0 g;

  /// Under its period's heading, so it shows the team and the clock instead.
  final bool grouped;

  Widget? get _mark => switch (m.kind) {
    'score' => const DecoratedBox(
      decoration: BoxDecoration(color: Ink0.text, shape: BoxShape.circle),
      child: SizedBox.square(dimension: 8),
    ),
    'red' => const _CardMark(Ink0.live),
    'yellow' => _CardMark(Color(accents['Orange']!)),
    'sub' => const Icon(Icons.swap_horiz_rounded, size: 16, color: Ink0.dim),
    'miss' => DecoratedBox(
      decoration: BoxDecoration(border: Border.all(color: Ink0.faint), shape: BoxShape.circle),
      child: const SizedBox.square(dimension: 8),
    ),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final who = [?m.who, ?m.note].join('. ');
    return partRow(
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 70,
            child: grouped
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (m.side != null) Text(_sideName(g, m.side!), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w600)),
                      Text(m.clock ?? '', maxLines: 1, style: ts(13, c: Ink0.dim)),
                    ],
                  )
                : Text(m.when, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.dim)),
          ),
          SizedBox(width: 20, height: 20, child: Align(alignment: Alignment.centerLeft, child: _mark)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.title, style: ts(14.5, w: FontWeight.w500)),
                if (who.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(who, style: ts(13.5, c: Ink0.dim))),
              ],
            ),
          ),
          if (m.score != null) ...[const SizedBox(width: 12), Text(m.score!, style: ts(14.5, w: FontWeight.w600))],
        ],
      ),
    );
  }
}

class _CardMark extends StatelessWidget {
  const _CardMark(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: 12,
    decoration: ShapeDecoration(color: color, shape: squircle(2)),
  );
}

class _WinChart extends StatelessWidget {
  const _WinChart(this.points, {required this.home, required this.away});
  final List<double> points;
  final String home;
  final String away;
  @override
  Widget build(BuildContext context) {
    final last = points.last;
    final ahead = last >= 0.5 ? home : away;
    final pct = ((last >= 0.5 ? last : 1 - last) * 100).round();
    return Card0(
      pad: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Chance of winning', style: ts(15, w: FontWeight.w600)),
          const SizedBox(height: 2),
          Text('$ahead $pct%', style: ts(13.5, c: Ink0.dim)),
          const SizedBox(height: 12),
          SizedBox(
            height: 88,
            width: double.infinity,
            child: CustomPaint(painter: _WinPainter(points)),
          ),
          const SizedBox(height: 6),
          Text('$home above the line, $away below it.', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
        ],
      ),
    );
  }
}

class _WinPainter extends CustomPainter {
  const _WinPainter(this.points);
  final List<double> points;
  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), Paint()
      ..color = Ink0.hover
      ..strokeWidth = 1);
    final line = Path();
    for (var i = 0; i < points.length; i++) {
      final x = size.width * i / (points.length - 1);
      final y = size.height * (1 - points[i].clamp(0.0, 1.0));
      i == 0 ? line.moveTo(x, y) : line.lineTo(x, y);
    }
    canvas.drawPath(line, Paint()
      ..color = Ink0.text
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_WinPainter old) => !identical(old.points, points);
}

class LineupsPart extends StatefulWidget {
  const LineupsPart(this.lineups, {super.key});
  final List<Lineup> lineups;
  @override
  State<LineupsPart> createState() => _LineupsPartState();
}

class _LineupsPartState extends State<LineupsPart> {
  bool _bench = false;

  Widget _player(Player p) => partRow(
    Row(
      children: [
        SizedBox(width: 30, child: Text(p.jersey ?? '', style: ts(13.5, c: Ink0.faint))),
        Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5))),
        if (p.position != null) ...[const SizedBox(width: 8), Text(p.position!, style: ts(13, c: Ink0.dim))],
      ],
    ),
  );

  Widget _team(Lineup l) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      partHeading(l.formation == null ? l.team : '${l.team}, ${l.formation}'),
      Group0(children: [for (final p in l.starters) _player(p)]),
      if (_bench && l.bench.isNotEmpty) ...[
        const SizedBox(height: 14),
        partHeading('Bench'),
        Group0(children: [for (final p in l.bench) _player(p)]),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l = widget.lineups;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (l.length > 1) PartPair(_team(l[0]), _team(l[1])) else _team(l[0]),
        if (l.any((t) => t.bench.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextButton(onPressed: () => setState(() => _bench = !_bench), child: Text(_bench ? 'Hide the bench' : 'Show the bench', style: ts(14, c: context.accent))),
          ),
      ],
    );
  }
}

class PlayersPart extends StatefulWidget {
  const PlayersPart(this.v, this.g, {super.key});
  final MatchData v;
  final Row0 g;
  @override
  State<PlayersPart> createState() => _PlayersPartState();
}

class _PlayersPartState extends State<PlayersPart> {
  String _side = 'away';

  Widget _table(PlayerTable t) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Group0(
          children: [
            partRow(_cells(t.title, t.columns, ts(13, w: FontWeight.w600, c: Ink0.dim), ts(13, c: Ink0.faint))),
            for (final r in t.rows) partRow(_cells(r.name, r.values, ts(14.5), ts(14.5))),
          ],
        ),
      ],
    ),
  );

  Widget _cells(String name, List<String> values, TextStyle first, TextStyle rest) => Row(
    children: [
      Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: first)),
      for (final v in values) SizedBox(width: partColumn, child: Text(v, maxLines: 1, textAlign: TextAlign.right, style: rest)),
    ],
  );

  Widget _leader(Leader l) => partRow(
    Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5)),
              Text(l.category, style: ts(13, c: Ink0.dim)),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Flexible(child: Text(l.value, maxLines: 2, textAlign: TextAlign.right, style: ts(14, w: FontWeight.w600))),
      ],
    ),
  );

  Widget _leaders(String side) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      partHeading('${widget.g[side] ?? ''}'),
      Group0(children: [for (final l in widget.v.leaders.where((l) => l.side == side)) _leader(l)]),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    if (v.tables.isEmpty) {
      final sides = ['away', 'home'].where((s) => v.leaders.any((l) => l.side == s)).toList();
      return sides.length > 1 ? PartPair(_leaders(sides[0]), _leaders(sides[1])) : _leaders(sides.first);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Picker0<String>(items: {'away': _sideName(widget.g, 'away'), 'home': _sideName(widget.g, 'home')}, value: _side, onPick: (s) => setState(() => _side = s)),
        const SizedBox(height: 12),
        for (final t in v.tables.where((t) => t.side == _side)) _table(t),
      ],
    );
  }
}
