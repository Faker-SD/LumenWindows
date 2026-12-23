import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/db.dart';
import '../ui/look.dart';
import 'sports_board.dart' show BoardCard, MiniBoardCard;
import 'popout.dart' show leavePage;
import 'sports_fold.dart' show leagueBadge;

/// A game on, on a PC, laid out as on Lumen's TV (the owner, 2026-12-05): the other games in a strip at the
/// top; the preview with the score beside it, and the match's tabs under them, on the left; the channels and
/// the addons' events down the right. Only the parts under the preview scroll, so it stays in sight.
Widget gameTvLayout({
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
      // a small Back over the games at the top (the owner, 2026-12-22: here, inside the game); Esc and the
      // mouse's back button go back too
      const Align(alignment: Alignment.centerLeft, child: GameBack()),
      SizedBox(height: 92, child: _Strip(strip, hideScores)),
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
            // a game or a match: the board's card, small; a race or a golf week as before
      if (team) {
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => context.pushReplacement('/game/${Uri.encodeComponent('${g['id']}')}'),
            child: Center(child: MiniBoardCard(g, hide: hide)),
          ),
        );
      }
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
              Text('${g['event'] ?? g['league'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w800)),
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

/// A small Back above the score (the owner, 2026-12-22: the big key was taken off, a small one wanted again).
class GameBack extends StatelessWidget {
  const GameBack({super.key, this.home = '/sports'});

  /// Where Back goes when there's nothing to go back to.
  final String home;

  @override
  // on the big-screen layout too: the owner's PC uses it (2026-12-22: no Back over the scoreboard there)
  Widget build(BuildContext context) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Ink0.dim, padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 28), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            onPressed: () => leavePage(() => context.canPop() ? context.pop() : context.go(home)),
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: Text('Back', style: ts(13, w: FontWeight.w600)),
          ),
        );
}
