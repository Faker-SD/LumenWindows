import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import '../brain/finder.dart';
import '../brain/teams.dart';
import 'my_group_data.dart';
import '../db.dart';
import '../sources/normalize.dart';
import '../store.dart';
import 'channel_data.dart' show listsOffPref;

const scoreDelayPref = 'sports.delay_s';
const liveEveryPref = 'sports.live_every_s';
const autoPreviewPref = 'sports.auto_preview';

/// Settings → Sports: with the lists off, a game opens its first addon at once instead of its page.
const gameAddonAutoPref = 'sports.game_addon_auto';

/// Back from a game opened that way goes straight to where it was pressed, not to its page (the owner, 2026-12-27).
const gameBackSportsPref = 'sports.game_back_sports';
const feedLanguagePref = 'sports.feed_lang';
const homeAreaPref = 'sports.home_area';
const hiddenSportsPref = 'sports.hidden';
const hiddenLeaguesPref = 'sports.hidden_leagues';

/// The extra competitions turned on (teams.dart's extraLeagues), one a line.
const leaguesOnPref = 'sports.leagues_on';

const scoreDelays = {0: 'Off', 30: '30 s', 60: '1 min', 120: '2 min', 300: '5 min'};
const liveEvery = {15: '15 s', 30: '30 s', 60: '1 min', 120: '2 min', 300: '5 min', 600: '10 min', 1800: '30 min'};
const liveEveryUsual = 60;

/// A game this close to its start counts as about to be on, for a preview.
const previewSoonS = 15 * 60;

/// How long a game page waits after it opens before its best feed plays by itself.
const previewDelay = Duration(seconds: 2);

bool liveScoresDue(int lastAt, int now, int everyS) => now - lastAt >= everyS;

/// Things kept back until they are old enough to show, oldest first.
class HeldBack<T> {
  final _rows = <(int, T)>[];
  bool get isEmpty => _rows.isEmpty;
  void add(int at, T value) => _rows.add((at, value));

  /// Takes out what has waited [delayS], in the order it came.
  List<T> release(int now, int delayS) {
    final out = <T>[];
    while (_rows.isNotEmpty && now - _rows.first.$1 >= delayS) {
      out.add(_rows.removeAt(0).$2);
    }
    return out;
  }
}

/// A team that can be followed. [key] is what the `follow` table stores, and
/// matches `Team.key` for teams in the catalog, so corrections line up too.
class TeamRef {
  const TeamRef(this.key, this.name, this.league, {this.short, this.logo});
  final String key;
  final String name;
  final String league;
  final String? short;
  final String? logo;
}

/// The Sports page, sorted into its sections.
class Board {
  Board(this.live, this.later, this.finished, this.soon);
  final List<Row0> live;
  final List<Row0> later;
  final List<Row0> finished;
  final List<Row0> soon;
  Iterable<Row0> get all => [...live, ...later, ...finished, ...soon];

  Board _pick(bool Function(Row0) test) {
    List<Row0> pick(List<Row0> l) => l.where(test).toList();
    return Board(pick(live), pick(later), pick(finished), pick(soon));
  }

  Board only(String league) => _pick((g) => g['league'] == league);
  Board ofSport(String sport) => _pick((g) => g['sport'] == sport);
  /// Results join the day's other games, so a finished match stays with its
  /// competition instead of going to a list of its own. They go with today's
  /// games, or with a picked day's when [today] is false. Results from before
  /// [since] are left out.
  Board resultsInPlace({required bool today, int since = 0}) {
    int at(Row0 g) => (g['start_at'] as int?) ?? 0;
    final done = finished.where((g) => at(g) >= since);
    final day = bigLeaguesFirst([...(today ? later : soon), ...done]..sort((a, b) => at(a).compareTo(at(b))), (g) => g['league'] as String?);
    return today ? Board(live, day, const [], soon) : Board(live, later, const [], day);
  }

  Board without(Set<String> sports, [Set<String> leagues = const {}]) => sports.isEmpty && leagues.isEmpty ? this : _pick((g) => !sports.contains(g['sport']) && !leagues.contains(g['league']));

  /// Games a person could mean by [text]: a team, a league, a tournament or who
  /// is showing it.
  Board matching(String text) => _pick((g) => hasWords(text, [for (final k in const ['home', 'away', 'home_short', 'away_short', 'league', 'event', 'sport', 'networks']) g[k] as String?]));
}

// Sports written home side first, the way their fans read a game: Shakhtar
// 0-1 Sporting. North American sports put the visitors first.
const _homeFirstSports = {'Soccer', 'Rugby', 'Cricket', 'Aussie rules', 'Field hockey'};

/// Whether a game shows its home side on the left: on the board, the cards,
/// the stats, the pitch, the momentum chart and the timeline.
final _overWords = RegExp(r'^(final|ft|full time|ended|retired|walkover|w/o|aet|after pens)', caseSensitive: false);

bool homeFirst(Row0 g) {
  final sport = g['sport'] as String? ?? leagueList.where((l) => l.name == g['league']).firstOrNull?.sport;
  return _homeFirstSports.contains(sport);
}

/// The two sides in the order they are shown, left first.
(String, String) sidesInOrder(Row0 g) => homeFirst(g) ? ('home', 'away') : ('away', 'home');

/// How a game reads in one line: a team game, a match or a race weekend.
String gameTitle(Row0 g, {bool short = false}) {
  String side(String w) => '${(short ? g['${w}_short'] : null) ?? g[w] ?? 'TBD'}';
  return switch (g['kind']) {
    'field' => [g['event'], if (g['round'] != null) g['round']].whereType<String>().join(', '),
    'duel' => '${side('away')} vs ${side('home')}',
    _ => homeFirst(g) ? '${side('home')} vs ${side('away')}' : '${side('away')} at ${side('home')}',
  };
}

/// Singles before doubles, so a busy tennis day leads with the matches people look for.
bool isDoubles(Row0 g) => '${g['draw'] ?? ''}'.contains('Doubles');

/// A match whose start the feed has not set yet.
bool timeUnset(Row0 g) => g['state'] == 'pre' && g['clock'] == 'TBD';

List<(String, String)> _setsOf(Row0 g) {
  final a = '${g['away_lines'] ?? ''}'.split(',');
  final h = '${g['home_lines'] ?? ''}'.split(',');
  return [for (var i = 0; i < a.length && i < h.length; i++) (a[i], h[i])];
}

/// Set scores side by side, away first, for one-line summaries: "6-4 3-6".
String setLine(Row0 g) => _setsOf(g).where((s) => s.$1.isNotEmpty).map((s) => '${s.$1}-${s.$2}').join(' ');

// The score feed is only asked about today onward, so a game left open when the
// app closed never gets its final state. These limits stop it showing as live.
const _liveAtMostS = 10 * 3600;
const _lateStartS = 2 * 3600;

// How far either side of a game the rest of its round is looked for.
const _roundS = 3 * 86400;
const _finishedForS = 24 * 3600;
const _soonForS = 3 * 86400;

final _catalog = () {
  final m = <String, Team>{};
  for (final t in teams) {
    m['${t.league}|${norm(t.name)}'] = t;
    for (final a in t.aliases) {
      m.putIfAbsent('${t.league}|$a', () => t);
    }
  }
  return m;
}();

String? _teamKey(String league, String? name, String? short) {
  if (name == null) return null;
  return _catalog['$league|${norm(name)}']?.key ?? '$league:${short ?? name}';
}

/// The name people say: "Warriors". Anyone outside the catalog keeps their full name.
String teamNick(String league, String? name) => name == null ? 'TBD' : (_catalog['$league|${norm(name)}']?.nick ?? name);

/// Away then home. Used for following and for the brain's corrections.
List<String> gameKeys(Row0 g) {
  final league = g['league'] as String;
  return [?_teamKey(league, g['away'] as String?, g['away_short'] as String?), ?_teamKey(league, g['home'] as String?, g['home_short'] as String?)];
}

String? awayKey(Row0 g) => _teamKey(g['league'] as String, g['away'] as String?, g['away_short'] as String?);
String? homeKey(Row0 g) => _teamKey(g['league'] as String, g['home'] as String?, g['home_short'] as String?);

/// What the user's own guide and channels say about one sport.
typedef SportGuide = ({List<Row0> shows, List<Row0> channels});

List<Row0> _sportShows(Database db, String sport, int limit) {
  final words = sportWords[sport] ?? [norm(sport)];
  final now = nowS();
  final like = words.map((_) => 'l.title LIKE ?').join(' OR ');
  return q(
    db,
    'SELECT l.title, l.start_at, l.end_at, i.id, i.title AS channel, i.logo FROM listing l JOIN item i ON i.guide_id = l.guide_id '
    "WHERE l.end_at > ? AND l.start_at < ? AND ($like) AND $liveVisible ORDER BY l.start_at LIMIT ?",
    [now, now + 86400, ...words.map((w) => '%$w%'), limit],
  );
}

List<Row0> _sportNamed(Database db, String sport, int limit) {
  final words = sportWords[sport] ?? [norm(sport)];
  final like = words.map((_) => 'i.name LIKE ?').join(' OR ');
  return q(db, "SELECT i.id, i.title, i.logo FROM item i WHERE ($like) AND $liveVisible ORDER BY i.title LIMIT ?", [...words.map((w) => '%$w%'), limit]);
}

/// Reads every programme and channel name, which is far too slow for a click, so
/// the page shows its games at once and this joins it when ready.
Future<SportGuide> sportGuideAway(String dbPath, String sport) => Isolate.run(() {
  final db = openReader(dbPath);
  try {
    return (shows: _sportShows(db, sport, 40), channels: _sportNamed(db, sport, 24));
  } finally {
    db.close();
  }
});

extension SportsData on Store {
  bool get hideScores => pref('sports.hide_scores') == '1';
  void setHideScores(bool on) => setPref('sports.hide_scores', on ? '1' : '0');

  int get scoreDelayS => int.tryParse(pref(scoreDelayPref) ?? '') ?? 0;
  int get liveEveryS => int.tryParse(pref(liveEveryPref) ?? '') ?? liveEveryUsual;
  /// On unless the user turned it off in Settings.
  bool get autoPreview => pref(autoPreviewPref) != '0';
  bool get gameAddonAuto => pref(gameAddonAutoPref) == '1';
  bool get gameBackSports => pref(gameBackSportsPref) == '1';

  /// Whether the lists are switched off in Settings → Sources: a game then has no channels, only its addons.
  bool get listsOff => pref(listsOffPref) == '1';

  /// Whether a game page opens its preview on its own right now. The owner
  /// chose that the best feed plays muted whatever its certainty: the page
  /// still shows how sure the match is, and Wrong channel stays one press away.
  bool previewsGame(Row0 g, Feed? best, int now) {
    if (!autoPreview || best == null) return false;
    return g['state'] == 'in' || (g['state'] == 'pre' && ((g['start_at'] as int?) ?? 0) - now <= previewSoonS);
  }

  Set<String> get followed => {for (final r in sql('SELECT team FROM follow')) r['team'] as String};

  void toggleFollow(String key) {
    final on = sql('SELECT 1 FROM follow WHERE team = ?', [key]).isNotEmpty;
    if (on) {
      db.execute('DELETE FROM follow WHERE team = ?', [key]);
    } else {
      db.execute('INSERT INTO follow (team, at) VALUES (?, ?)', [key, nowS()]);
    }
    changed();
  }

  /// Sports the user put first, oldest choice leading.
  List<String> get favoriteSports => [for (final r in sql('SELECT sport FROM fav_sport ORDER BY at, sport')) r['sport'] as String];

  void toggleFavoriteSport(String sport) {
    final on = sql('SELECT 1 FROM fav_sport WHERE sport = ?', [sport]).isNotEmpty;
    if (on) {
      db.execute('DELETE FROM fav_sport WHERE sport = ?', [sport]);
    } else {
      db.execute('INSERT INTO fav_sport (sport, at) VALUES (?, ?)', [sport, nowS()]);
    }
    changed();
  }

  /// Sports the user hid from the Sports page, in the order they were hidden.
  List<String> get hiddenSports => _list(hiddenSportsPref);
  void setSportHidden(String sport, bool hide) {
    _setIn(hiddenSportsPref, sport, hide);
    // Its scores were not being read while it was hidden.
    if (!hide) refreshScores().ignore();
  }

  /// Leagues the user hid from a sport's row of leagues, such as Liga MX.
  List<String> get hiddenLeagues => _list(hiddenLeaguesPref);

  /// [leagues] less the ones the user hid, alone or with their sport, so the
  /// score feed is not asked about what never shows. A sport or league shown
  /// again is read at the next refresh, within a minute.
  List<League> wantedLeagues(List<League> leagues) {
    final sports = hiddenSports.toSet();
    final names = hiddenLeagues.toSet();
    // every competition on until taken off, the extra ones too (the owner, 2026-12-21: all of them to start)
    return [for (final l in leagues) if (!sports.contains(l.sport) && !names.contains(l.name)) l];
  }

  /// Whether a competition is chosen: every one until hidden.
  bool leagueChosen(String league) => !hiddenLeagues.contains(league);

  void setLeagueChosen(String league, bool on) => setLeagueHidden(league, !on);
  void setLeagueHidden(String league, bool hide) {
    _setIn(hiddenLeaguesPref, league, hide);
    if (!hide) refreshScores().ignore();
  }

  List<String> _list(String name) => [for (final x in (pref(name) ?? '').split('\n')) if (x.isNotEmpty) x];

  void _setIn(String name, String value, bool on) {
    final list = _list(name)..remove(value);
    if (on) list.add(value);
    setPref(name, list.join('\n'));
  }

  /// What is on or coming for the teams the user follows, soonest first.
  List<Row0> yourGames(Board b) {
    final mine = followed;
    return mine.isEmpty ? const [] : [...b.live, ...b.later, ...b.soon].where((g) => gameKeys(g).any(mine.contains)).toList();
  }

  Row0? game(String id) => sql('SELECT * FROM game WHERE id = ?', [id]).firstOrNull;

  /// Fills the Live sports now group with the best two feeds of each game on
  /// now, and returns it. Finding feeds reads every channel, so it runs only
  /// when the group is opened, for at most [games] games.
  int refreshLiveSports({int games = 20}) {
    final id = newMyGroup(liveSportsGroup)!;
    final ids = <String>[];
    for (final g in board().live.take(games)) {
      for (final f in scout.feeds(g, gameKeys(g)).take(2)) {
        if (!ids.contains(f.id)) ids.add(f.id);
      }
    }
    refillMyGroup(id, ids);
    return id;
  }

  /// Channels the user pinned to a competition, first pinned first. They lead
  /// the feeds of every game in it.
  List<String> pinnedChannels(String league) => [for (final x in (pref('sports.pins.$league') ?? '').split('\n')) if (x.isNotEmpty) x];

  void setPinned(String league, String id, bool on) {
    final list = pinnedChannels(league)..remove(id);
    if (on) list.add(id);
    setPref('sports.pins.$league', list.join('\n'));
  }

  /// The order the user moved a competition's feeds into, by channel id.
  List<String> feedOrder(String league) => [for (final x in (pref('sports.feed_order.$league') ?? '').split('\n')) if (x.isNotEmpty) x];
  void saveFeedOrder(String league, List<String> ids) => setPref('sports.feed_order.$league', ids.join('\n'));

  /// A team's game in [league] closest to [at], within four days, for opening
  /// another team's game of the same round from a table.
  Row0? gameNear(String league, String team, int at) => sql(
    'SELECT * FROM game WHERE league = ? AND (home = ? OR away = ?) AND abs(start_at - ?) < ? ORDER BY abs(start_at - ?) LIMIT 1',
    [league, team, team, at, 4 * 86400, at],
  ).firstOrNull;

  // Followed teams, then favorite sports, then the rest, each with the big
  // leagues first and otherwise in its usual order.
  List<Row0> _followedFirst(List<Row0> rows, Set<String> mine, Set<String> sports) {
    List<Row0> big(Iterable<Row0> l) => bigLeaguesFirst(l.toList(), (g) => g['league'] as String?);
    if (mine.isEmpty && sports.isEmpty) return big(rows);
    bool team(Row0 g) => gameKeys(g).any(mine.contains);
    bool sport(Row0 g) => !team(g) && sports.contains(g['sport']);
    return [...big(rows.where(team)), ...big(rows.where(sport)), ...big(rows.where((g) => !team(g) && !sport(g)))];
  }

  Board board() {
    final now = nowS();
    final day = DateTime.now();
    final midnight = DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch ~/ 1000;
    final rows = sql(
      "SELECT * FROM game WHERE (state = 'in' AND (start_at > ? OR (kind = 'field' AND end_at > ?))) OR (state = 'pre' AND start_at > ? AND start_at < ?) OR (state = 'post' AND start_at > ?) ORDER BY draw LIKE '%Doubles%', start_at",
      [now - _liveAtMostS, now, now - _lateStartS, now + _soonForS, now - _finishedForS],
    );
    final mine = followed;
    final liked = favoriteSports.toSet();
    // A match the scores still call live but which has a winner, or says it is
    // over, as tennis often does for a while, is a result now.
    bool over(Row0 g) => g['state'] == 'post' || (g['state'] == 'in' && (g['winner'] != null || _overWords.hasMatch('${g['clock'] ?? ''}')));
    return Board(
      _followedFirst(rows.where((g) => g['state'] == 'in' && !over(g)).toList(), mine, liked),
      _followedFirst(rows.where((g) => g['state'] == 'pre' && (g['start_at'] as int) < midnight).toList(), mine, liked),
      _followedFirst(rows.where(over).toList().reversed.toList(), mine, liked),
      _followedFirst(rows.where((g) => g['state'] == 'pre' && (g['start_at'] as int) >= midnight).toList(), mine, liked),
    );
  }

  /// Every game on one local day, for the Sports page's day row. A tournament
  /// counts on each of its days. Today splits as usual; another day's games
  /// still to start go under Coming up.
  Board dayBoard(DateTime day) {
    final from = DateTime(day.year, day.month, day.day).millisecondsSinceEpoch ~/ 1000;
    final to = DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch ~/ 1000;
    final rows = sql(
      "SELECT * FROM game WHERE (start_at >= ? AND start_at < ?) OR (kind = 'field' AND start_at < ? AND end_at >= ?) ORDER BY draw LIKE '%Doubles%', start_at",
      [from, to, to, from],
    );
    final n = DateTime.now();
    final today = n.year == day.year && n.month == day.month && n.day == day.day;
    final mine = followed;
    final liked = favoriteSports.toSet();
    List<Row0> pick(String state) => _followedFirst(rows.where((g) => g['state'] == state).toList(), mine, liked);
    final pre = pick('pre');
    return Board(pick('in'), today ? pre : const [], pick('post'), today ? const [] : pre);
  }

  /// Games for Home: what is live, or failing that what is on later today.
  List<Row0> sportsShelf({int limit = 12, bool Function(Row0)? keep}) {
    final b = board();
    // always some sport on Home: on now; else today's still to come; else today's results (the owner,
    // 2026-12-22), counting only the sports and competitions turned on ([keep])
    final on = [b.live, b.later, b.finished].map((l) => keep == null ? l : l.where(keep).toList()).firstWhere((l) => l.isNotEmpty, orElse: () => const []);
    return on.take(limit).toList();
  }

  List<Row0> otherLive(String id, {int limit = 80}) => board().live.where((g) => g['id'] != id).take(limit).toList();

  /// The rest of [g]'s round: games in its competition within a few days of
  /// it, by start. ESPN gives no matchday, so near in time stands for it.
  List<Row0> sameRound(Row0 g, {int limit = 12}) {
    final at = g['start_at'] as int? ?? nowS();
    return sql('SELECT * FROM game WHERE id <> ? AND league = ? AND start_at BETWEEN ? AND ? ORDER BY start_at LIMIT ?', [g['id'], g['league'], at - _roundS, at + _roundS, limit]);
  }

  /// Coming games for the teams in [g], soonest first.
  /// Each team's colour in a competition, from its games on the schedule: the table's lines are painted with
  /// it when ESPN's team list hasn't answered (the owner, 2026-12-06).
  Map<String, String> leagueTeamColors(String league) {
    final out = <String, String>{};
    for (final r in sql('SELECT home, home_color, away, away_color FROM game WHERE league = ? ORDER BY start_at DESC LIMIT 400', [league])) {
      for (final side in const ['home', 'away']) {
        final hex = r['${side}_color'] as String?;
        if (hex != null && hex.isNotEmpty) out.putIfAbsent('${r[side]}', () => hex);
      }
    }
    return out;
  }

  List<Row0> nextFor(Row0 g, {int limit = 5}) {
    final names = [g['home'], g['away']];
    return sql(
      "SELECT * FROM game WHERE id <> ? AND state = 'pre' AND start_at > ? AND (home IN (?, ?) OR away IN (?, ?)) ORDER BY start_at LIMIT ?",
      [g['id'], nowS() - _lateStartS, ...names, ...names, limit],
    );
  }

  /// Games left on a sport's schedule, for its tab count.
  Map<String, int> sportCounts(Board b) {
    final out = <String, int>{};
    for (final g in b.all) {
      out.update('${g['sport']}', (n) => n + 1, ifAbsent: () => 1);
    }
    return out;
  }

  /// What the user's own guide shows for a sport, now and over the next day.
  /// Works for any sport, with or without a score feed, because it only reads
  /// the provider's listings and channel names.
  List<Row0> sportOnGuide(String sport, {int limit = 40}) => _sportShows(db, sport, limit);

  /// Channels named for a sport, like a provider's tennis or darts channels.
  List<Row0> sportChannels(String sport, {int limit = 24}) => _sportNamed(db, sport, limit);

  List<TeamRef> _teamsInGames() {
    final rows = sql('SELECT league, home AS name, home_short AS short, home_logo AS logo FROM game WHERE home IS NOT NULL UNION SELECT league, away, away_short, away_logo FROM game WHERE away IS NOT NULL');
    return [
      for (final r in rows)
        TeamRef(_teamKey(r['league'] as String, r['name'] as String, r['short'] as String?)!, r['name'] as String, r['league'] as String, short: r['short'] as String?, logo: r['logo'] as String?),
    ];
  }

  List<TeamRef> followedTeams() {
    final seen = {for (final t in _teamsInGames()) t.key: t};
    final catalog = {for (final t in teams) t.key: t};
    return [
      for (final r in sql('SELECT team FROM follow ORDER BY at DESC'))
        () {
          final key = r['team'] as String;
          final t = catalog[key];
          final abbr = key.substring(key.indexOf(':') + 1);
          return seen[key] ?? TeamRef(key, t?.name ?? abbr, key.substring(0, key.indexOf(':')), short: t?.abbr ?? abbr);
        }(),
    ];
  }

  /// Teams matching typed text, from the catalog and from games on record.
  List<TeamRef> findTeams(String text, {int limit = 40}) {
    final n = norm(text);
    if (n.isEmpty) return const [];
    final found = <String, TeamRef>{};
    final known = _teamsInGames();
    final logos = {for (final t in known) t.key: t};
    for (final t in teams) {
      if (t.aliases.any((a) => a.contains(n))) found[t.key] = logos[t.key] ?? TeamRef(t.key, t.name, t.league, short: t.abbr);
    }
    for (final t in known) {
      if (norm(t.name).contains(n)) found.putIfAbsent(t.key, () => t);
    }
    return found.values.take(limit).toList();
  }
}

/// A game's sport, from its row or else its league.
String gameSport(Row0 g) => g['sport'] as String? ?? leagueList.where((l) => l.name == g['league']).firstOrNull?.sport ?? '';
