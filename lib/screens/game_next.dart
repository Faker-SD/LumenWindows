import 'package:flutter/material.dart';

import '../core/brain/league_table.dart';
import '../core/data/sports_data.dart';
import '../core/data/table_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import 'game_card.dart' show openGame;
import 'sports_board_card.dart' show BoardCard;
import 'sports_days.dart' show dayLabel;

/// Each side's next game, both of them (the owner, 2026-12-06: only Arsenal's showed for Tottenham v Arsenal):
/// from the schedule on this device when it's there, with its day and time, else the opponent the competition's
/// table names as next.
class NextGames extends StatefulWidget {
  const NextGames(this.g, {super.key, this.top = true});
  final Row0 g;

  /// Space above it, under the match; none in the Stats tab's column.
  final bool top;

  @override
  State<NextGames> createState() => _NextGamesState();
}

class _NextGamesState extends State<NextGames> {
  List<TableGroup>? _table;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_table != null || '${widget.g['league'] ?? ''}'.isEmpty) return;
    leagueStandings('${widget.g['league']}', context.storeOnce.supportDir).then((t) {
      if (mounted && t != null) setState(() => _table = t);
    });
  }

  /// A side's next game as a game card, as on the board (the owner, 2026-12-06): from the schedule when it's
  /// there, else built from what the table says, with "Next" for its time.
  Widget? _side(BuildContext context, String team, String? logo, List<Row0> games) {
    final game = games.where((x) => x['home'] == team || x['away'] == team).firstOrNull;
    final line = _table?.expand((gr) => gr.lines).where((l) => l.team == team).firstOrNull;
    if (game == null && line?.next == null) return null;
    // its day as well as its time: a next game is rarely today
    final Row0 shown = game != null
        ? {...game, 'start_at': 0, 'clock': '${dayLabel(DateTime.fromMillisecondsSinceEpoch(((game['start_at'] as int?) ?? 0) * 1000))}\n${BoardCard.when(game)}'}
        :
        {
          'id': '',
          'kind': 'team',
          'state': 'pre',
          'league': widget.g['league'],
          'home': team,
          'home_logo': logo,
          'away': line!.next,
          'away_logo': line.nextLogo,
          'clock': 'Next',
        };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text("$team's next", maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, w: FontWeight.w600, c: Ink0.dim)),
        ),
        MouseRegion(
          cursor: game == null ? MouseCursor.defer : SystemMouseCursors.click,
          child: GestureDetector(onTap: game == null ? null : () => openGame(context, '${game['id']}'), child: BoardCard(shown, narrow: true)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    if (g['kind'] == 'field' || g['home'] == null) return const SizedBox.shrink();
    final games = context.store.nextFor(g, limit: 12);
    final rows = [
      ?_side(context, '${g['home']}', g['home_logo'] as String?, games),
      ?_side(context, '${g['away']}', g['away_logo'] as String?, games),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: widget.top ? 22 : 0),
      child: LayoutBuilder(
        // side by side where there's room, one over the other in a narrow column
        builder: (_, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Next games', style: ts(16, w: FontWeight.w800)),
            const SizedBox(height: 12),
            if (box.maxWidth >= 760)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, r) in rows.indexed) ...[if (i > 0) const SizedBox(width: 14), Expanded(child: r)],
                  if (rows.length == 1) const Spacer(),
                ],
              )
            else
              for (final (i, r) in rows.indexed) ...[if (i > 0) const SizedBox(height: 12), r],
          ],
        ),
      ),
    );
  }
}
