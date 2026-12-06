import 'package:flutter/material.dart';

import '../core/brain/league_table.dart';
import '../core/data/sports_data.dart';
import '../core/data/table_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import 'game_card.dart' show openGame;
import 'sports_board_card.dart' show BoardCard;

/// Each side's next game, both of them (the owner, 2026-12-06: only Arsenal's showed for Tottenham v Arsenal):
/// from the schedule on this device when it's there, with its day and time, else the opponent the competition's
/// table names as next.
class NextGames extends StatefulWidget {
  const NextGames(this.g, {super.key});
  final Row0 g;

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

  Widget? _side(BuildContext context, String team, String? logo, List<Row0> games) {
    final game = games.where((x) => x['home'] == team || x['away'] == team).firstOrNull;
    final line = _table?.expand((gr) => gr.lines).where((l) => l.team == team).firstOrNull;
    if (game == null && line?.next == null) return null;
    final home = game == null || game['home'] == team;
    final opp = game == null ? line!.next! : '${home ? game['away'] : game['home']}';
    final oppLogo = game == null ? line!.nextLogo : (home ? game['away_logo'] : game['home_logo']) as String?;
    final when = game == null ? 'Next' : BoardCard.when(game);
    final where = game == null ? '' : '${game['league'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card0(
        onTap: game == null ? null : () => openGame(context, '${game['id']}'),
        pad: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            TeamCrest(logo, team, size: 34),
            const SizedBox(width: 12),
            Expanded(
              flex: 4,
              child: Text(team, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w700)),
            ),
            Text(home ? 'vs' : 'at', style: ts(13, c: Ink0.dim)),
            const SizedBox(width: 12),
            TeamCrest(oppLogo, opp, size: 34),
            const SizedBox(width: 12),
            Expanded(
              flex: 4,
              child: Text(opp, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w700)),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(when, style: ts(13.5, w: FontWeight.w700)),
                if (where.isNotEmpty) Text(where, style: ts(12, c: Ink0.dim)),
              ],
            ),
          ],
        ),
      ),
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
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Next games', style: ts(16, w: FontWeight.w800)),
          const SizedBox(height: 10),
          ...rows,
        ],
      ),
    );
  }
}
