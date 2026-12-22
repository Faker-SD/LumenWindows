import '../brain/lumen_picks.dart' show lumenLeague;
import '../brain/teams.dart' show leagueList, sports;
import '../store.dart';
import 'sports_data.dart';
import 'sports_layout_data.dart';

// Sports the same on the PC, the phone and the TV (the owner, 2026-12-22: a sport or a competition taken off on one
// is off on all, and they come in the same order). The phone and the TV keep the competitions off as "sports_hidden"
// and their order as "league_order", both by their own names for them.

String _ours(String theirs) {
  for (final l in leagueList) {
    if (lumenLeague(l.name) == theirs) return l.name;
  }
  return theirs;
}

extension SportsShare on Store {
  /// The competitions off here, by the phone's names: those taken off alone, and every one of a sport taken off.
  Set<String> get sharedHidden {
    final off = hiddenSports.toSet();
    return {
      for (final n in hiddenLeagues) lumenLeague(n),
      for (final l in leagueList)
        if (off.contains(l.sport)) lumenLeague(l.name),
    };
  }

  /// [theirs] (the phone's names) as what is off here: a sport with every competition off is off as a sport.
  void takeHidden(Iterable<String> theirs) {
    final names = {for (final n in theirs) _ours(n)};
    final whole = [
      for (final sp in sports)
        if (leagueList.any((l) => l.sport == sp) && leagueList.where((l) => l.sport == sp).every((l) => names.contains(l.name))) sp,
    ];
    final alone = [
      for (final n in names)
        if (!whole.contains(leagueList.where((l) => l.name == n).firstOrNull?.sport)) n,
    ];
    setPref(hiddenSportsPref, whole.join('\n'));
    setPref(hiddenLeaguesPref, alone.join('\n'));
  }

  /// What was moved here: the sports' order and each sport's competitions, as text to see a change by.
  String get ownSportsOrder => [
    pref(sportTabOrderPref) ?? '',
    for (final r in db.select("SELECT name, value FROM pref WHERE name LIKE 'sports.league_order.%' ORDER BY name")) '${r['name']}=${r['value']}',
  ].join('|');

  /// Every competition in this PC's order, sport by sport, by the phone's names.
  List<String> get sharedOrder => [
    for (final sp in orderedLike([...sports], sportTabOrder))
      for (final n in leagueOrder(sp, [for (final l in leagueList) if (l.sport == sp) l.name])) lumenLeague(n),
  ];

  /// Forgets the order moved here, so the account's (the phone's or the TV's) shows.
  void dropOwnSportsOrder() {
    db.execute("DELETE FROM pref WHERE name LIKE 'sports.league_order.%'");
    setPref(sportTabOrderPref, '');
  }
}
