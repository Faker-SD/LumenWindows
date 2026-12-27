import '../brain/lumen_picks.dart' show LumenPicks;
import '../brain/score_order.dart';
import '../brain/teams.dart' show League, leagueList, sports;
import '../db.dart' show Row0, nowS;
import '../store.dart';
import 'sports_data.dart';

/// The Sports page's sections in their default order. Each sport's shelf is
/// on All only; the others show wherever they have games.
const sportsSections = {
  'teams': 'Your teams',
  'live': 'Live now',
  'shelves': 'Each sport',
  'later': 'Today',
  'soon': 'Coming up',
};

/// What each section holds, for Customize.
const sportsNotes = {
  'teams': 'Games for the teams and players you follow.',
  'live': 'Everything on now.',
  'shelves': 'On All, a row for each sport with anything on.',
  'later': "Today's games, with results in their competition.",
  'soon': 'The next few days.',
};

const _layoutPref = 'sports.sections';
const allOrderPref = 'sports.all_order';
const leagueOrderPref = 'sports.league_order.';
const foldedPref = 'sports.folded';
const sportTabOrderPref = 'sports.tab_order';

/// [defaults] in the order the user dragged them into on All. Anything not in
/// [saved], such as a sport with its first games, goes after its usual neighbour.
List<String> orderedLike(List<String> defaults, List<String> saved) {
  final out = <String>[];
  for (final k in saved) {
    if (defaults.contains(k) && !out.contains(k)) out.add(k);
  }
  for (var i = 0; i < defaults.length; i++) {
    if (out.contains(defaults[i])) continue;
    // After its usual neighbour, or after everything saved when it has none.
    var at = out.length;
    for (var j = i - 1; j >= 0; j--) {
      final p = out.indexOf(defaults[j]);
      if (p >= 0) {
        at = p + 1;
        break;
      }
    }
    out.insert(at, defaults[i]);
  }
  return out;
}

/// The scheduled sports in the order their rows come on All before any is
/// moved: favorites first, then the usual order.
List<String> sportsInOrder(List<String> liked) => [...liked.where(sports.contains), ...sports.where((x) => !liked.contains(x))];

/// All's sections and sport rows, in order. [shown] is Customize's order, with
/// 'shelves' standing for the sport rows. [saved] is what was last moved: a
/// drag on a desktop keeps the whole order, and a remote moves sport rows only,
/// among themselves, from Customize.
List<String> allSections(List<String> shown, List<String> sportsOrder, List<String> saved) {
  final rows = orderedLike([for (final x in sportsOrder) 'sport:$x'], [for (final k in saved) if (k.startsWith('sport:')) k]);
  final defaults = [for (final id in shown) if (id == 'shelves') ...rows else id];
  return saved.every((k) => k.startsWith('sport:')) ? defaults : orderedLike(defaults, saved);
}

class SportsSection {
  SportsSection(this.id, this.on);
  final String id;
  bool on;
  String get label => sportsSections[id]!;
}

extension SportsLayout on Store {
  List<SportsSection> sportsLayout() {
    final out = <SportsSection>[];
    final seen = <String>{};
    for (final part in (pref(_layoutPref) ?? '').split(',')) {
      final off = part.startsWith('-');
      final id = off ? part.substring(1) : part;
      if (sportsSections.containsKey(id) && seen.add(id)) out.add(SportsSection(id, !off));
    }
    // A section added in a later version appears even in a saved layout.
    for (final id in sportsSections.keys) {
      if (seen.add(id)) out.add(SportsSection(id, true));
    }
    return out;
  }

  /// The sections to show, in order.
  List<String> get sportsShown => [for (final s in sportsLayout()) if (s.on) s.id];

  /// The sports bar's order, as the person dragged it (2026-11-17). Empty
  /// until then, which leaves favorites first and the usual order.
  /// Until then, the account's order: what was set on the phone or the TV, which
  /// signing out here and in again keeps (the owner, 2026-12-22).
  List<String> get sportTabOrder {
    final mine = _lines(pref(sportTabOrderPref));
    return mine.isNotEmpty ? mine : LumenPicks.read(db).sportOrder;
  }
  void setSportTabOrder(List<String> sports) => setPref(sportTabOrderPref, sports.join('\n'));

  void saveSportsLayout(List<SportsSection> list) => setPref(_layoutPref, list.map((s) => s.on ? s.id : '-${s.id}').join(','));

  void resetSportsLayout() {
    db.execute("DELETE FROM pref WHERE name LIKE 'sports.league_order.%'");
    setPref(_layoutPref, '');
    setPref(allOrderPref, '');
    setPref(foldedPref, '');
    setPref(sportTabOrderPref, '');
  }

  /// Sections and leagues on Sports folded down to their title.
  Set<String> get folded => _lines(pref(foldedPref)).toSet();

  void toggleFold(String key) {
    final list = _lines(pref(foldedPref));
    if (!list.remove(key)) list.add(key);
    setPref(foldedPref, list.join('\n'));
  }

  /// The order of a sport's league titles, such as Premier League over La
  /// Liga, as last dragged. [usual] is the order before any drag.
  /// Never dragged here, the account's order from the phone or the TV.
  List<String> leagueOrder(String sport, List<String> usual) {
    final mine = _lines(pref('$leagueOrderPref$sport'));
    return orderedLike(usual, mine.isNotEmpty ? mine : LumenPicks.read(db).leagues);
  }
  void saveLeagueOrder(String sport, List<String> keys) => setPref('$leagueOrderPref$sport', keys.join('\n'));
  void resetLeagueOrder(String sport) => setPref('$leagueOrderPref$sport', '');

  /// [asked] in the order to ask for their scores on [day], and how many answers to wait for before showing them: those
  /// with a game on, four at least.
  (List<League>, int) scoreTurns(List<League> asked, DateTime day) {
    final from = DateTime(day.year, day.month, day.day).millisecondsSinceEpoch ~/ 1000, now = nowS();
    final live = <String>{}, playing = <String>{};
    for (final r in sql("SELECT league, max(state = 'in' OR (state = 'pre' AND start_at <= ?)) AS live FROM game WHERE start_at >= ? AND start_at < ? GROUP BY league", [now, from - 6 * 3600, from + 86400])) {
      (r['live'] == 1 ? live : playing).add('${r['league']}');
    }
    final mine = [
      for (final sp in orderedLike([...sports], sportTabOrder)) ...leagueOrder(sp, [for (final l in leagueList) if (l.sport == sp) l.name]),
    ];
    final on = asked.where((l) => live.contains(l.name)).length;
    return (scoreOrder(asked, live: live, playing: playing, mine: mine), on < 4 ? 4 : on);
  }

  /// The order of All's sections and sport rows, as last dragged.
  List<String> get allOrder => _lines(pref(allOrderPref));
  void saveAllOrder(List<String> keys) => setPref(allOrderPref, keys.join('\n'));
}

List<String> _lines(String? text) => [for (final x in (text ?? '').split('\n')) if (x.isNotEmpty) x];

/// Everything the Sports page reads from settings, read once each time the
/// store changes rather than once per title, tab or card. Each read is a query.
class SportsPrefs {
  SportsPrefs(Store s)
    : hiddenSports = s.hiddenSports.toSet(),
      hiddenLeagues = s.hiddenLeagues.toSet(),
      liked = s.favoriteSports,
      shown = s.sportsShown,
      allOrder = s.allOrder,
      folded = s.folded,
      followed = s.followed,
      hideScores = s.hideScores,
      _store = s;
  final Set<String> hiddenSports;
  final Set<String> hiddenLeagues;
  final List<String> liked;
  final List<String> shown;
  final List<String> allOrder;
  final Set<String> folded;
  final Set<String> followed;
  final bool hideScores;
  final Store _store;
  final _leagueOrders = <String, List<String>>{};

  /// [Store.leagueOrder], kept for as long as this reading is.
  List<String> leagueOrder(String sport, List<String> usual) => _leagueOrders['$sport|${usual.join('|')}'] ??= _store.leagueOrder(sport, usual);
}

/// Live now in your order: the sports in the order of their rows on All, then
/// within each sport its leagues in the order you dragged them into. Games
/// otherwise keep their place.
List<Row0> inSportOrder(List<Row0> games, List<String> sportOrder, List<String> Function(String sport, List<String> usual) leagueOrder) {
  String sportOf(Row0 g) => g['sport'] as String? ?? leagueList.where((l) => l.name == g['league']).firstOrNull?.sport ?? '';
  final bySport = <String, List<Row0>>{};
  for (final g in games) {
    (bySport[sportOf(g)] ??= []).add(g);
  }
  final sportsSeen = orderedLike(bySport.keys.toList(), sportOrder);
  return [
    for (final sport in sportsSeen) ...() {
      final list = bySport[sport]!;
      final usual = <String>{for (final g in list) '${g['league']}'}.toList();
      final rank = {for (final (i, l) in leagueOrder(sport, usual).indexed) l: i};
      final at = {for (final (i, g) in list.indexed) g: i};
      return [...list]..sort((a, b) {
        final c = (rank['${a['league']}'] ?? 999).compareTo(rank['${b['league']}'] ?? 999);
        return c != 0 ? c : at[a]!.compareTo(at[b]!);
      });
    }(),
  ];
}
