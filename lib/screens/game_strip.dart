import '../core/data/sports_data.dart';
import '../core/data/sports_layout_data.dart';
import '../core/db.dart';
import '../core/store.dart';
import 'sports_board_edit.dart' show boardSportOrder;
import 'sports_days.dart' show dayOnly;

/// The other games along the top of a game's page, in the owner's order (2026-12-06): this sport's games on now,
/// then this sport's still to come today, then the other sports on now, and last those over today. Within each,
/// his sports, then each one's leagues, then the time, as on the board; his hidden sports and leagues left out.
List<Row0> stripGames(Store s, Row0 g) {
  final p = SportsPrefs(s);
  final b = s.dayBoard(dayOnly(DateTime.now())).without(p.hiddenSports, p.hiddenLeagues);
  final all = [...b.live, ...b.later, ...b.soon, ...b.finished].where((o) => o['id'] != g['id']).toList();
  final sports = boardSportOrder(s);
  final leagueRank = <String, int>{};
  for (final sp in sports) {
    final usual = <String>{for (final o in all) if (o['sport'] == sp) '${o['league'] ?? ''}'}.toList();
    for (final (i, l) in p.leagueOrder(sp, usual).indexed) {
      leagueRank['$sp|$l'] = i;
    }
  }
  int byOrder(Row0 a, Row0 c) {
    final sa = sports.indexOf('${a['sport']}'), sc = sports.indexOf('${c['sport']}');
    if (sa != sc) return (sa < 0 ? 999 : sa) - (sc < 0 ? 999 : sc);
    final la = leagueRank['${a['sport']}|${a['league']}'] ?? 999, lc = leagueRank['${c['sport']}|${c['league']}'] ?? 999;
    if (la != lc) return la - lc;
    return ((a['start_at'] as int?) ?? 0).compareTo((c['start_at'] as int?) ?? 0);
  }

  final sport = g['sport'];
  final seen = <Object?>{};
  List<Row0> part(bool Function(Row0) keep) => [for (final o in all) if (keep(o) && seen.add(o['id'])) o]..sort(byOrder);
  return [
    ...part((o) => o['state'] == 'in' && o['sport'] == sport),
    ...part((o) => o['state'] == 'pre' && o['sport'] == sport),
    ...part((o) => o['state'] == 'in'),
    ...part((o) => o['state'] == 'post'),
  ];
}
