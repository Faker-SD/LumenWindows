import 'package:flutter/material.dart';

import '../core/brain/match_model.dart';
import '../core/data/photos_data.dart';
import '../ui/art.dart';
import '../ui/look.dart';

// The lineups on a pitch, each side on the half the board above shows it on:
// home on the left for soccer, away on the left for North American sports. Each starter stands where the
// formation puts them, with their photo, number, and what happened to them.

double _depth(String? position) {
  final base = (position ?? '').toUpperCase().split('-').first;
  return switch (base) {
    'G' || 'GK' => 0,
    'D' || 'CD' || 'CB' || 'LB' || 'RB' || 'SW' => 1,
    'LWB' || 'RWB' || 'WB' => 1.5,
    'DM' || 'CDM' => 2,
    'M' || 'CM' || 'LM' || 'RM' => 3,
    'AM' || 'CAM' || 'LAM' || 'RAM' => 4,
    'LW' || 'RW' || 'W' => 4.5,
    'F' || 'CF' || 'ST' || 'S' || 'LF' || 'RF' => 5,
    _ => 3,
  };
}

// Left of the player's own side is negative: LB and LM wide, CD-L inside.
double _lateral(String? position) {
  final parts = (position ?? '').toUpperCase().split('-');
  final base = parts.first;
  if (base.length > 1 && base.startsWith('L')) return -2;
  if (base.length > 1 && base.startsWith('R')) return 2;
  if (parts.length > 1 && parts[1] == 'L') return -1;
  if (parts.length > 1 && parts[1] == 'R') return 1;
  return 0;
}

/// The formation's lines, keeper first, each from the side's left to right.
/// Empty when the formation and the starters don't add up to eleven.
List<List<Player>> pitchRows(Lineup l) {
  final shape = [for (final n in (l.formation ?? '').split('-')) int.tryParse(n.trim()) ?? 0];
  final xi = l.starters;
  if (xi.length != 11 || shape.contains(0) || shape.fold(0, (a, b) => a + b) != 10) return const [];
  final keeper = xi.where((p) => _depth(p.position) == 0).firstOrNull ?? xi.where((p) => p.place == 1).firstOrNull ?? xi.first;
  final rest = [...xi.where((p) => p != keeper)]
    ..sort((a, b) {
      final d = _depth(a.position).compareTo(_depth(b.position));
      return d != 0 ? d : (a.place ?? 99).compareTo(b.place ?? 99);
    });
  final rows = <List<Player>>[
    [keeper],
  ];
  var at = 0;
  for (final n in shape) {
    rows.add(rest.sublist(at, at + n)..sort((a, b) => _lateral(a.position).compareTo(_lateral(b.position))));
    at += n;
  }
  return rows;
}

/// The feed's photo of a player, at the size it is shown.
// Cropped, because headshots are wider than tall and would leave bars in the circle.
String? playerPhoto(String? id) => id == null ? null : '${sizedLogo('https://a.espncdn.com/i/headshots/soccer/players/full/$id.png', 140)}&scale=crop';

String _short(String name) {
  final words = name.trim().split(RegExp(r'\s+'));
  return words.length > 1 ? words.sublist(1).join(' ') : name;
}

/// Whether both sides can be drawn on the pitch.
bool canPitch(List<Lineup> lineups) => lineups.length == 2 && lineups.every((l) => pitchRows(l).isNotEmpty);

class PitchView extends StatelessWidget {
  const PitchView(this.lineups, {super.key, this.homeLeft = false, this.logos = const {}});
  final List<Lineup> lineups;
  final bool homeLeft;

  /// Each side's crest, by `home` and `away`.
  final Map<String, String?> logos;

  static const _chipW = 96.0;

  // The crest at the outer edge, then the name and the formation, on each side's own half.
  Widget _head(Lineup l, {required bool left}) {
    final words = [
      TeamCrest(logos[l.side], l.team, size: 28),
      const SizedBox(width: 10),
      Flexible(child: Text(l.team, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w600))),
      const SizedBox(width: 10),
      Text(l.formation ?? '', style: ts(14, w: FontWeight.w500, c: Ink0.dim)),
    ];
    return Row(mainAxisSize: MainAxisSize.min, children: left ? words : words.reversed.toList());
  }

  @override
  Widget build(BuildContext context) {
    final away = lineups.where((l) => l.side == (homeLeft ? 'home' : 'away')).firstOrNull;
    final home = lineups.where((l) => l.side == (homeLeft ? 'away' : 'home')).firstOrNull;
    if (away == null || home == null) return const SizedBox.shrink();
    // From here, away is the side on the left and home the one on the right.
    final awayRows = pitchRows(away);
    final homeRows = pitchRows(home);
    if (awayRows.isEmpty || homeRows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Card0(
        pad: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                // Each half's team at its own outer edge.
                Expanded(child: Align(alignment: Alignment.centerLeft, child: _head(away, left: true))),
                const SizedBox(width: 16),
                Expanded(child: Align(alignment: Alignment.centerRight, child: _head(home, left: false))),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (_, box) {
                final w = box.maxWidth;
                final h = (w * 0.6).clamp(380.0, 640.0);
                return ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: w,
                    height: h,
                    child: Stack(
                      children: [
                        Positioned.fill(child: CustomPaint(painter: _Lines())),
                        ..._side(awayRows, w, h, attacksRight: true, team: away.team),
                        ..._side(homeRows, w, h, attacksRight: false, team: home.team),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // A side attacking right has its left at the top; attacking left, at the bottom.
  List<Widget> _side(List<List<Player>> rows, double w, double h, {required bool attacksRight, required String team}) {
    final out = <Widget>[];
    final lines = rows.length - 1;
    for (final (r, row) in rows.indexed) {
      final from = r == 0 ? 0.06 : 0.15 + (0.43 - 0.15) * (lines <= 1 ? 0 : (r - 1) / (lines - 1));
      final x = attacksRight ? w * from : w * (1 - from);
      for (final (j, p) in row.indexed) {
        final down = h * (j + 1) / (row.length + 1);
        final y = attacksRight ? down : h - down;
        out.add(Positioned(left: x - _chipW / 2, top: y - 44, width: _chipW, child: _Chip(p, team)));
      }
    }
    return out;
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.p, this.team);
  final Player p;
  final String team;

  @override
  Widget build(BuildContext context) {
    final number = Center(child: Text(p.jersey ?? '', style: ts(15, w: FontWeight.w600, c: Ink0.dim)));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(height: 15, child: p.off == null ? null : Text(p.off!, style: ts(11.5, w: FontWeight.w600, c: Ink0.text))),
        SizedBox(
          width: 64,
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Ink0.raised),
                clipBehavior: Clip.antiAlias,
                // ESPN's photo, else one from API-Football when the owner added a key.
                child: Art(playerPhoto(p.id), cache: 140, fit: BoxFit.cover, fallback: number, failed: _OtherPhoto(team, p, number)),
              ),
              if (p.off != null)
                Positioned(
                  left: 0,
                  top: 2,
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: Ink0.live),
                    child: const Icon(Icons.arrow_back_rounded, size: 11, color: Colors.white),
                  ),
                ),
              if (p.red || p.yellow)
                Positioned(
                  left: 2,
                  bottom: 2,
                  child: Container(
                    width: 9,
                    height: 13,
                    decoration: BoxDecoration(color: p.red ? Ink0.live : const Color(0xFFFFD60A), borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              if (p.goals > 0)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.sports_soccer_rounded, size: 15, color: Ink0.text),
                      if (p.goals > 1) Text('${p.goals}', style: ts(11, w: FontWeight.w600)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(
            children: [
              if (p.jersey != null) TextSpan(text: '${p.jersey} ', style: ts(12.5, c: Ink0.faint)),
              TextSpan(text: _short(p.name), style: ts(12.5, w: FontWeight.w600)),
            ],
          ),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _Lines extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final line = Paint()
      ..color = const Color(0x1FFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0x0DFFFFFF));
    c.drawRect((Offset.zero & s).deflate(1), line);
    c.drawLine(Offset(s.width / 2, 0), Offset(s.width / 2, s.height), line);
    c.drawCircle(s.center(Offset.zero), s.height * 0.14, line);
    for (final left in [true, false]) {
      final box = Rect.fromCenter(center: Offset(left ? s.width * 0.065 : s.width * 0.935, s.height / 2), width: s.width * 0.13, height: s.height * 0.56);
      final small = Rect.fromCenter(center: Offset(left ? s.width * 0.025 : s.width * 0.975, s.height / 2), width: s.width * 0.05, height: s.height * 0.26);
      c.drawRect(box, line);
      c.drawRect(small, line);
    }
  }

  @override
  bool shouldRepaint(_Lines old) => false;
}

/// A player's photo from API-Football, for one ESPN has none of. Shows the
/// shirt number until it comes, and for good when there is none.
class _OtherPhoto extends StatefulWidget {
  const _OtherPhoto(this.team, this.p, this.number);
  final String team;
  final Player p;
  final Widget number;
  @override
  State<_OtherPhoto> createState() => _OtherPhotoState();
}

class _OtherPhotoState extends State<_OtherPhoto> {
  late final Future<String?> _photo = context.storeOnce.extraPhoto(widget.team, widget.p.name, widget.p.jersey);

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _photo,
    builder: (_, got) => Art(got.data, cache: 140, fit: BoxFit.cover, fallback: widget.number),
  );
}

/// The substitutes under the pitch, each side under its own half: who came
/// on, with the minute, first, then those who stayed on the bench.
class BenchPart extends StatelessWidget {
  const BenchPart(this.lineups, {super.key, this.homeLeft = false});
  final List<Lineup> lineups;
  final bool homeLeft;

  Widget _player(Player p, {required bool left}) {
    final photo = Container(
      width: 30,
      height: 30,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: Ink0.raised),
      clipBehavior: Clip.antiAlias,
      child: Art(playerPhoto(p.id), cache: 90, fit: BoxFit.cover, fallback: Center(child: Text(p.jersey ?? '', style: ts(11.5, w: FontWeight.w600, c: Ink0.dim)))),
    );
    final words = [
      photo,
      const SizedBox(width: 10),
      Flexible(
        child: Text(
          [?p.jersey, p.name].join('  '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: left ? TextAlign.left : TextAlign.right,
          style: ts(14, c: p.on == null ? Ink0.dim : Ink0.text),
        ),
      ),
      if (p.on != null) ...[
        const SizedBox(width: 8),
        const Icon(Icons.arrow_forward_rounded, size: 13, color: Ink0.good),
        const SizedBox(width: 2),
        Text(p.on!, style: ts(12.5, w: FontWeight.w600, c: Ink0.good)),
      ],
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(mainAxisAlignment: left ? MainAxisAlignment.start : MainAxisAlignment.end, children: left ? words : words.reversed.toList()),
    );
  }

  Widget _side(Lineup? l, {required bool left}) {
    if (l == null || l.bench.isEmpty) return const SizedBox.shrink();
    final came = [for (final p in l.bench) if (p.on != null) p];
    final stayed = [for (final p in l.bench) if (p.on == null) p];
    return Column(crossAxisAlignment: left ? CrossAxisAlignment.start : CrossAxisAlignment.end, children: [for (final p in [...came, ...stayed]) _player(p, left: left)]);
  }

  @override
  Widget build(BuildContext context) {
    final left = lineups.where((l) => l.side == (homeLeft ? 'home' : 'away')).firstOrNull;
    final right = lineups.where((l) => l.side == (homeLeft ? 'away' : 'home')).firstOrNull;
    if ((left?.bench.isEmpty ?? true) && (right?.bench.isEmpty ?? true)) return const SizedBox.shrink();
    return Card0(
      pad: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: Text('Substitutes', style: ts(15, w: FontWeight.w600))),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _side(left, left: true)),
              const SizedBox(width: 24),
              Expanded(child: _side(right, left: false)),
            ],
          ),
        ],
      ),
    );
  }
}
