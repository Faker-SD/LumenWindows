import 'dart:convert';

import 'match_box.dart';
import 'match_field.dart';
import 'match_lineups.dart';
import 'match_model.dart';
import 'match_stat_names.dart';

// Feed replies change shape between sports and between game states, so nothing
// here casts. A section that can't be read comes back empty and the others stay.

Map<dynamic, dynamic> asMap(Object? v) => v is Map ? v : const {};
List<dynamic> asList(Object? v) => v is List ? v : const [];
List<Map<dynamic, dynamic>> asMaps(Object? v) => asList(v).whereType<Map<dynamic, dynamic>>().toList();

String? asText(Object? v) {
  if (v == null) return null;
  final t = '$v'.trim();
  return t.isEmpty ? null : t;
}

int? asTime(Object? iso) {
  final t = DateTime.tryParse('$iso');
  return t == null ? null : t.millisecondsSinceEpoch ~/ 1000;
}

T _safe<T>(T Function() read, T empty) {
  try {
    return read();
  } catch (_) {
    return empty;
  }
}

/// "Rushing Touchdown" becomes "Rushing touchdown". Acronyms keep their capitals.
String sentence(String s) {
  if (s.trim().isEmpty) return '';
  final words = s.trim().split(RegExp(r'\s+'));
  return [
    for (var i = 0; i < words.length; i++)
      i == 0
          ? (words[i].length > 3 && words[i] == words[i].toUpperCase() ? '${words[i][0]}${words[i].substring(1).toLowerCase()}' : '${words[i][0].toUpperCase()}${words[i].substring(1)}')
          : (words[i].contains(RegExp(r'^[A-Z0-9%]+$')) ? words[i] : words[i].toLowerCase()),
  ].join(' ');
}

// A row keeps at most this many points; the chart is a few hundred pixels wide.
const _winPoints = 120;
const _winAtLeast = 5;
// Basketball has over a hundred baskets, so only the latest are key moments.
const _manyPlays = 30;
const _latestPlays = 12;
const _meetingsMost = 5;
const _genericStats = 8;
const _tableRows = 6;
const _leaderKinds = 4;
const _standingColumns = 6;

class _Columns {
  const _Columns(this.title, this.labels, {this.sortBy});
  final String title;
  final List<String> labels;
  final String? sortBy;
}

// Which player tables to show, and the few columns that say the most.
const _tables = {
  '': _Columns('Players', ['MIN', 'PTS', 'REB', 'AST', 'FG', '3PT'], sortBy: 'PTS'),
  'passing': _Columns('Passing', ['C/ATT', 'YDS', 'TD', 'INT']),
  'rushing': _Columns('Rushing', ['CAR', 'YDS', 'TD']),
  'receiving': _Columns('Receiving', ['REC', 'YDS', 'TD']),
  'forwards': _Columns('Forwards', ['G', 'A', 'SOG', 'TOI'], sortBy: 'G'),
  'defenses': _Columns('Defense', ['G', 'A', 'SOG', 'TOI'], sortBy: 'TOI'),
  'goalies': _Columns('Goalies', ['SA', 'SV', 'SV%', 'TOI']),
  'batting': _Columns('Batting', ['H-AB', 'R', 'HR', 'RBI', 'BB']),
  'pitching': _Columns('Pitching', ['IP', 'H', 'R', 'ER', 'K']),
};

// A record, not a quantity, so a bar would say nothing.
const _notBars = {'Last Ten Games'};

const _standingStats = ['gamesPlayed', 'wins', 'ties', 'losses', 'otLosses', 'pointDifferential', 'points', 'winPercent', 'gamesBehind', 'streak', 'overall', 'vs. Conf.'];
const _standingLabels = {'overall': 'Overall', 'vs. Conf.': 'Conf', 'points': 'Pts'};

/// A number from a stat as printed: "31-76" is 31, "23/32" is 23 and "27:50" is
/// counted in seconds, so both teams' possession compares fairly.
double? statNumber(String s) {
  final time = RegExp(r'^(\d+):(\d+)$').firstMatch(s);
  if (time != null) return int.parse(time[1]!) * 60.0 + int.parse(time[2]!);
  final n = RegExp(r'^[+-]?\d*\.?\d+').firstMatch(s);
  return n == null ? null : double.tryParse(n[0]!);
}

class _Sides {
  _Sides(this.byId, this.names);
  final Map<String, String> byId;
  final Map<String, String> names;
  String? of(Object? team) => byId['${asMap(team)['id']}'];
}

_Sides _sidesOf(Map<dynamic, dynamic> json, Map<dynamic, dynamic> comp) {
  final byId = <String, String>{};
  final names = <String, String>{};
  for (final c in [...asMaps(comp['competitors']), ...asMaps(asMap(json['boxscore'])['teams'])]) {
    final side = asText(c['homeAway']);
    final team = asMap(c['team']);
    final id = asText(team['id']) ?? asText(c['id']);
    if (side == null || id == null) continue;
    byId[id] = side;
    names[side] = asText(team['displayName']) ?? names[side] ?? '';
  }
  return _Sides(byId, names);
}

String? _clock(Object? c) => asText(asMap(c)['displayValue']);

String _period(Map<dynamic, dynamic> p, String sport) {
  final shown = asText(p['displayValue']);
  final half = asText(p['type']);
  if (half == 'Top' || half == 'Bottom') return '$half ${(shown ?? '${p['number']}').replaceFirst(' Inning', '')}';
  final quarter = RegExp(r'^(\d)\w+ Quarter$').firstMatch(shown ?? '');
  if (quarter != null) return 'Q${quarter[1]}';
  if (shown != null) return shown;
  final n = asText(p['number']);
  return n == null ? '' : (sport == 'Football' ? 'Q$n' : 'Period $n');
}

Moment? _keyEvent(Map<dynamic, dynamic> e, _Sides sides) {
  final t = asMap(e['type']);
  final type = '${t['type'] ?? ''}';
  final text = asText(t['text']) ?? '';
  final goal = e['scoringPlay'] == true || type.endsWith('scored');
  final sub = type == 'substitution';
  final kind = goal ? 'score' : (type.contains('red-card') ? 'red' : (type.contains('yellow-card') ? 'yellow' : (type.startsWith('penalty') ? 'miss' : (sub ? 'sub' : null))));
  if (kind == null || text.isEmpty) return null;
  final people = [for (final p in asMaps(e['participants'])) ?asText(asMap(p['athlete'])['displayName'])];
  return Moment(
    when: e['shootout'] == true ? 'Pens' : (_clock(e['clock']) ?? ''),
    title: sentence(text.replaceAll(' - ', text.startsWith('Penalty') ? ' ' : ', ')),
    kind: kind,
    // A substitution names who came on, then who went off.
    who: people.firstOrNull,
    note: type.startsWith('goal') && people.length > 1 ? 'Assist from ${people[1]}' : (sub && people.length > 1 ? 'Replaces ${people[1]}' : null),
    side: sides.of(e['team']),
  );
}

String? _scoreAfter(Map<dynamic, dynamic> p) {
  final a = asText(p['awayScore']);
  final h = asText(p['homeScore']);
  return a == null || h == null ? null : '$a-$h';
}

Moment _scoringPlay(Map<dynamic, dynamic> p, _Sides sides, String sport) {
  final text = asText(asMap(p['alternativeType'])['text']) ?? asText(asMap(p['type'])['text']) ?? 'Score';
  final clock = _clock(p['clock']);
  final when = [_period(asMap(p['period']), sport), ?clock].where((s) => s.isNotEmpty).join(' ');
  return Moment(when: when, title: sentence(text), note: asText(p['text']), side: sides.of(p['team']), score: _scoreAfter(p), period: periodName(asMap(p['period']), sport), clock: clock);
}

Moment? _detail(Map<dynamic, dynamic> d, _Sides sides) {
  final text = (asText(asMap(d['type'])['text']) ?? '').toLowerCase();
  final red = text.contains('red card');
  final yellow = text.contains('yellow card');
  if (!red && !yellow && !text.contains('try') && !text.contains('drop goal') && !text.contains('penalty')) return null;
  final people = [
    for (final p in asMaps(d['participants'])) ?asText(asMap(p['athlete'])['displayName']),
    for (final a in asMaps(d['athletesInvolved'])) ?asText(a['displayName']),
  ];
  return Moment(when: _clock(d['clock']) ?? '', title: sentence(text), kind: red ? 'red' : (yellow ? 'yellow' : 'score'), who: people.firstOrNull, side: sides.of(d['team']), score: _scoreAfter(d));
}

(List<Moment>, String) _moments(Map<dynamic, dynamic> json, Map<dynamic, dynamic> comp, _Sides sides, String sport) {
  final key = [for (final e in asMaps(json['keyEvents'])) ?_keyEvent(e, sides)];
  if (key.isNotEmpty) return (key, 'Key moments');
  final scoring = asMaps(json['scoringPlays']);
  final plays = scoring.isNotEmpty ? scoring : asMaps(json['plays']).where((p) => p['scoringPlay'] == true).toList();
  if (plays.isNotEmpty) {
    final many = plays.length > _manyPlays;
    final keep = many ? plays.sublist(plays.length - _latestPlays) : plays;
    return ([for (final p in keep) _scoringPlay(p, sides, sport)], many ? 'Latest scoring' : 'Scoring summary');
  }
  return ([for (final d in asMaps(comp['details'])) ?_detail(d, sides)], 'Key moments');
}

Map<String, Map<dynamic, dynamic>> _flatStats(Map<dynamic, dynamic> team) {
  final out = <String, Map<dynamic, dynamic>>{};
  for (final s in asMaps(team['statistics'])) {
    final group = asText(s['name']) ?? '';
    final inner = asMaps(s['stats']);
    if (inner.isEmpty) {
      out[group] = s;
    } else {
      for (final i in inner) {
        out['$group.${i['name']}'] = i;
      }
    }
  }
  return out;
}

StatPair? _pair(String name, String label, Map<dynamic, dynamic>? a, Map<dynamic, dynamic>? h) {
  var av = asText(a?['displayValue']);
  var hv = asText(h?['displayValue']);
  if (av == null || hv == null) return null;
  final x = statNumber(av);
  final y = statNumber(hv);
  if (x == null || y == null) return null;
  final share = x < 0 || y < 0 || x + y == 0 ? 0.5 : x / (x + y);
  if (name == 'possessionPct') {
    av = '$av%';
    hv = '$hv%';
  }
  return StatPair(label, av, hv, share, fewer: fewerBetter.contains(name));
}

// One stat from a side's list, by a key in [statNames]: `a|b` is whichever the
// reply has, `a+b` is the two shown as one, such as 1/4.
Map<dynamic, dynamic>? _statFor(Map<String, Map<dynamic, dynamic>> side, String key) {
  if (key.contains('+')) {
    final parts = [for (final k in key.split('+')) asText(side[k]?['displayValue'])];
    return parts.contains(null) ? null : {'displayValue': parts.join('/')};
  }
  for (final k in key.split('|')) {
    if (side[k] != null) return side[k];
  }
  return null;
}

List<StatPair> _teamStats(Map<dynamic, dynamic> json, String sport, {required bool before}) {
  final teams = asMaps(asMap(json['boxscore'])['teams']);
  final a = _flatStats(teams.where((t) => t['homeAway'] == 'away').firstOrNull ?? const {});
  final h = _flatStats(teams.where((t) => t['homeAway'] == 'home').firstOrNull ?? const {});
  final names = statNames[sport];
  // Before a game the same place holds season averages, under other names.
  if (!before && names != null) {
    return [for (final e in names.entries) ?_pair(e.key, e.value, _statFor(a, e.key), _statFor(h, e.key))];
  }
  final out = <StatPair>[];
  for (final e in a.entries) {
    final label = asText(e.value['label']);
    if (label == null || _notBars.contains(e.key) || !h.containsKey(e.key) || out.length == _genericStats) continue;
    final p = _pair(e.key, sentence(label), e.value, h[e.key]);
    if (p != null) out.add(p);
  }
  return out;
}

List<PlayerTable> _playerTables(Map<dynamic, dynamic> json, _Sides sides) {
  final out = <PlayerTable>[];
  for (final t in asMaps(asMap(json['boxscore'])['players'])) {
    final side = sides.of(t['team']);
    if (side == null) continue;
    for (final group in asMaps(t['statistics'])) {
      final spec = _tables[asText(group['name']) ?? asText(group['type']) ?? ''];
      final labels = asList(group['labels']).map((l) => '$l').toList();
      if (spec == null || labels.isEmpty) continue;
      final at = [for (final l in spec.labels) labels.indexOf(l)];
      final sortAt = spec.sortBy == null ? -1 : labels.indexOf(spec.sortBy!);
      final people = asMaps(group['athletes']).where((a) => a['didNotPlay'] != true && asList(a['stats']).length == labels.length).toList();
      if (sortAt >= 0) {
        double value(Map<dynamic, dynamic> a) => statNumber('${asList(a['stats'])[sortAt]}') ?? -1;
        people.sort((a, b) => value(b).compareTo(value(a)));
      }
      final rows = [
        for (final a in people.take(_tableRows))
          PlayerRow(
            asText(asMap(a['athlete'])['shortName']) ?? asText(asMap(a['athlete'])['displayName']) ?? '',
            [for (final i in at) i < 0 ? '' : '${asList(a['stats'])[i]}'],
          ),
      ];
      if (rows.isNotEmpty) out.add(PlayerTable(side: side, title: spec.title, columns: spec.labels, rows: rows));
    }
  }
  return out;
}

List<Leader> _leaders(Map<dynamic, dynamic> json, _Sides sides) {
  final out = <Leader>[];
  for (final t in asMaps(json['leaders'])) {
    final side = sides.of(t['team']);
    if (side == null) continue;
    for (final kind in asMaps(t['leaders']).take(_leaderKinds)) {
      final top = asMaps(kind['leaders']).firstOrNull;
      final name = asText(asMap(top?['athlete'])['displayName']);
      final value = asText(top?['displayValue']);
      final category = asText(kind['displayName']);
      if (name != null && value != null && category != null) out.add(Leader(side: side, category: sentence(category), name: name, value: value));
    }
  }
  return out;
}

List<StandingGroup> _standings(Map<dynamic, dynamic> json, _Sides sides) {
  final out = <StandingGroup>[];
  for (final g in asMaps(asMap(json['standings'])['groups'])) {
    final entries = asMaps(asMap(g['standings'])['entries']);
    if (entries.isEmpty || asMaps(entries.first['stats']).isEmpty) continue;
    final first = {for (final s in asMaps(entries.first['stats'])) '${s['name']}': s};
    final names = _standingStats.where(first.containsKey).take(_standingColumns).toList();
    if (names.isEmpty) continue;
    final rows = <StandingRow>[];
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final stats = {for (final s in asMaps(e['stats'])) '${s['name']}': asText(s['displayValue']) ?? ''};
      rows.add(
        StandingRow(
          rank: i + 1,
          team: asText(e['team']) ?? '',
          logo: asText(asMaps(e['logo']).firstOrNull?['href']),
          values: [for (final n in names) stats[n] ?? ''],
          mine: sides.byId.containsKey(asText(e['id'])),
        ),
      );
    }
    out.add(
      StandingGroup(
        title: (asText(g['header']) ?? '').replaceFirst(RegExp(r'\s*Standings$'), ''),
        columns: [for (final n in names) _standingLabels[n] ?? asText(first[n]?['abbreviation']) ?? n],
        // The whole competition, with both teams marked.
        rows: rows,
      ),
    );
  }
  return out;
}

FormGame _formGame(Map<dynamic, dynamic> e, String? teamId) {
  final home = asText(e['homeTeamId']) == teamId;
  final own = asText(e[home ? 'homeTeamScore' : 'awayTeamScore']);
  final opp = asText(e[home ? 'awayTeamScore' : 'homeTeamScore']);
  return FormGame(
    id: '${e['id']}',
    result: asText(e['gameResult']) ?? '',
    opponent: asText(asMap(e['opponent'])['displayName']) ?? '',
    home: home,
    score: own == null || opp == null ? asText(e['score']) : '$own-$opp',
    at: asTime(e['gameDate']),
  );
}

List<TeamForm> _form(Map<dynamic, dynamic> json, _Sides sides) {
  final out = <TeamForm>[];
  for (final t in asMaps(json['lastFiveGames'])) {
    final team = asMap(t['team']);
    final side = sides.of(team);
    final games = [for (final e in asMaps(t['events'])) if (asText(e['gameResult']) != null) _formGame(e, asText(team['id']))];
    games.sort((a, b) => (b.at ?? 0).compareTo(a.at ?? 0));
    if (side != null && games.isNotEmpty) out.add(TeamForm(side: side, team: asText(team['displayName']) ?? '', games: games));
  }
  out.sort((a, b) => a.side.compareTo(b.side));
  return out;
}

List<Meeting> _meetings(Map<dynamic, dynamic> json) {
  final seen = <String, Meeting>{};
  for (final s in asMaps(json['seasonseries'])) {
    for (final e in asMaps(s['events'])) {
      if (asMap(e['statusType'])['state'] != 'post') continue;
      final c = asMaps(e['competitors']);
      final a = c.where((x) => x['homeAway'] == 'away').firstOrNull;
      final h = c.where((x) => x['homeAway'] == 'home').firstOrNull;
      final as = asText(a?['score']);
      final hs = asText(h?['score']);
      if (as == null || hs == null) continue;
      String name(Map<dynamic, dynamic>? x) => asText(asMap(x?['team'])['displayName']) ?? '';
      seen['${e['id']}'] = Meeting(id: '${e['id']}', away: name(a), home: name(h), awayScore: as, homeScore: hs, at: asTime(e['date']));
    }
  }
  final first = asMaps(json['headToHeadGames']).firstOrNull;
  if (first != null) {
    final team = asMap(first['team']);
    for (final e in asMaps(first['events'])) {
      final as = asText(e['awayTeamScore']);
      final hs = asText(e['homeTeamScore']);
      if (as == null || hs == null) continue;
      final own = asText(team['displayName']) ?? '';
      final opp = asText(asMap(e['opponent'])['displayName']) ?? '';
      final isHome = asText(e['homeTeamId']) == asText(team['id']);
      seen.putIfAbsent('${e['id']}', () => Meeting(id: '${e['id']}', away: isHome ? opp : own, home: isHome ? own : opp, awayScore: as, homeScore: hs, at: asTime(e['gameDate'])));
    }
  }
  final list = seen.values.toList()..sort((a, b) => (b.at ?? 0).compareTo(a.at ?? 0));
  return list.take(_meetingsMost).toList();
}

List<double> _win(Map<dynamic, dynamic> json) {
  final all = [for (final p in asMaps(json['winprobability'])) if (p['homeWinPercentage'] is num) (p['homeWinPercentage'] as num).toDouble()];
  if (all.length < _winAtLeast) return const [];
  if (all.length <= _winPoints) return all;
  final step = (all.length - 1) / (_winPoints - 1);
  return [for (var i = 0; i < _winPoints; i++) all[(i * step).round()]];
}

/// Reads one `summary` reply. Every section is optional.
MatchData parseSummary(String body, String id, String sport) {
  final json = asMap(jsonDecode(body));
  final comp = asMaps(asMap(json['header'])['competitions']).firstOrNull ?? const {};
  final state = asText(asMap(asMap(comp['status'])['type'])['state']);
  final sides = _sidesOf(json, comp);
  final before = state == 'pre';
  final (moments, title) = _safe(() => _moments(json, comp, sides, sport), (const <Moment>[], 'Key moments'));
  // Soccer has its own lineups and timeline, and before a game nobody has played.
  final boxed = sport != 'Soccer' && !before;
  final box = boxed ? _safe(() => parseBox(json, sides.of, sport), const <PlayerTable>[]) : const <PlayerTable>[];
  final teams = asMaps(asMap(json['boxscore'])['teams']);
  String? teamStat(String side, String key) => asText(_flatStats(teams.where((t) => t['homeAway'] == side).firstOrNull ?? const {})[key]?['displayValue']);
  final stats = _safe(() => withSaves(_teamStats(json, sport, before: before), box, sport), const <StatPair>[]);
  return MatchData(
    id: id,
    state: state,
    moments: moments,
    momentsTitle: title,
    lineups: _safe(() => parseLineups(json), const []),
    beats: _safe(() => parseBeats(json), const []),
    stats: stats,
    statsTitle: before ? 'This season' : 'Team stats',
    tables: _safe(() => _playerTables(json, sides), const []),
    box: box,
    line: boxed ? _safe(() => parseLineScore(comp, sport, teamStat), null) : null,
    leaders: _safe(() => _leaders(json, sides), const []),
    winHome: _safe(() => _win(json), const []),
    standings: _safe(() => _standings(json, sides), const []),
    form: _safe(() => _form(json, sides), const []),
    meetings: _safe(() => _meetings(json), const []),
    series: _safe(() => asText(asMaps(json['seasonseries']).firstOrNull?['summary']), null),
  );
}

/// Reads whichever reply a sport uses. Null when it is not readable at all, so a
/// bad reply can't replace good data already on screen.
MatchData? readMatch(String sport, String body, String id) {
  try {
    return switch (sport) {
      'Tennis' => MatchData(id: id, ranks: parseRanks(body)),
      'Golf' => parseGolf(body, id),
      'Racing' => parseRacing(body, id),
      'Fighting' => parseFight(body, id),
      _ => parseSummary(body, id, sport),
    };
  } catch (_) {
    return null;
  }
}
