import 'match_model.dart';
import 'match_parse.dart';

// Lineups and the run of play, read from a game's summary reply. Like the rest
// of the parsing, nothing casts, and a part that can't be read comes back empty.

Map<String, String> _colors(Map<dynamic, dynamic> json) {
  final comp = asMaps(asMap(json['header'])['competitions']).firstOrNull ?? const {};
  return {
    for (final c in asMaps(comp['competitors']))
      if (asText(c['homeAway']) != null && asText(asMap(c['team'])['color']) != null) asText(c['homeAway'])!: asText(asMap(c['team'])['color'])!,
  };
}

int _stat(Map<dynamic, dynamic> p, String name) {
  for (final s in asMaps(p['stats'])) {
    if (s['name'] == name) return (num.tryParse('${s['value'] ?? s['displayValue']}') ?? 0).round();
  }
  return 0;
}

// The minute of a player's substitution, from their own list of plays.
String? _subAt(Map<dynamic, dynamic> p) {
  for (final play in asMaps(p['plays'])) {
    if (play['substitution'] == true) return asText(asMap(play['clock'])['displayValue']);
  }
  return null;
}

bool _played(Map<dynamic, dynamic> p, String flag) => asMaps(p['plays']).any((play) => play[flag] == true);

Player _player(Map<dynamic, dynamic> p) {
  final athlete = asMap(p['athlete']);
  return Player(
    asText(athlete['displayName']) ?? '',
    jersey: asText(p['jersey']),
    position: asText(asMap(p['position'])['abbreviation']),
    id: asText(athlete['id']),
    place: int.tryParse('${p['formationPlace']}'),
    off: p['subbedOut'] == true ? _subAt(p) : null,
    on: p['subbedIn'] == true ? _subAt(p) : null,
    yellow: _stat(p, 'yellowCards') > 0 || _played(p, 'yellowCard'),
    red: _stat(p, 'redCards') > 0 || _played(p, 'redCard'),
    goals: _stat(p, 'totalGoals'),
  );
}

/// Each side's starters and bench, with the formation and the team's color.
List<Lineup> parseLineups(Map<dynamic, dynamic> json) {
  final colors = _colors(json);
  final out = <Lineup>[];
  for (final r in asMaps(json['rosters'])) {
    final side = asText(r['homeAway']);
    final list = asMaps(r['roster']);
    if (side == null || list.isEmpty) continue;
    int order(Map<dynamic, dynamic> p) => int.tryParse('${p['formationPlace'] ?? p['batOrder'] ?? p['jersey']}') ?? 99;
    final flagged = list.any((p) => p['starter'] == true);
    final sorted = [...list]..sort((a, b) => order(a).compareTo(order(b)));
    // Rugby replies flag nobody, but its first numbers are always the starters.
    final starters = flagged ? sorted.where((p) => p['starter'] == true).toList() : sorted.take(list.length <= 17 ? 13 : 15).toList();
    out.add(
      Lineup(
        side: side,
        team: asText(asMap(r['team'])['displayName']) ?? '',
        formation: asText(r['formation']),
        color: colors[side],
        starters: starters.map(_player).toList(),
        bench: sorted.where((p) => !starters.contains(p)).map(_player).toList(),
      ),
    );
  }
  out.sort((a, b) => a.side.compareTo(b.side));
  return out;
}

const _beatKinds = {
  'goal': 'goal',
  'penalty---scored': 'goal',
  'shot-on-target': 'onTarget',
  'shot-off-target': 'shot',
  'shot-blocked': 'shot',
  'shot-hit-woodwork': 'shot',
  'corner-awarded': 'corner',
};

/// The shots, corners and goals of each side through the game, from the
/// commentary, for the momentum chart. The commentary's clock is in seconds.
List<Beat> parseBeats(Map<dynamic, dynamic> json) {
  final comp = asMaps(asMap(json['header'])['competitions']).firstOrNull ?? const {};
  final sides = <String, String>{
    for (final c in asMaps(comp['competitors']))
      if (asText(asMap(c['team'])['displayName']) != null && asText(c['homeAway']) != null) asText(asMap(c['team'])['displayName'])!: asText(c['homeAway'])!,
  };
  final out = <Beat>[];
  for (final c in asMaps(json['commentary'])) {
    final play = asMap(c['play']);
    final kind = _beatKinds[asText(asMap(play['type'])['type'])];
    final side = sides[asText(asMap(play['team'])['displayName'])];
    final seconds = num.tryParse('${asMap(play['clock'])['value'] ?? asMap(c['time'])['value']}');
    if (kind == null || side == null || seconds == null) continue;
    out.add(Beat(seconds / 60, side, kind));
  }
  out.sort((a, b) => a.minute.compareTo(b.minute));
  return out;
}
