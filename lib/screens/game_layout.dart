import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/db.dart';
import '../ui/art.dart';
import '../ui/back_key.dart';
import '../ui/look.dart';
import 'sports_board.dart' show BoardCard;
import 'sports_fold.dart' show leagueBadge;

/// A game on, on a PC, laid out as on Lumen's TV (the owner, 2026-12-05): the other games in a strip at the
/// top; the preview with the score beside it, and the match's tabs under them, on the left; the channels and
/// the addons' events down the right. Only the parts under the preview scroll, so it stays in sight.
Widget gameTvLayout({
  required VoidCallback onBack,
  required List<Row0> strip,
  bool hideScores = false,
  required Widget picture,
  required Widget board,
  required bool beside,
  required Widget centre,
  required Widget feeds,
  ScrollController? scroll,
}) => Padding(
  padding: const EdgeInsets.fromLTRB(28, 4, 28, 0),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          BackKey(onTap: onBack),
          const SizedBox(width: 14),
          Expanded(child: SizedBox(height: 92, child: _Strip(strip, hideScores))),
        ],
      ),
      const SizedBox(height: 12),
      Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 13,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // the score beside the preview where there's room, over it where there isn't
                  if (beside)
                    IntrinsicHeight(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [picture, const SizedBox(width: 18), Expanded(child: Align(alignment: Alignment.topCenter, child: board))]),
                    )
                  else ...[board, const SizedBox(height: 12), picture],
                  const SizedBox(height: 14),
                  Expanded(child: SingleChildScrollView(padding: const EdgeInsets.only(bottom: 36), child: centre)),
                ],
              ),
            ),
            const SizedBox(width: 22),
            Expanded(flex: 7, child: SingleChildScrollView(controller: scroll, padding: const EdgeInsets.only(bottom: 36), child: feeds)),
          ],
        ),
      ),
    ],
  ),
);

/// The other games, side by side: competition and minute, both sides' crests, short names and score. A click
/// opens one in this page's place.
class _Strip extends StatelessWidget {
  const _Strip(this.games, this.hide);
  final List<Row0> games;

  /// Scores hidden (Settings): the strip shows who plays, not how it stands.
  final bool hide;

  @override
  // pulled sideways with the mouse as well as the wheel (the owner, 2026-12-05)
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {PointerDeviceKind.mouse, PointerDeviceKind.touch, PointerDeviceKind.trackpad}),
    child: ListView.separated(
    scrollDirection: Axis.horizontal,
    itemCount: games.length,
    separatorBuilder: (_, _) => const SizedBox(width: 10),
    itemBuilder: (_, i) {
      final g = games[i];
      final live = g['state'] == 'in';
      final team = g['kind'] != 'field' && g['home'] != null;
      final scores = !hide && g['state'] != 'pre' && g['home_score'] != null;
      String short(String side) => '${g['${side}_short'] ?? g[side] ?? ''}';
      return Card0(
        onTap: () => context.pushReplacement('/game/${Uri.encodeComponent('${g['id']}')}'),
        radius: 12,
        color: BoardCard.navy,
        pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: SizedBox(
          width: 250,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ?leagueBadge('${g['league'] ?? ''}', size: 24),
                  const SizedBox(width: 5),
                  Expanded(child: Text('${g['league'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, w: FontWeight.w600, c: Ink0.dim))),
                  Text(live ? '● ${g['clock'] ?? ''}' : BoardCard.when(g), style: ts(12.5, w: FontWeight.w800, c: live ? Ink0.live : Ink0.dim)),
                ],
              ),
              const SizedBox(height: 8),
              if (!team)
                Text('${g['event'] ?? g['league'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w800))
              else
                Row(
                  children: [
                    TeamCrest(g['home_logo'] as String?, '${g['home']}', short: g['home_short'] as String?, size: 30),
                    Expanded(
                      child: Text(
                        '${short('home')}  ${scores ? '${g['home_score']}–${g['away_score']}' : 'v'}  ${short('away')}',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(17, w: FontWeight.w900),
                      ),
                    ),
                    TeamCrest(g['away_logo'] as String?, '${g['away']}', short: g['away_short'] as String?, size: 30),
                  ],
                ),
            ],
          ),
        ),
      );
    },
  ),
  );
}

/// A short row of games under a title, the strip's small cards (the owner, 2026-12-06: "Coming up for these
/// teams" was too big).
Widget gameStripRow(String title, List<Row0> games, {bool hideScores = false}) => games.isEmpty
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: ts(15, w: FontWeight.w800)),
            const SizedBox(height: 10),
            SizedBox(height: 92, child: _Strip(games, hideScores)),
          ],
        ),
      );
