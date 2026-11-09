import 'match_model.dart';
import 'match_parse.dart';

// Box scores and line scores, read from the same `summary` reply as the rest of
// the match centre. Like the other readers, nothing here casts, and a part that
// can't be read comes back empty. These run in the parsing isolate, so they are
// plain top-level functions over plain data.

class _Box {
  const _Box(this.title, this.labels, {this.split = false});
  final String title;

  /// The columns worth showing, best first; a narrow screen keeps the first
  /// ones. `a|b` takes whichever of the two the reply has.
  final List<String> labels;

  /// Starters first, then the bench, then who did not play.
  final bool split;
}

const _boxes = {
  'Basketball': {
    '': _Box('Players', ['MIN', 'PTS', 'REB', 'AST', 'FG', '3PT', 'FT', 'STL', 'BLK', 'TO', 'PF', '+/-'], split: true),
  },
  'Football': {
    'passing': _Box('Passing', ['C/ATT', 'YDS', 'TD', 'INT', 'SACKS', 'QBR', 'RTG']),
    'rushing': _Box('Rushing', ['CAR', 'YDS', 'TD', 'AVG', 'LONG']),
    'receiving': _Box('Receiving', ['REC', 'YDS', 'TD', 'AVG', 'LONG', 'TGTS']),
    'defensive': _Box('Defense', ['TOT', 'SACKS', 'TFL', 'PD', 'SOLO', 'QB HTS', 'TD']),
    'interceptions': _Box('Interceptions', ['INT', 'YDS', 'TD']),
    'kicking': _Box('Kicking', ['FG', 'XP', 'PTS', 'LONG', 'PCT']),
    'punting': _Box('Punting', ['NO', 'YDS', 'AVG', 'In 20', 'LONG']),
  },
  'Hockey': {
    'forwards': _Box('Forwards', ['G', 'A', 'SOG|S', '+/-', 'TOI', 'HT', 'BS', 'PIM']),
    'defenses': _Box('Defense', ['G', 'A', 'SOG|S', '+/-', 'TOI', 'HT', 'BS', 'PIM']),
    'goalies': _Box('Goalies', ['SV', 'SA', 'GA', 'SV%', 'TOI']),
  },
  'Baseball': {
    'batting': _Box('Batting', ['AB', 'R', 'H', 'RBI', 'HR', 'BB', 'K', 'AVG']),
    'pitching': _Box('Pitching', ['IP', 'H', 'R', 'ER', 'BB', 'K', 'HR', 'PC-ST', 'ERA']),
  },
};

// A sport with no list above shows each group's first columns.
const _genericColumns = 8;

// How many periods make a game, when the reply doesn't say. Past these come
// overtimes; baseball's extra innings keep their numbers.
const _regulation = {'Basketball': 4, 'Football': 4, 'Hockey': 3, 'Baseball': 9};

const _ordinals = ['1st', '2nd', '3rd'];
String _ordinal(int n) => n >= 1 && n <= 3 ? _ordinals[n - 1] : '${n}th';

/// What a scoring summary calls a play's period: 2nd quarter, 3rd period, Top
/// of the 4th, Overtime. Null when the reply doesn't say.
String? periodName(Map<dynamic, dynamic> p, String sport) {
  final shown = asText(p['displayValue']);
  final half = asText(p['type']);
  final n = int.tryParse('${p['number']}');
  if (half == 'Top' || half == 'Bottom') {
    final inning = shown?.replaceFirst(RegExp(r'\s*Inning$'), '') ?? (n == null ? null : _ordinal(n));
    return inning == null ? null : '$half of the $inning';
  }
  final over = RegExp(r'^(\d*)\s*OT$').firstMatch(shown ?? '');
  if (over != null) return over[1]!.isEmpty || over[1] == '1' ? 'Overtime' : 'Overtime ${over[1]}';
  if (shown != null) return sentence(shown);
  if (n == null) return null;
  final noun = switch (sport) {
    'Football' || 'Basketball' => 'quarter',
    'Hockey' => 'period',
    _ => null,
  };
  if (noun == null) return 'Period $n';
  final reg = _regulation[sport]!;
  if (n <= reg) return '${_ordinal(n)} $noun';
  return n == reg + 1 ? 'Overtime' : 'Overtime ${n - reg}';
}

// "COACH'S DECISION" reads as Coach's decision.
String _reason(Map<dynamic, dynamic> a) {
  final r = asText(a['reason']);
  return r == null ? 'Did not play' : sentence(r.toLowerCase());
}

PlayerTable? _table(Map<dynamic, dynamic> group, List<String> labels, _Box spec, String side) {
  final columns = <String>[];
  final at = <int>[];
  for (final want in spec.labels) {
    for (final w in want.split('|')) {
      final i = labels.indexOf(w);
      if (i < 0) continue;
      columns.add(w);
      at.add(i);
      break;
    }
  }
  if (columns.isEmpty) return null;
  List<String> pick(List<dynamic> stats) => [for (final i in at) '${stats[i] ?? ''}'];
  final played = <PlayerRow>[];
  final out = <PlayerRow>[];
  for (final a in asMaps(group['athletes'])) {
    final who = asMap(a['athlete']);
    final name = asText(who['shortName']) ?? asText(who['displayName']);
    if (name == null) continue;
    final stats = asList(a['stats']);
    final position = asText(asMap(who['position'])['abbreviation']);
    if (a['didNotPlay'] != true && stats.length == labels.length) {
      played.add(PlayerRow(name, pick(stats), starter: a['starter'] == true, position: position));
    } else if (spec.split) {
      out.add(PlayerRow(name, const [], position: position, note: _reason(a)));
    }
  }
  if (played.isEmpty) return null;
  final starters = spec.split && played.any((r) => r.starter);
  final totals = asList(group['totals']);
  return PlayerTable(
    side: side,
    title: spec.title,
    columns: columns,
    // The feed already lists starters first; this keeps it so if it ever doesn't.
    rows: starters ? [...played.where((r) => r.starter), ...played.where((r) => !r.starter), ...out] : [...played, ...out],
    totals: totals.length == labels.length ? pick(totals) : null,
    split: starters,
  );
}

/// Every player's line for each team, as the reply's box score has it. Sports
/// listed above get their own tables and columns; any other sport gets each
/// group the reply has, with its first few columns.
List<PlayerTable> parseBox(Map<dynamic, dynamic> json, String? Function(Object? team) sideOf, String sport) {
  final specs = _boxes[sport];
  final out = <PlayerTable>[];
  for (final t in asMaps(asMap(json['boxscore'])['players'])) {
    final side = sideOf(t['team']);
    if (side == null) continue;
    for (final group in asMaps(t['statistics'])) {
      final labels = [for (final l in asList(group['labels'])) '$l'];
      if (labels.isEmpty) continue;
      final key = asText(group['name']) ?? asText(group['type']) ?? '';
      final title = asText(group['text']) ?? asText(group['displayName']) ?? (key.isEmpty ? 'Players' : sentence(key));
      final spec = specs == null ? _Box(title, labels.take(_genericColumns).toList()) : (specs[key] ?? (sport == 'Basketball' ? specs[''] : null));
      if (spec == null) continue;
      final table = _table(group, labels, spec, side);
      if (table != null) out.add(table);
    }
  }
  return out;
}

String? _figure(Object? v) {
  if (v is num) return v == v.roundToDouble() ? '${v.round()}' : '$v';
  return asText(v);
}

/// Scoring by quarter, period or inning, from the header's line scores, with
/// the total after it. Baseball adds hits and errors. Null when the reply has
/// no line for both teams.
LineScore? parseLineScore(Map<dynamic, dynamic> comp, String sport, String? Function(String side, String key) teamStat) {
  final baseball = sport == 'Baseball';
  final read = <(String, String, List<String>, List<String?>)>[];
  for (final c in asMaps(comp['competitors'])) {
    final side = asText(c['homeAway']);
    if (side == null) continue;
    final periods = [for (final l in asMaps(c['linescores'])) _figure(l['displayValue']) ?? _figure(l['value'])];
    if (periods.contains(null)) return null;
    final team = asMap(c['team']);
    final name = asText(team['abbreviation']) ?? asText(team['shortDisplayName']) ?? asText(team['displayName']) ?? '';
    final shown = periods.cast<String>();
    final sum = shown.fold<double>(0, (t, p) => t + (statNumber(p) ?? 0));
    final total = _figure(c['score']) ?? _figure(sum);
    final totals = baseball ? [total, _figure(c['hits']) ?? teamStat(side, 'batting.hits'), _figure(c['errors']) ?? teamStat(side, 'fielding.errors')] : [total];
    read.add((side, name, shown, totals));
  }
  if (read.length != 2 || read.every((r) => r.$3.isEmpty)) return null;
  final most = read.fold<int>(0, (m, r) => r.$3.length > m ? r.$3.length : m);
  final reg = int.tryParse('${asMap(asMap(comp['format'])['regulation'])['periods']}') ?? _regulation[sport];
  final heads = [
    for (var i = 0; i < most; i++)
      if (reg == null || baseball || i < reg) '${i + 1}' else (i - reg == 0 ? 'OT' : '${i - reg + 1}OT'),
  ];
  // Hits and errors show only when both teams have them.
  final full = read.every((r) => !r.$4.contains(null));
  final totalHeads = baseball && full ? const ['R', 'H', 'E'] : (baseball ? const ['R'] : const ['T']);
  final rows = [
    for (final (side, name, periods, totals) in read)
      LineRow(
        side: side,
        team: name,
        periods: [...periods, for (var i = periods.length; i < most; i++) ''],
        totals: [for (final t in totals.take(totalHeads.length)) t ?? ''],
      ),
  ]..sort((a, b) => a.side.compareTo(b.side));
  final unit = switch (sport) {
    'Baseball' => 'inning',
    'Basketball' when reg == 2 => 'half',
    'Basketball' || 'Football' => 'quarter',
    _ => 'period',
  };
  return LineScore(title: 'Scoring by $unit', heads: heads, totalHeads: totalHeads, rows: rows);
}

/// Hockey's saves, added up from each side's goalies, after the shots.
List<StatPair> withSaves(List<StatPair> stats, List<PlayerTable> box, String sport) {
  if (sport != 'Hockey' || stats.any((s) => s.label == 'Saves')) return stats;
  double? saves(String side) {
    double? sum;
    for (final t in box.where((t) => t.side == side && t.title == 'Goalies')) {
      final i = t.columns.indexOf('SV');
      if (i < 0) continue;
      for (final r in t.rows) {
        final n = i < r.values.length ? statNumber(r.values[i]) : null;
        if (n != null) sum = (sum ?? 0) + n;
      }
    }
    return sum;
  }

  final a = saves('away');
  final h = saves('home');
  if (a == null || h == null) return stats;
  final pair = StatPair('Saves', _figure(a)!, _figure(h)!, a + h == 0 ? 0.5 : a / (a + h));
  final at = stats.indexWhere((s) => s.label == 'Shots') + 1;
  return [...stats.take(at), pair, ...stats.skip(at)];
}
