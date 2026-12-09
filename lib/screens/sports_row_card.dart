import 'package:flutter/material.dart';

import '../core/data/sports_data.dart' show sidesInOrder;
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';
import 'game_card.dart' show openGame;
import 'sports_board_card.dart' show BoardCard;
import 'sports_fold.dart' show leagueBadge;

const _orange = Color(0xFFFF6A3D);

/// A game as the phone's Featured look lists it (the owner, 2026-12-08, chosen on the board): dark, a thin strip
/// in each side's colour at the left; each side a line with its crest, name, record and score; on the right the
/// time or the minute, the competition's badge and name, and Open, Watch or Details.
class RowCard extends StatelessWidget {
  const RowCard(this.g, {super.key, this.on = false, this.colors = const {}, this.records = const {}});
  final Row0 g;
  final bool on;
  final Map<String, String> colors;
  final Map<String, String> records;

  @override
  Widget build(BuildContext context) {
    final live = g['state'] == 'in', post = g['state'] == 'post';
    final scores = g['state'] != 'pre' && g['home_score'] != null;
    final league = '${g['league'] ?? ''}';
    final (a, b) = sidesInOrder(g);
    Color tint(String side) {
      final name = '${g[side] ?? ''}';
      final c = teamColor((g['${side}_color'] as String?) ?? colors[name], name);
      // a black side lifted, so its strip still shows on the dark card
      return c.computeLuminance() < 0.04 ? Color.lerp(c, Colors.white, 0.4)! : c;
    }

    Widget line(String side) {
      final name = '${g[side] ?? ''}';
      final rec = records[name] ?? '';
      return SizedBox(
        height: 62,
        child: Row(children: [
          TeamCrest(g['${side}_logo'] as String?, name, short: g['${side}_short'] as String?, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(18, w: FontWeight.w800)),
              if (rec.isNotEmpty) Text(rec, style: ts(13, c: Ink0.dim)),
            ]),
          ),
          if (scores) Text('${g['${side}_score'] ?? ''}', style: ts(28, w: FontWeight.w800)),
          const SizedBox(width: 16),
        ]),
      );
    }

    if (g['home'] == null || g['away'] == null) {
      return BoardCard(g, on: on, colors: colors, records: records);
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF14161E),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: on ? _orange : const Color(0x1FFFFFFF), width: on ? 2 : 1),
      ),
      child: Stack(children: [
        // each side's colour in a strip down the left, as on the phone (the owner, 2026-12-08)
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 7,
          child: Column(children: [Expanded(child: ColoredBox(color: tint(a))), Expanded(child: ColoredBox(color: tint(b)))]),
        ),
        IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(width: 22),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(mainAxisSize: MainAxisSize.min, children: [line(a), line(b)]),
            ),
          ),
          Container(width: 1, margin: const EdgeInsets.symmetric(vertical: 14), color: const Color(0x1FFFFFFF)),
          SizedBox(
            width: 210,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Flexible(
                    child: Text(live ? '${g['clock'] ?? ''}' : post ? 'Final' : BoardCard.when(g),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w800)),
                  ),
                  if (live) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: Ink0.live, borderRadius: BorderRadius.circular(8)),
                      child: Text('LIVE', style: ts(11, w: FontWeight.w800)),
                    ),
                  ],
                ]),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  ?leagueBadge(league, size: 44),
                  const SizedBox(width: 8),
                  Flexible(child: Text(league, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w600, c: Ink0.dim))),
                ]),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0x40FFFFFF)),
                    minimumSize: const Size(178, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => openGame(context, '${g['id']}'),
                  icon: Icon(post ? Icons.bar_chart_rounded : Icons.play_arrow_rounded, size: 20),
                  label: Text(live ? 'Watch' : post ? 'Details' : 'Open', style: ts(15, w: FontWeight.w700)),
                ),
              ]),
            ),
          ),
        ]),
        ),
      ]),
    );
  }
}
