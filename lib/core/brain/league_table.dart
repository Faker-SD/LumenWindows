import 'dart:convert';

import 'match_parse.dart' show asList, asMap, asMaps, asText;

/// One team's line in a competition's table, with its last results and its
/// next opponent read from the competition's games.
class TableLine {
  const TableLine({
    required this.rank,
    required this.id,
    required this.team,
    this.logo,
    required this.played,
    required this.won,
    required this.drawn,
    required this.lost,
    required this.goalsFor,
    required this.goalsAgainst,
    required this.points,
    this.zone,
    this.form = const [],
    this.next,
    this.nextLogo,
  });
  final int rank;
  final String id;
  final String team;
  final String? logo;
  final int played;
  final int won;
  final int drawn;
  final int lost;
  final int goalsFor;
  final int goalsAgainst;
  final int points;

  /// The color of the place this rank leads to, as ESPN gives it: `#81D6AC`.
  final String? zone;

  /// The last results, oldest first: W, D or L.
  final List<String> form;
  final String? next;
  final String? nextLogo;

  int get difference => goalsFor - goalsAgainst;
}

class TableGroup {
  const TableGroup(this.title, this.lines, this.zones);
  final String title;
  final List<TableLine> lines;

  /// What each color stands for, in the order met down the table.
  final List<({String color, String label})> zones;
}

const _formGames = 5;

int _stat(Map<dynamic, dynamic> stats, String name) => (stats[name] as num?)?.round() ?? 0;

/// A competition's table from ESPN's standings reply, with form and next
/// games from its scoreboard replies over the season, when those came too. Null when
/// the reply holds no table.
List<TableGroup>? readLeagueTable(String standings, [List<DayGame> found = const []]) {
  final Object? root;
  try {
    root = jsonDecode(standings);
  } on FormatException {
    return null;
  }
  // A game can come in two days' replies; it counts once.
  final seen = <String>{};
  final games = found.where((x) => x.id.isEmpty || seen.add(x.id)).toList()..sort((a, b) => a.at.compareTo(b.at));
  final top = asMap(root);
  final kids = asMaps(top['children']);
  final out = <TableGroup>[];
  for (final g in kids.isEmpty ? [top] : kids) {
    final entries = asMaps(asMap(g['standings'])['entries']);
    if (entries.isEmpty) continue;
    final lines = <TableLine>[];
    final zones = <({String color, String label})>[];
    for (final e in entries) {
      final team = asMap(e['team']);
      final id = asText(team['id']) ?? '';
      final stats = {for (final s in asMaps(e['stats'])) asText(s['name']) ?? asText(s['type']) ?? '': s['value']};
      final note = asMap(e['note']);
      final color = asText(note['color']);
      final label = asText(note['description']);
      if (color != null && label != null && !zones.any((z) => z.color == color)) zones.add((color: color, label: label));
      final mine = [for (final x in games) if (x.home == id || x.away == id) x];
      final done = [for (final x in mine) if (x.done) x];
      final next = mine.where((x) => !x.done).firstOrNull;
      lines.add(
        TableLine(
          rank: _stat(stats, 'rank'),
          id: id,
          team: asText(team['displayName']) ?? asText(team['name']) ?? '',
          logo: asText(asMaps(team['logos']).firstOrNull?['href']) ?? asText(team['logo']),
          played: _stat(stats, 'gamesPlayed'),
          won: _stat(stats, 'wins'),
          drawn: _stat(stats, 'ties'),
          lost: _stat(stats, 'losses'),
          goalsFor: _stat(stats, 'pointsFor'),
          goalsAgainst: _stat(stats, 'pointsAgainst'),
          points: _stat(stats, 'points'),
          zone: color,
          form: [for (final x in done.skip(done.length > _formGames ? done.length - _formGames : 0)) x.resultFor(id)],
          next: next == null ? null : (next.home == id ? next.awayName : next.homeName),
          nextLogo: next == null ? null : (next.home == id ? next.awayLogo : next.homeLogo),
        ),
      );
    }
    // ESPN does not always list a table in order.
    lines.sort((a, b) => a.rank == 0 || b.rank == 0 ? b.points.compareTo(a.points) : a.rank.compareTo(b.rank));
    out.add(TableGroup(asText(g['name']) ?? asText(g['abbreviation']) ?? '', lines, zones));
  }
  return out.isEmpty ? null : out;
}

/// One game from a day's scoreboard, cut down to what the table needs, so a
/// finished day can be kept on disk and not asked for again.
class DayGame {
  const DayGame(this.id, this.at, this.done, this.home, this.away, this.homeName, this.awayName, this.homeLogo, this.awayLogo, this.homeScore, this.awayScore);
  final String id;
  final String at;
  final bool done;
  final String home;
  final String away;
  final String homeName;
  final String awayName;
  final String? homeLogo;
  final String? awayLogo;
  final int? homeScore;
  final int? awayScore;

  Map<String, Object?> toJson() => {'id': id, 'at': at, 'done': done, 'h': home, 'a': away, 'hn': homeName, 'an': awayName, 'hl': homeLogo, 'al': awayLogo, 'hs': homeScore, 'as': awayScore};

  static DayGame? fromJson(Object? j) {
    final m = asMap(j);
    if (m.isEmpty) return null;
    return DayGame('${m['id'] ?? ''}', '${m['at'] ?? ''}', m['done'] == true, '${m['h'] ?? ''}', '${m['a'] ?? ''}', '${m['hn'] ?? ''}', '${m['an'] ?? ''}', m['hl'] as String?, m['al'] as String?, m['hs'] as int?, m['as'] as int?);
  }

  String resultFor(String id) {
    final own = id == home ? homeScore : awayScore;
    final their = id == home ? awayScore : homeScore;
    if (own == null || their == null) return '';
    return own > their ? 'W' : (own == their ? 'D' : 'L');
  }
}

/// A day's games from its scoreboard reply, oldest first. Games being played
/// are left out: they are neither a result nor still to come.
List<DayGame> dayGames(String board) {
  final Object? root;
  try {
    root = jsonDecode(board);
  } on FormatException {
    return const [];
  }
  final out = <DayGame>[];
  for (final e in asMaps(asMap(root)['events'])) {
    final c = asMaps(e['competitions']).firstOrNull ?? const {};
    final sides = asMaps(c['competitors']);
    final home = sides.where((x) => x['homeAway'] == 'home').firstOrNull ?? sides.firstOrNull;
    final away = sides.where((x) => x['homeAway'] == 'away').firstOrNull ?? sides.skip(1).firstOrNull;
    if (home == null || away == null) continue;
    final state = asText(asMap(asMap(c['status'] ?? e['status'])['type'])['state']);
    if (state == 'in') continue;
    String id(Map<dynamic, dynamic> x) => asText(x['id']) ?? asText(asMap(x['team'])['id']) ?? '';
    String name(Map<dynamic, dynamic> x) => asText(asMap(x['team'])['displayName']) ?? '';
    String? logo(Map<dynamic, dynamic> x) => asText(asMap(x['team'])['logo']) ?? asText(asMaps(asMap(x['team'])['logos']).firstOrNull?['href']);
    int? score(Map<dynamic, dynamic> x) => int.tryParse(asText(x['score']) ?? asText(asMap(x['score'])['displayValue']) ?? '');
    out.add(DayGame(asText(e['id']) ?? '', asText(e['date']) ?? '', state == 'post', id(home), id(away), name(home), name(away), logo(home), logo(away), score(home), score(away)));
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// The days of a competition's season that have games, from the calendar in
/// any of its scoreboard replies, as `YYYYMMDD`, in order. Leagues list the
/// days themselves; cups such as the Champions League list rounds, each with
/// its matchdays as short stretches from a start to an end day.
List<String> seasonDays(String board) {
  final Object? root;
  try {
    root = jsonDecode(board);
  } on FormatException {
    return const [];
  }
  final out = <String>{};
  void read(Object? c) {
    if (c is String) {
      final d = _dayOf(c);
      if (d != null) out.add(_key(d));
      return;
    }
    final m = asMap(c);
    final kids = asList(m['entries']);
    if (kids.isNotEmpty) {
      kids.forEach(read);
      return;
    }
    final from = _dayOf(asText(m['startDate']) ?? '');
    final to = _dayOf(asText(m['endDate']) ?? '') ?? from;
    // A matchday spans a few days; a stretch as long as a season says nothing.
    if (from == null || to == null || to.difference(from).inDays > _longestRound) return;
    for (var d = from; !d.isAfter(to); d = d.add(const Duration(days: 1))) {
      out.add(_key(d));
    }
  }

  for (final league in asMaps(asMap(root)['leagues'])) {
    asList(league['calendar']).forEach(read);
  }
  return out.toList()..sort();
}

const _longestRound = 7;

DateTime? _dayOf(String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  return m == null ? null : DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

String _key(DateTime d) => '${d.year}${'${d.month}'.padLeft(2, '0')}${'${d.day}'.padLeft(2, '0')}';
