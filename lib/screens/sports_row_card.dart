import 'package:flutter/material.dart';

import '../core/data/sports_data.dart' show sidesInOrder;
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/team_split.dart';
import 'game_card.dart' show openGame, sportIcon;
import 'sports_board_card.dart' show BoardCard;
import 'sports_fold.dart' show leagueBadge;

Color get _orange => accentNow;

/// The board's Card look is 'rows' (the owner, 2026-12-08): every scoreboard in the app, the game's page, the
/// games beside it and Home's, then takes this card's look.
bool rowLook(BuildContext context) => context.store.pref('sports.board_card') == 'rows';

/// [g] as a [RowCard] when the look is 'rows' and it's two sides' game, else null for the card's own look.
/// [tap] opens the game, for a card that has no button.
Widget? rowLookCard(BuildContext context, Row0 g, {double scale = 1, bool hide = false, bool tap = false, Map<String, String> colors = const {}, Map<String, String> records = const {}}) {
  final kind = g['kind'];
  if ((kind != null && kind != 'team') || g['home'] == null || g['away'] == null || !rowLook(context)) return null;
  final card = RowCard(g, scale: scale, button: false, hide: hide, colors: colors, records: records);
  if (!tap) return card;
  return MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(onTap: () => openGame(context, '${g['id']}'), child: card));
}

/// A game as the phone's Featured look lists it (the owner, 2026-12-08, chosen on the board): dark, a thin strip
/// in each side's colour at the left; each side a line with its crest, name, record and score; on the right the
/// time or the minute, the competition's badge and name, and Open, Watch or Details.
class RowCard extends StatelessWidget {
  const RowCard(this.g, {super.key, this.on = false, this.colors = const {}, this.records = const {}, this.scale = 1, this.button = true, this.hide = false, this.onReveal, this.extra});
  final Row0 g;
  final bool on;
  final Map<String, String> colors;
  final Map<String, String> records;

  /// 1 on the board; larger at the top of a game's page, smaller beside it and on Home.
  final double scale;

  /// Open, Watch or Details at the right; left out where the card itself opens the game, or is its page.
  final bool button;

  /// Scores hidden (Settings), with Show score when [onReveal] is set.
  final bool hide;
  final VoidCallback? onReveal;

  /// Beside a side's name, such as Follow on the game's page.
  final Widget Function(String side)? extra;

  /// Under this a card with a button gives its room to the names: they read "Ast…" and "Fulh…" (2026-12-26).
  static const _tight = 400.0;

  @override
  Widget build(BuildContext context) => button ? LayoutBuilder(builder: (c, box) => _card(c, box.maxWidth < _tight)) : _card(context, false);

  Widget _card(BuildContext context, bool tight) {
    final live = g['state'] == 'in', post = g['state'] == 'post';
    final scores = !hide && g['state'] != 'pre' && g['home_score'] != null;
    final k = scale;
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
        height: 62 * k,
        child: Row(children: [
          TeamCrest(g['${side}_logo'] as String?, name, short: g['${side}_short'] as String?, size: tight ? 32 : 40 * k),
          SizedBox(width: tight ? 10 : 14 * k),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(tight ? 15.5 : 18 * k, w: FontWeight.w800))),
                if (extra != null) ...[const SizedBox(width: 10), extra!(side)],
              ]),
              if (rec.isNotEmpty && k >= 0.9) Text(rec, style: ts(13 * k, c: Ink0.dim)),
            ]),
          ),
          if (scores) Text('${g['${side}_score'] ?? ''}', style: ts(tight ? 22 : 28 * k, w: FontWeight.w800)),
          SizedBox(width: tight ? 8 : 16 * k),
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
        borderRadius: BorderRadius.circular(k < 0.9 ? 14 : 18),
        border: Border.all(color: on ? _orange : const Color(0x1FFFFFFF), width: on ? 2 : 1),
      ),
      child: Stack(alignment: AlignmentDirectional.centerStart, children: [
        // each side's colour in a strip down the left, as on the phone (the owner, 2026-12-08)
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: k < 0.9 ? 5 : 7,
          // Containers: a ColoredBox with nothing in it takes no width, so the strip never showed (the owner, 2026-12-08)
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: Container(color: tint(a))), Expanded(child: Container(color: tint(b)))]),
        ),
        IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: tight ? 16 : 22 * k),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 10 * k),
              child: Column(mainAxisSize: MainAxisSize.min, children: [line(a), line(b)]),
            ),
          ),
          Container(width: 1, margin: const EdgeInsets.symmetric(vertical: 14), color: const Color(0x1FFFFFFF)),
          SizedBox(
            width: button ? (tight ? 118 : 210) : (k < 0.9 ? 96 : 150 * k),
            child: Padding(
              padding: tight ? const EdgeInsets.all(8) : EdgeInsets.fromLTRB(12 * k, 12 * k, 12 * k, 12 * k),
              child: button ? _right(context, live, post, league, tight) : _side(live, post, league, k),
            ),
          ),
        ]),
        ),
      ]),
    );
  }

  /// Without a button: the time or the minute over the competition's badge, as on the phone's game page.
  Widget _side(bool live, bool post, String league, double k) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        ?leagueBadge(league, size: 48 * k, orIcon: sportIcon('${g['sport'] ?? ''}')),
        SizedBox(height: 8 * k),
        if (hide && g['state'] != 'pre' && onReveal != null)
          TextButton(onPressed: onReveal, child: Text('Show score', style: ts(13 * k, w: FontWeight.w700)))
        else
          Text(
            live ? '${g['clock'] ?? ''}' : post ? (hide ? 'Final' : '${g['clock'] ?? 'FT'}') : BoardCard.when(g),
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: ts(16 * k, w: FontWeight.w800, c: live ? Ink0.live : Colors.white),
          ),
      ]);

  Widget _right(BuildContext context, bool live, bool post, String league, bool tight) => Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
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
          ?leagueBadge(league, size: tight ? 36 : 44),
          if (!tight) const SizedBox(width: 8),
          if (!tight || leagueBadge(league) == null) Flexible(child: Text(league, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w600, c: Ink0.dim))),
        ]),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0x40FFFFFF)),
            minimumSize: tight ? const Size(102, 40) : const Size(178, 44),
            padding: tight ? const EdgeInsets.symmetric(horizontal: 8) : null,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: () => openGame(context, '${g['id']}'),
          icon: Icon(post ? Icons.bar_chart_rounded : Icons.play_arrow_rounded, size: 20),
          label: Text(live ? 'Watch' : post ? 'Details' : 'Open', style: ts(15, w: FontWeight.w700)),
        ),
      ]);
}
