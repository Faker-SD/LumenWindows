import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import '../db.dart';
import '../kids.dart';
import '../sources/normalize.dart';
import '../data/player_prefs.dart';
import 'intent.dart';
import 'league_names.dart';
import 'networks.dart';
import 'lumen_picks.dart';
import 'lumen_usual.dart';
import 'scores.dart';
import 'teams.dart';

/// The order feeds show in: the owner's picks first, in their order (whatever the quality, the language or
/// what was watched here: the owner, 2026-12-02), then the rest by rank.
int feedOrder(Feed x, Feed y) {
  final a = x.pick, b = y.pick;
  if (a != null || b != null) {
    if (a == null) return 1;
    if (b == null) return -1;
    if (a != b) return a.compareTo(b);
  }
  return y.rank.compareTo(x.rank);
}

/// [list] with the owner's picks moved to the front, in their order; the rest keep theirs.
List<Feed> picksFirst(List<Feed> list) {
  final picks = [for (final f in list) if (f.pick != null) f]..sort((x, y) => x.pick!.compareTo(y.pick!));
  if (picks.isEmpty) return list;
  return [...picks, for (final f in list) if (f.pick == null) f];
}

class Feed {
  Feed(this.id, this.title, this.logo, this.quality, this.score, this.why);
  final String id;
  final String title;
  final String? logo;
  final String? quality;
  int score;
  String why;

  /// Moves a feed up the list without touching how sure the match is, which
  /// decides what may record on its own.
  int lift = 0;
  int get rank => score + lift;

  /// Where the owner put this channel for the competition on the phone or the TV ("Your pick"), 0 first;
  /// null when it is not one of theirs. A pick comes before every other feed, in the owner's order.
  int? pick;

  String get certainty => score >= Score.sure ? 'Sure match' : (score >= Score.likely ? 'Likely' : 'Worth a try');
}

class GameAnswer {
  GameAnswer(this.game, this.feeds, this.teamKeys);
  final Row0 game;
  final List<Feed> feeds;
  final List<String> teamKeys;
  bool get live => game['state'] == 'in';
}

class Answer {
  Answer({required this.teams, required this.games, required this.shows, this.corrected = false, this.spelled = ''});
  final List<Team> teams;
  final List<GameAnswer> games;
  final List<Row0> shows;
  final bool corrected;

  /// What the question was read as, when a name on the schedule fixed its spelling.
  final String spelled;
  bool get isEmpty => games.isEmpty && shows.isEmpty;
}

const _shown = 3;
const _wideShown = 12;

// Words that end many club names and tell one apart from nothing.
const _plainEnds = {'fc', 'cf', 'sc', 'ac', 'afc', 'cd', 'sv', 'fk', 'united', 'utd', 'city', 'town', 'county', 'athletic', 'rovers', 'wanderers', 'albion', 'club', 'juniors', 'sporting'};
// Cities with more than one club, where only the full name will do.
const _sharedCities = {'manchester', 'miami', 'madrid', 'milan', 'sheffield', 'bristol', 'nottingham', 'birmingham', 'glasgow', 'liverpool', 'london', 'rome', 'turin', 'seville', 'lisbon', 'porto', 'istanbul', 'athens', 'moscow', 'paris'};

/// What a channel would call one side of a game: the nickname of a known team,
/// or the part of a club's name that sets it apart. Empty for a side not named
/// yet, such as TBD, so nothing is matched on it.
String _nick(String? name) {
  if (name == null) return '';
  final n = norm(name.replaceAll(RegExp(r'\(.*?\)'), ' '));
  if (n.isEmpty || n == 'tbd' || n == 'tba') return '';
  for (final t in teams) {
    if (norm(t.name) == n) return norm(t.nick);
  }
  final words = n.split(' ');
  if (_sharedCities.contains(words.last)) return n;
  if (!_plainEnds.contains(words.last)) return words.last;
  final rest = words.where((w) => !_plainEnds.contains(w)).toList();
  if (rest.isEmpty || (rest.length == 1 && _sharedCities.contains(rest.single))) return n;
  return rest.join(' ');
}

// Words that only ever mean one sport or one pro league. Soccer and football
// are left out: providers file NFL games under "SOCCER PPV".
const _onlySport = {'hockey': 'Hockey', 'nhl': 'Hockey', 'nba': 'Basketball', 'wnba': 'Basketball', 'nfl': 'Football', 'mlb': 'Baseball', 'ufc': 'Fighting', 'tennis': 'Tennis', 'atp': 'Tennis', 'wta': 'Tennis', 'golf': 'Golf', 'pga': 'Golf', 'rugby': 'Rugby', 'cricket': 'Cricket', 'volleyball': 'Volleyball'};
const _proLeagues = {'nba', 'wnba', 'nfl', 'mlb', 'nhl'};
final _youth = RegExp(r'\bu ?(1[0-9]|2[0-1])\b|\baaa\b');

/// True when a channel's name is plainly about another sport or league than
/// the game's, such as a youth hockey game for a college basketball one.
bool _wrongSport(String name, Row0 g) {
  final sport = g['sport'] as String?;
  final league = norm('${g['league'] ?? ''}');
  final words = name.split(' ').toSet();
  for (final w in words) {
    final s = _onlySport[w];
    if (s != null && sport != null && s != sport) return true;
    if (_proLeagues.contains(w) && league.isNotEmpty && !league.split(' ').contains(w)) return true;
  }
  return _youth.hasMatch(name) && !_youth.hasMatch(league);
}

const _months = {'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12};
final _isoDay = RegExp(r'\b(20\d\d)-(\d\d)-(\d\d)\b');
final _dmyDay = RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](20\d\d)\b');
final _dayMonth = RegExp(r'\b(\d{1,2}) (jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b');
// Not "Nov 18:30", which is a day and then a time.
final _monthDay = RegExp(r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* (\d{1,2})\b(?!:)');
final _shortDay = RegExp(r'\b(\d{1,2})/(\d{1,2})\b');

/// The days an event channel's name says it is on, read from the common ways
/// providers write them. Empty when the name gives no date.
List<DateTime> nameDays(String raw, DateTime near) {
  final t = raw.toLowerCase();
  final out = <DateTime>[];
  void keep(DateTime? d) {
    if (d != null) out.add(d);
  }

  DateTime? day(int y, int m, int d) => m >= 1 && m <= 12 && d >= 1 && d <= 31 ? DateTime(y, m, d) : null;
  // The year closest to the game's, for a date written without one.
  DateTime? near3(int m, int d) {
    final options = [for (final y in [near.year - 1, near.year, near.year + 1]) ?day(y, m, d)];
    if (options.isEmpty) return null;
    options.sort((a, b) => a.difference(near).abs().compareTo(b.difference(near).abs()));
    return options.first;
  }

  for (final x in _isoDay.allMatches(t)) {
    keep(day(int.parse(x[1]!), int.parse(x[2]!), int.parse(x[3]!)));
  }
  for (final x in _dmyDay.allMatches(t)) {
    keep(day(int.parse(x[3]!), int.parse(x[2]!), int.parse(x[1]!)));
  }
  if (out.isNotEmpty) return out;
  for (final x in _dayMonth.allMatches(t)) {
    keep(near3(_months[x[2]]!, int.parse(x[1]!)));
  }
  if (out.isNotEmpty) return out;
  for (final x in _monthDay.allMatches(t)) {
    keep(near3(_months[x[1]]!, int.parse(x[2]!)));
  }
  if (out.isNotEmpty) return out;
  // 23/10 or 10/23: either order counts, since both are in use.
  for (final x in _shortDay.allMatches(t)) {
    final a = int.parse(x[1]!);
    final b = int.parse(x[2]!);
    keep(near3(b, a));
    keep(near3(a, b));
  }
  return out;
}

/// True when a channel's name dates its event, and not near the game's day.
/// A day either side covers time zones.
bool _otherDay(String raw, int startAt) {
  final start = DateTime.fromMillisecondsSinceEpoch(startAt * 1000);
  final days = nameDays(raw, start);
  if (days.isEmpty) return false;
  final game = DateTime(start.year, start.month, start.day);
  return days.every((d) => d.difference(game).inDays.abs() > 1);
}

final _sides = RegExp(r'\s(?:vs\.?|v|at|@)\s', caseSensitive: false);
final _dash = RegExp(r'\s[-–]\s');

/// For a name like "Pacers vs Hawks", whether the side without [ours] could be
/// [other]. True when the name has no two sides to compare.
bool _otherSideFits(String raw, String ours, String? other) {
  var parts = raw.split(_sides);
  if (parts.length < 2) parts = raw.split(_dash);
  if (parts.length < 2) return true;
  final mine = RegExp('\\b${RegExp.escape(ours)}\\b');
  final firstIsOurs = mine.hasMatch(norm(parts[0]));
  final theirs = norm(firstIsOurs ? parts.sublist(1).join(' ') : parts[0]).split(' ').toSet();
  final want = norm(other ?? '').split(' ').where((w) => w.length >= 4 && !_plainEnds.contains(w));
  return want.any(theirs.contains);
}

/// The tag a provider starts a channel name with: `US: NBC`, `[DE] Sport`, `FR | Canal`.
final _nameTag = RegExp(r'^[^\p{L}\p{N}]*([A-Z]{2,5})\s*[:|\-\]\)/]', unicode: true);

bool feedInLanguage(String title, ContentLanguage l) {
  final tag = _nameTag.firstMatch(title.trim())?[1];
  if (tag != null) return l.nameTags.contains(tag);
  return norm(title).split(' ').contains(l.name.toLowerCase());
}

/// What to look for in a station's name, from a typed city or state.
List<String> localWords(String? area) {
  final n = norm(area ?? '');
  return n.isEmpty ? const [] : n.split(' ').where((w) => w.length > 1).toList();
}

/// True when every typed word appears, whole, in the channel's name.
bool feedIsLocal(String title, List<String> area) {
  if (area.isEmpty) return false;
  final hay = norm(title).split(' ').toSet();
  return area.every(hay.contains);
}

/// Works out where to watch what was asked for. Reads only local data.
/// [Scout.ask] on its own isolate. A game search reads the whole schedule and
/// many channel names, which is too much for the frame a keystroke lands in.
Future<Answer> askAway(String dbPath, String text) => Isolate.run(() {
  final db = openReader(dbPath);
  try {
    return Scout(db).ask(text);
  } finally {
    db.close();
  }
});

class Scout {
  Scout(this.db);
  final Database db;

  Answer ask(String text) {
    var intent = understand(text);
    final rows = _ahead();
    final whole = _plainWords(text).join(' ');
    final league = leagueList.where((l) => norm(l.name) == whole).firstOrNull;
    final sport = league == null ? _sportAsked(whole) : null;
    final wide = league != null || sport != null;
    final direct = league != null
        ? rows.where((g) => g['league'] == league.name).toList()
        : (sport != null ? rows.where((g) => g['sport'] == sport).toList() : _named(rows, _plainWords(text)));
    var spelled = '';
    var games = <Row0>[];
    if (direct.isNotEmpty && (intent.teams.isEmpty || intent.corrected || intent.words.isNotEmpty)) {
      // A real name on the schedule outranks a fuzzy guess at a team.
      intent = Intent(const [], norm(text));
      games = _best(direct, wide ? _wideShown : _shown);
    } else if (intent.teams.isNotEmpty) {
      games = _games(intent, rows);
    } else if (!_isSportWord(whole)) {
      final fixed = _respell(rows, _plainWords(text));
      if (fixed != null) {
        spelled = fixed.join(' ');
        games = _best(_named(rows, fixed), _shown);
      }
    }
    return Answer(
      teams: intent.teams,
      games: [
        for (final g in games)
          () {
            final keys = _keysFor(intent, g);
            return GameAnswer(g, feeds(g, keys), keys);
          }(),
      ],
      shows: games.isEmpty ? _shows(text) : const [],
      corrected: intent.corrected,
      spelled: spelled,
    );
  }

  List<Row0> _ahead() => q(db, 'SELECT * FROM game WHERE COALESCE(end_at, start_at) > ? ORDER BY start_at', [nowS() - 86400]);

  List<String> _plainWords(String text) {
    var t = norm(text);
    eventAliases.forEach((from, to) => t = t.replaceAll(from, to));
    return t.split(' ').where((w) => w.isNotEmpty && !noiseWords.contains(w)).toList();
  }

  // "darts" is a sport even with no schedule, and must not become a player called Dart.
  bool _isSportWord(String t) => sportWords.entries.any((e) => e.value.contains(t) || norm(e.key) == t);

  String? _sportAsked(String t) {
    if (t.isEmpty) return null;
    for (final e in sportWords.entries) {
      if (e.value.contains(t) || norm(e.key) == t) return sports.contains(e.key) ? e.key : null;
    }
    return null;
  }

  String _hay(Row0 g) => norm('${g['home'] ?? ''} ${g['away'] ?? ''} ${g['event'] ?? ''} ${g['league']}');

  // Every word has to appear, so "sinner alcaraz" means the one match.
  List<Row0> _named(List<Row0> rows, List<String> words) {
    if (words.isEmpty || words.join().length < 3) return const [];
    final tests = [for (final w in words) RegExp('\\b${RegExp.escape(w)}\\b')];
    return rows.where((g) {
      final hay = _hay(g);
      return tests.every((t) => t.hasMatch(hay));
    }).toList();
  }

  /// Corrects spelling against names on the schedule, so "alcarez" finds Alcaraz.
  List<String>? _respell(List<Row0> rows, List<String> words) {
    if (words.isEmpty || words.every((w) => w.length < 5)) return null;
    final known = <String>{for (final g in rows) ..._hay(g).split(' ').where((w) => w.length >= 4)};
    final out = <String>[];
    var changed = false;
    for (final w in words) {
      if (known.contains(w) || w.length < 5) {
        out.add(w);
        continue;
      }
      String? best;
      var dist = Score.fuzzyMaxEdits + 1;
      for (final k in known) {
        final d = levenshtein(w, k, max: Score.fuzzyMaxEdits);
        if (d < dist) {
          dist = d;
          best = k;
        }
      }
      if (best == null) return null;
      out.add(best);
      changed = true;
    }
    return changed ? out : null;
  }

  List<String> _keysFor(Intent intent, Row0 g) {
    final names = {_nick(g['home'] as String?), _nick(g['away'] as String?)};
    return [
      for (final t in intent.teams)
        if (names.contains(norm(t.nick))) t.key,
    ];
  }

  List<Row0> _games(Intent intent, List<Row0> rows) {
    final terms = <String>{for (final t in intent.teams) norm(t.nick)};
    if (terms.isEmpty) return const [];
    final hits = rows.where((g) {
      final hay = norm('${g['home']} ${g['away']}');
      return terms.any((t) => RegExp('\\b${RegExp.escape(t)}\\b').hasMatch(hay));
    }).toList();
    // With college teams on the schedule, "warriors" should still mean the team it was read as.
    final leagues = {for (final t in intent.teams) t.league};
    final exact = hits.where((g) => leagues.contains(g['league'])).toList();
    return _best(exact.isNotEmpty ? exact : hits, _shown);
  }

  // Live first, then the soonest, singles before doubles. Finished games only count if nothing is ahead.
  List<Row0> _best(List<Row0> hits, int most) {
    int rank(Row0 g) => switch (g['state']) {
      'in' => 0,
      'pre' => 1,
      _ => 2,
    };
    int doubles(Row0 g) => '${g['draw'] ?? ''}'.contains('Doubles') ? 1 : 0;
    final sorted = hits.toList()
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        if (r != 0) return r;
        final d = doubles(a).compareTo(doubles(b));
        return d != 0 ? d : (a['start_at'] as int).compareTo(b['start_at'] as int);
      });
    final ahead = sorted.where((g) => g['state'] != 'post').toList();
    return (ahead.isNotEmpty ? ahead : sorted).take(most).toList();
  }

  /// All channels for a game, merged and ranked, with the reason for each.
  List<Feed> feeds(Row0 g, [List<String> teamKeys = const []]) {
    final a = _nick(g['home'] as String?);
    final b = _nick(g['away'] as String?);
    final out = <String, Feed>{};
    final sport = g['sport'] as String?;
    if (a.isNotEmpty && b.isNotEmpty) _byEventName(g, a, b, sport, (c, s, w) => _add(out, c, s, w));
    final networks = '${g['networks'] ?? ''}'.split(',').map((n) => n.trim()).where((n) => n.isNotEmpty).toList();
    _byBroadcast(networks, (c, s, w) => _add(out, c, s, w));
    if (a.isNotEmpty && b.isNotEmpty) _byGuide(g, a, b, networks, (c, s, w) => _add(out, c, s, w));
    final event = g['event'] as String?;
    if (event != null) _byEvent(g, event, (c, s, w) => _add(out, c, s, w));
    if (sport != null && sportWords.containsKey(sport) && g['kind'] != 'team') _bySport(g, sport, (c, s, w) => _add(out, c, s, w));
    // Lumen's: the teams' own channels and the competition's usual ones, as on the TV and the phone
    _byTeamChannel(g, (c, s, w) => _add(out, c, s, w));
    _byUsual(g, sport ?? '', out.values.where((f) => f.score >= Score.sure).length, (c, s, w) => _add(out, c, s, w));
    final picks = LumenPicks.read(db);
    if (!picks.isEmpty) _byPicks(g, sport ?? '', picks, out);
    return _rank(out.values.toList(), teamKeys);
  }

  // "NBA Team: Miami Heat": the team's own channel, its full name and its league in the channel's name.
  void _byTeamChannel(Row0 g, void Function(Row0, int, String) add) {
    final tag = teamChannelLeagues[g['league']];
    if (tag == null) return;
    for (final team in [g['home'], g['away']]) {
      final full = norm('${team ?? ''}');
      if (full.split(' ').length < 2) continue;
      final has = RegExp('\\b${RegExp.escape(full)}\\b'), league = RegExp('\\b$tag\\b');
      for (final c in q(db, "SELECT id, title, logo, quality, name FROM item WHERE kind = 'live' AND name LIKE ? LIMIT 40", ['%$full%'])) {
        final n = norm(c['name'] as String);
        if (has.hasMatch(n) && league.hasMatch(n)) add(c, Score.teamChannel, 'The $team\'s own channel');
      }
    }
  }

  // The channels that usually show this competition, country by country (Lumen's lists).
  void _byUsual(Row0 g, String sport, int sure, void Function(Row0, int, String) add) {
    final league = '${g['league'] ?? ''}';
    final names = usualNames(league);
    if (names.isEmpty) return;
    final like = names.map((_) => 'i.name LIKE ?').join(' OR ');
    final rows = q(
      db,
      "SELECT i.id, i.title, i.logo, i.quality, i.name, COALESCE(c.name, '') AS grp FROM item i LEFT JOIN category c ON c.id = i.category_id "
      "WHERE i.kind = 'live' AND ($like) LIMIT 400",
      names.map((n) => '%$n%').toList(),
    );
    final found = <(Row0, int)>[];
    for (final c in rows) {
      final t = usualRank(c['name'] as String, c['grp'] as String, league, sport);
      if (t >= 0) found.add((c, t));
    }
    // As the phone: a few of each country's, fewer when the game's own channels were found.
    found.sort((a, b) => a.$2 - b.$2);
    final perTier = <int, int>{};
    final each = sure >= 3 ? 3 : 9, most = sure >= 3 ? 12 : 36;
    var taken = 0;
    for (final (c, t) in found) {
      final n = perTier[t] ?? 0;
      if (n >= each || taken >= most) continue;
      perTier[t] = n + 1;
      taken++;
      add(c, Score.usualChannel - t * Score.usualStep, 'A channel that usually shows $league');
    }
  }

  static final _matchup = RegExp(r'\b(vs?|x)\b|@', caseSensitive: false);

  // The owner's own, from the phone and the TV: "Your pick" first, then pinned ones; taken-off ones out.
  void _byPicks(Row0 g, String sport, LumenPicks picks, Map<String, Feed> out) {
    final league = lumenLeague('${g['league'] ?? ''}');
    final moved = picks.order[league] ?? const <String>[];
    final want = {'league:$league', 'sport:$sport'};
    final pinned = {for (final e in picks.pins.entries) if (e.value.any(want.contains)) e.key: e.value};
    String? cardOf(Row0 c) => byCard(c['name'] as String, channelCountry(c['name'] as String, c['grp'] as String));
    const cols = "SELECT i.id, i.title, i.logo, i.quality, i.name, COALESCE(c.name, '') AS grp FROM item i LEFT JOIN category c ON c.id = i.category_id";
    final hints = {for (final k in [...moved, ...pinned.keys]) ?hintOf(k)};
    for (final h in hints) {
      for (final c in q(db, "$cols WHERE i.kind = 'live' AND i.name LIKE ? LIMIT 300", ['%$h%'])) {
        final n = byName(c['name'] as String), k = cardOf(c);
        var r = moved.indexOf(n);
        if (r < 0 && k != null) r = moved.indexOf(k);
        // A listing of a match counts only when it is this game's.
        if (_matchup.hasMatch(c['name'] as String) && !out.containsKey(c['id'])) continue;
        if (r >= 0) {
          // the order moved on another device: first, but not called a pick (the owner, 2026-12-03: "Your pick" is for pins)
          _add(out, c, Score.yourPick - Score.pickStep * (r < 20 ? r : 20), 'In your order');
          final f = out['${c['id']}']!;
          if (f.pick == null || r < f.pick!) f.pick = r;
          continue;
        }
        final pin = pinned[n] ?? (k == null ? null : pinned[k]);
        if (pin != null) _add(out, c, pin.contains('league:$league') ? Score.pinLeague : Score.pinSport, 'Pinned for ${pin.contains('league:$league') ? league : sport}');
      }
    }
    if (picks.off.isEmpty || out.isEmpty) return;
    final ids = out.keys.toList();
    for (final c in q(db, "$cols WHERE i.id IN (${ids.map((_) => '?').join(',')})", ids)) {
      final n = byName(c['name'] as String), k = cardOf(c);
      bool off(String? x) => x != null && (picks.off.contains('$league\t$x') || picks.off.contains('*\t$x'));
      if (off(n) || off(k)) out.remove(c['id']);
    }
  }

  void _add(Map<String, Feed> out, Row0 c, int score, String why) {
    final id = c['id'] as String;
    final have = out[id];
    if (have == null) {
      out[id] = Feed(id, c['title'] as String, c['logo'] as String?, c['quality'] as String?, score, why);
    } else if (score > have.score) {
      have
        ..score = score
        ..why = why;
    }
  }

  // Sponsors change every year, so "Rolex Paris Masters" is also tried as "Paris
  // Masters". Not when what is left says nothing: "Angola Ladies Open" must not
  // become "Ladies Open", which a golf event shares.
  List<String> _eventTerms(String event) {
    final n = norm(event);
    final words = n.split(' ');
    final rest = words.skip(1);
    return [n, if (words.length >= 3 && rest.any((w) => !_eventWords.contains(w))) rest.join(' ')];
  }

  static const _eventWords = {'open', 'ladies', 'masters', 'cup', 'classic', 'championship', 'championships', 'international', 'tour', 'finals', 'grand', 'prix', 'trophy', 'series', 'challenger', 'women', 'womens', 'men', 'mens', 'tennis', 'golf', 'world', 'the', 'de', 'of'};

  void _byEvent(Row0 g, String event, void Function(Row0, int, String) add) {
    final start = g['start_at'] as int;
    final terms = _eventTerms(event);
    final named = terms.map((_) => 'name LIKE ?').join(' OR ');
    for (final c in q(db, "SELECT id, title, logo, quality, name FROM item WHERE kind = 'live' AND ($named) LIMIT 40", terms.map((t) => '%$t%').toList())) {
      if (_otherDay(c['name'] as String, start)) continue;
      add(c, Score.eventName, 'The channel name lists this event');
    }
    final listed = terms.map((_) => 'l.title LIKE ?').join(' OR ');
    final rows = q(
      db,
      'SELECT i.id, i.title, i.logo, i.quality FROM listing l JOIN item i ON i.guide_id = l.guide_id '
      "WHERE l.end_at > ? AND l.start_at < ? AND i.kind = 'live' AND ($listed) LIMIT 30",
      [start, start + 10800, ...terms.map((t) => '%$t%')],
    );
    for (final c in rows) {
      add(c, Score.guideEvent, 'The guide lists this event');
    }
  }

  // The honest fallback for sports whose guide entries rarely name the players.
  void _bySport(Row0 g, String sport, void Function(Row0, int, String) add) {
    final words = sportWords[sport]!;
    final label = sport.toLowerCase();
    final start = g['start_at'] as int;
    final listed = words.map((_) => 'l.title LIKE ?').join(' OR ');
    final rows = q(
      db,
      'SELECT i.id, i.title, i.logo, i.quality, l.title AS listing FROM listing l JOIN item i ON i.guide_id = l.guide_id '
      "WHERE l.end_at > ? AND l.start_at < ? AND i.kind = 'live' AND ($listed) LIMIT 60",
      [start, start + 3600, ...words.map((w) => '%$w%')],
    );
    // LIKE finds "wta" inside other words, so each is checked as a word.
    final word = RegExp('\\b(${words.map(RegExp.escape).join('|')})\\b');
    for (final c in rows) {
      if (!word.hasMatch(norm('${c['listing'] ?? ''}'))) continue;
      add(c, Score.guideSport, 'The guide shows $label at this time');
    }
    final named = words.map((_) => 'name LIKE ?').join(' OR ');
    for (final c in q(db, "SELECT id, title, logo, quality, name FROM item WHERE kind = 'live' AND ($named) LIMIT 40", words.map((w) => '%$w%').toList())) {
      if (!word.hasMatch(norm(c['name'] as String))) continue;
      add(c, Score.sportChannel, 'A $label channel that may carry this');
    }
  }

  void _byEventName(Row0 g, String a, String b, String? sport, void Function(Row0, int, String) add) {
    // Both sides first, so a name shared with many channels can't crowd the game out.
    final rows = [
      ...q(db, "SELECT id, title, logo, quality, name FROM item WHERE kind = 'live' AND name LIKE ? AND name LIKE ? LIMIT 60", ['%$a%', '%$b%']),
      ...q(db, "SELECT id, title, logo, quality, name FROM item WHERE kind = 'live' AND (name LIKE ? OR name LIKE ?) LIMIT 120", ['%$a%', '%$b%']),
    ];
    final start = g['start_at'] as int;
    // "at" only with spaces round it, or every AT&T channel would count.
    final eventish = RegExp(r'\b(vs?|event|ppv|nba|nfl|mlb|nhl|game|match|atp|wta|tennis|ufc|mma|fight|rugby|cricket)\b|\sat\s|@', caseSensitive: false);
    final hasA = RegExp('\\b${RegExp.escape(a)}\\b');
    final hasB = RegExp('\\b${RegExp.escape(b)}\\b');
    final who = sport == 'Tennis' || sport == 'Fighting' ? 'player' : 'team';
    for (final c in rows) {
      final raw = c['name'] as String;
      final name = norm(raw);
      final one = hasA.hasMatch(name);
      final two = hasB.hasMatch(name);
      if ((one || two) && (_wrongSport(name, g) || _otherDay(raw, start))) continue;
      if (one && two) {
        add(c, Score.eventBoth, 'The channel name lists this ${who == 'player' ? 'match' : 'game'}');
      } else if ((one || two) && eventish.hasMatch(raw) && _otherSideFits(raw, one ? a : b, one ? '${g['away']}' : '${g['home']}')) {
        add(c, Score.eventOne, 'The channel name mentions one $who');
      }
    }
  }

  void _byBroadcast(List<String> networks, void Function(Row0, int, String) add) {
    for (final n in networks) {
      final names = channelNamesFor(n);
      final marks = names.map((_) => '?').join(',');
      for (final c in q(db, "SELECT id, title, logo, quality FROM item WHERE kind = 'live' AND feed IN ($marks) LIMIT 12", names)) {
        add(c, Score.network, 'Broadcast on $n');
      }
    }
  }

  void _byGuide(Row0 g, String a, String b, List<String> networks, void Function(Row0, int, String) add) {
    final start = g['start_at'] as int;
    // The league under every name guides give it (league_names.dart).
    final names = leagueNames('${g['league'] ?? ''}');
    final rows = q(db, 'SELECT l.title, i.id, i.title AS channel, i.logo, i.quality, i.feed FROM listing l JOIN item i ON i.guide_id = l.guide_id WHERE l.start_at > ? AND l.end_at > ? AND l.start_at < ? AND i.kind = \'live\' AND (${[for (final _ in [a, b, ...names]) 'l.title LIKE ?'].join(' OR ')}) LIMIT 400', [start - 43200, start, start + 10800, '%$a%', '%$b%', for (final n in names) '%$n%']);
    final carried = {for (final n in networks) ...channelNamesFor(n)};
    final aWord = RegExp('\\b${RegExp.escape(a)}\\b');
    final bWord = RegExp('\\b${RegExp.escape(b)}\\b');
    final league = '${g['league'] ?? ''}';
    for (final r in rows) {
      final title = norm(r['title'] as String);
      final c = {'id': r['id'], 'title': r['channel'], 'logo': r['logo'], 'quality': r['quality']};
      final hasA = aWord.hasMatch(title);
      final hasB = bWord.hasMatch(title);
      if ((hasA || hasB) && _wrongSport(title, g)) continue;
      if (hasA && hasB) {
        add(c, Score.guideBoth, 'The guide lists this game');
      } else if ((hasA || hasB) &&
          (sportyChannel.hasMatch('${r['feed'] ?? ''}') || (league.isNotEmpty && leagueNamed(title, league))) &&
          _otherSideFits(r['title'] as String, hasA ? a : b, hasA ? '${g['away']}' : '${g['home']}')) {
        // One name alone could be anything, such as huskies on a nature channel.
        add(c, Score.guideOne, 'The guide mentions one team');
      } else if (carried.contains(r['feed'])) {
        add(c, Score.guideLeagueOnNetwork, 'The guide and the broadcast schedule agree');
      } else if (league.isNotEmpty && leagueNamed(title, league) && !_wrongSport(title, g)) {
        add(c, Score.guideLeague, 'The guide shows $league at this time');
      }
    }
  }

  List<Feed> _rank(List<Feed> list, List<String> teamKeys) {
    if (list.isEmpty) return list;
    final marks = list.map((_) => '?').join(',');
    final ids = list.map((f) => f.id).toList();
    final allowed = {for (final r in q(db, 'SELECT i.id FROM item i WHERE i.id IN ($marks) AND $kidsSafe', ids)) r['id']};
    final watched = {for (final r in q(db, 'SELECT item_id FROM watched WHERE item_id IN ($marks)', ids)) r['item_id']};
    final votes = <String, int>{};
    if (teamKeys.isNotEmpty) {
      final tm = teamKeys.map((_) => '?').join(',');
      for (final r in q(db, 'SELECT item_id, sum(vote) v FROM feed_vote WHERE team IN ($tm) GROUP BY item_id', teamKeys)) {
        votes[r['item_id'] as String] = r['v'] as int;
      }
    }
    final language = wantedLanguage(_pref('sports.feed_lang'));
    final area = localWords(_pref('sports.home_area'));
    final kept = <Feed>[];
    for (final f in list) {
      final v = votes[f.id] ?? 0;
      if (v < 0 || !allowed.contains(f.id)) continue;
      f.score += qualityRank(f.quality) * Score.perQualityRank;
      if (watched.contains(f.id)) f.score += Score.watchedBefore;
      f.score += v * Score.perVote;
      if (language != null && feedInLanguage(f.title, language)) f.lift += Score.feedLanguage;
      if (feedIsLocal(f.title, area)) f.lift += Score.homeArea;
      kept.add(f);
    }
    kept.sort(feedOrder);
    // The best feed and up to 20 others (Tier 2: it was 8).
    return kept.take(21).toList();
  }

  // Not a game: look for programmes by title.
  List<Row0> _shows(String text) {
    final terms = norm(text).split(' ').where((t) => t.isNotEmpty).map((t) => '"$t"*').join(' ');
    if (terms.isEmpty) return const [];
    final titles = q(db, "SELECT ref FROM find WHERE find MATCH ? AND kind = 'show' LIMIT 8", [terms]).map((r) => r['ref']).toList();
    if (titles.isEmpty) return const [];
    final marks = titles.map((_) => '?').join(',');
    return q(
      db,
      'SELECT l.title, l.start_at, l.end_at, i.id, i.title AS channel, i.logo FROM listing l JOIN item i ON i.guide_id = l.guide_id '
      "WHERE l.title IN ($marks) AND l.end_at > ? AND i.kind = 'live' AND $kidsSafe ORDER BY l.start_at LIMIT 10",
      [...titles, nowS()],
    );
  }

  String? _pref(String name) => q(db, 'SELECT value FROM pref WHERE name = ?', [name]).firstOrNull?['value'] as String?;

  void vote(List<String> teamKeys, String itemId, int value) {
    for (final t in teamKeys) {
      db.execute(
        'INSERT INTO feed_vote (team, item_id, vote, at) VALUES (?, ?, ?, ?) ON CONFLICT(team, item_id) DO UPDATE SET vote = excluded.vote + feed_vote.vote, at = excluded.at',
        [t, itemId, value, nowS()],
      );
    }
  }
}
