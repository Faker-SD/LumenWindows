import 'package:flutter/material.dart';

import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';
import 'game_card.dart' show sportIcon;
import 'sports_fold.dart' show leagueBadge;
import 'sports_row_card.dart' show rowLookCard;

const _orange = Color(0xFFFF6A3D);

/// A game as the TV's board shows it: each side in its colour fading across, the crest, the score; on the right
/// the competition's badge and name, LIVE beside the minute and a bar. A race or a golf week: one line.
class BoardCard extends StatelessWidget {
  const BoardCard(this.g, {super.key, this.on = false, this.big = false, this.narrow = false, this.colors = const {}, this.records = const {}, this.scorers = const {}});
  final Row0 g;
  final bool on;
  final bool big;

  /// Two to a row: the same card, a little tighter.
  final bool narrow;

  /// Teams' colours and records by name, when the feed's own rows have none.
  final Map<String, String> colors;

  /// Who scored for each side ('home', 'away'), with the minute, under its name (the owner, 2026-12-06).
  final Map<String, String> scorers;
  final Map<String, String> records;

  static const navy = Color(0xFF161A2E);

  // a white or pale side is taken darker, so its white name still reads (the owner's photos, 2026-12-05)
  static LinearGradient fade(Color c0) {
    final c = c0.computeLuminance() > 0.4 ? Color.lerp(c0, navy, 0.5)! : c0;
    return LinearGradient(colors: [Color.lerp(c, navy, 0.08)!, Color.lerp(c, navy, 0.5)!, Color.lerp(c, navy, 0.88)!]);
  }

  static double pct(Row0 g) {
    final c = '${g['clock'] ?? ''}';
    final m = RegExp(r"^(\d+)'").firstMatch(c);
    if (m != null) return (int.parse(m.group(1)!) / 90).clamp(0.04, 1.0);
    if (c.toUpperCase().contains('HT')) return 0.5;
    final q = RegExp(r'(\d)(st|nd|rd|th)').firstMatch(c);
    return q != null ? (int.parse(q.group(1)!) / 4).clamp(0.1, 1.0) : 0.5;
  }

  static String when(Row0 g) {
    if (g['state'] == 'post') return '${g['clock'] ?? 'Final'}';
    final at = (g['start_at'] as int?) ?? 0;
    if (at == 0) return '${g['clock'] ?? ''}';
    final t = DateTime.fromMillisecondsSinceEpoch(at * 1000);
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h:${'${t.minute}'.padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  Widget _side(String side, String score) {
    final name = '${g[side] ?? ''}';
    final rec = records[name];
    // bigger, about eight to a screen (the owner, 2026-12-05: twelve were too small)
    return Container(
      height: big ? 84 : 76,
      padding: const EdgeInsets.only(left: 14, right: 18),
      decoration: BoxDecoration(gradient: fade(teamColor((g['${side}_color'] as String?) ?? colors[name], name))),
      child: Row(
        children: [
          TeamCrest(g['${side}_logo'] as String?, name, short: g['${side}_short'] as String?, size: big ? 54 : (narrow ? 40 : 48)),
          SizedBox(width: narrow ? 10 : 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(big ? 22 : (narrow ? 17 : 20), w: FontWeight.w800)),
                if (scorers[side] != null)
                  Row(children: [
                    const Icon(Icons.sports_soccer_rounded, size: 12, color: Color(0xDDFFFFFF)),
                    const SizedBox(width: 5),
                    Flexible(child: Text(scorers[side]!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, w: FontWeight.w600, c: const Color(0xDDFFFFFF)))),
                  ])
                else if (rec != null)
                  Text(rec, style: ts(13, w: FontWeight.w600, c: const Color(0xCCFFFFFF))),
              ],
            ),
          ),
          Text(score, style: ts(big ? 36 : (narrow ? 28 : 32), w: FontWeight.w900)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = rowLookCard(context, g, scale: big ? 1.1 : (narrow ? 0.85 : 1), colors: colors, records: records);
    if (row != null) return row;
    final live = g['state'] == 'in';
    final league = '${g['league'] ?? ''}';
    // a race or a golf week: one line; a game or a match (tennis too): two sides
    final field = g['kind'] == 'field' || g['home'] == null;
    final scores = g['state'] != 'pre' && g['home_score'] != null;
    final right = SizedBox(
      width: narrow ? 140 : 176,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ?leagueBadge(league, size: narrow ? 38 : 48, orIcon: sportIcon('${g['sport'] ?? ''}')),
                const SizedBox(width: 8),
                Expanded(child: Text(league, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12, w: FontWeight.w700, c: Ink0.dim))),
              ],
            ),
            const SizedBox(height: 12),
            if (live) ...[
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: Ink0.live, borderRadius: BorderRadius.circular(8)),
                    child: Text('● LIVE', style: ts(11, w: FontWeight.w800)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${g['clock'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w800))),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(value: pct(g), minHeight: 4, backgroundColor: Ink0.line, valueColor: const AlwaysStoppedAnimation(Color(0xFFFF5A6E))),
              ),
            ] else
              Text(when(g), maxLines: 2, style: ts(16, w: FontWeight.w800)),
          ],
        ),
      ),
    );
    final body = field
        ? Container(
            height: big ? 110 : 96,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(gradient: fade(const Color(0xFF3A3F6A))),
            child: Row(
              children: [
                ?leagueBadge(league, size: 56, orIcon: sportIcon('${g['sport'] ?? ''}')),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(league, style: ts(13, w: FontWeight.w700, c: Ink0.dim)),
                      Text('${g['event'] ?? league}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(big ? 22 : 20, w: FontWeight.w800)),
                    ],
                  ),
                ),
              ],
            ),
          )
        : Column(children: [_side('home', scores ? '${g['home_score']}' : ''), _side('away', scores ? '${g['away_score']}' : '')]);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: on ? _orange : const Color(0x59FFFFFF), width: on ? 2.5 : 1),
        ),
        color: navy,
        child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: body), right])),
      ),
    );
  }
}

/// The board's card made small, for the strip of other games over a game's page (the owner, 2026-12-06: "like
/// Getafe–Valencia on the board, only small"): both sides on their colours with crest, name and score, the
/// competition and the minute or time at the right.
class MiniBoardCard extends StatelessWidget {
  const MiniBoardCard(this.g, {super.key, this.hide = false, this.width = 320});
  final Row0 g;

  /// Scores hidden (Settings).
  final bool hide;
  final double width;

  Widget _side(String side, bool scores) => Container(
    height: 38,
    padding: const EdgeInsets.only(left: 8, right: 10),
    decoration: BoxDecoration(gradient: BoardCard.fade(teamColor(g['${side}_color'] as String?, '${g[side] ?? ''}'))),
    child: Row(
      children: [
        TeamCrest(g['${side}_logo'] as String?, '${g[side] ?? ''}', short: g['${side}_short'] as String?, size: 26),
        const SizedBox(width: 8),
        Expanded(child: Text('${g[side] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w800))),
        if (scores) Text('${g['${side}_score'] ?? ''}', style: ts(19, w: FontWeight.w900)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final row = rowLookCard(context, g, scale: 0.7, hide: hide);
    if (row != null) return SizedBox(width: width, child: row);
    final live = g['state'] == 'in';
    final league = '${g['league'] ?? ''}';
    final scores = !hide && g['state'] != 'pre' && g['home_score'] != null;
    return SizedBox(
      width: width,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(color: BoardCard.navy, borderRadius: BorderRadius.circular(14)),
          // the outline drawn over the colours, so it shows all round (the owner, 2026-12-06)
          foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0x8CFFFFFF), width: 1.5)),
          // the sides' colours to the card's top and bottom edges (the owner, 2026-12-06)
          child: IntrinsicHeight(
            child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: [_side('home', scores), _side('away', scores)])),
              SizedBox(
                width: 104,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ?leagueBadge(league, size: 24),
                      const SizedBox(height: 4),
                      Text(
                        live ? '● ${g['clock'] ?? ''}' : BoardCard.when(g),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(15, w: FontWeight.w800, c: live ? Ink0.live : Ink0.dim),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }
}
