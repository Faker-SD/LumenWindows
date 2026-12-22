import 'dart:convert';

import 'teams.dart';

// A tournament reply lists every match in it. Only these are worth keeping.
const _keepBehindS = 2 * 86400;
const _keepAheadS = 10 * 86400;

const gameColumns = ['id', 'league', 'sport', 'kind', 'event', 'round', 'draw', 'home', 'away', 'home_short', 'away_short', 'home_score', 'away_score', 'home_lines', 'away_lines', 'winner', 'leader', 'state', 'clock', 'start_at', 'end_at', 'networks', 'home_logo', 'away_logo', 'home_color', 'away_color'];

int? _time(Object? iso) {
  final t = DateTime.tryParse('$iso');
  return t == null ? null : t.millisecondsSinceEpoch ~/ 1000;
}

List<String> _networks(Map c) {
  final names = <String>{
    for (final b in (c['broadcasts'] as List? ?? const [])) ...((b as Map)['names'] as List? ?? const []).cast<String>(),
    for (final b in (c['geoBroadcasts'] as List? ?? const []))
      if (((b as Map)['media'] as Map?)?['shortName'] case final String n) n,
  };
  return names.toList();
}

// One set as printed: 7(4) when it went to a tiebreak.
String _set(Map l) {
  final v = (l['value'] as num?)?.toInt();
  final tie = (l['tiebreak'] as num?)?.toInt();
  return tie == null ? '${v ?? ''}' : '$v($tie)';
}

String? _lines(Map side) {
  final sets = (side['linescores'] as List? ?? const []).cast<Map>();
  return sets.isEmpty ? null : sets.map(_set).join(',');
}

String? _name(Map side) => (side['team'] as Map?)?['displayName'] as String? ?? (side['athlete'] as Map?)?['displayName'] as String? ?? (side['roster'] as Map?)?['displayName'] as String?;

String? _short(Map side) => (side['team'] as Map?)?['abbreviation'] as String? ?? (side['athlete'] as Map?)?['shortName'] as String?;

/// A team's main colour as the feed gives it, six hex digits, or null.
String? _color(Map side) {
  final c = (side['team'] as Map?)?['color'] as String?;
  return c != null && RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(c) ? c.toLowerCase() : null;
}

String? _logo(Map side) => (side['team'] as Map?)?['logo'] as String? ?? ((side['athlete'] as Map?)?['flag'] as Map?)?['href'] as String?;

String? _leader(List<Map> field, String state) {
  if (state == 'pre') return null;
  final first = field.where((c) => c['order'] == 1).firstOrNull;
  if (first == null) return null;
  final name = _name(first);
  final score = first['score'];
  return score is String && score.isNotEmpty ? '$name  $score' : name;
}

Map<String, Object?>? _row(League l, Map e, Map c, {required bool many, String? round, String? draw}) {
  final status = ((c['status'] ?? e['status']) as Map?) ?? const {};
  final type = (status['type'] as Map?) ?? const {};
  // a game put off or called off is 'off': kept over what was saved of it, on no board (the owner, 2026-12-22)
  final state = RegExp('POSTPONED|CANCEL').hasMatch('${type['name'] ?? ''}'.toUpperCase()) ? 'off' : '${type['state'] ?? 'pre'}';
  final sides = (c['competitors'] as List? ?? const []).cast<Map>();
  if (sides.isEmpty) return null;
  final team = sides.any((s) => s['team'] != null);
  final kind = sides.length == 2 ? (team ? 'team' : 'duel') : 'field';
  Map? side(String w, int order) => sides.where((s) => s['homeAway'] == w).firstOrNull ?? sides.where((s) => s['order'] == order).firstOrNull;
  final pair = sides.length == 2;
  final h = pair ? side('home', 1) : null;
  final a = pair ? side('away', 2) : null;
  final winner = h?['winner'] == true ? 'home' : (a?['winner'] == true ? 'away' : null);
  final homeScore = h?['score']?.toString();
  final awayScore = a?['score']?.toString();
  return {
    'id': '${l.name}:${many ? c['id'] : e['id']}',
    'league': l.name,
    'sport': l.sport,
    'kind': kind,
    'event': kind == 'team' ? null : e['name'],
    'round': round,
    'draw': draw,
    'home': h == null ? null : _name(h),
    'away': a == null ? null : _name(a),
    'home_short': h == null ? null : _short(h),
    'away_short': a == null ? null : _short(a),
    'home_score': kind == 'team' ? homeScore : null,
    'away_score': kind == 'team' ? awayScore : null,
    'home_lines': kind == 'duel' && h != null ? _lines(h) : null,
    'away_lines': kind == 'duel' && a != null ? _lines(a) : null,
    'winner': winner,
    'leader': kind == 'field' ? _leader(sides, state) : null,
    'state': state,
    'clock': type['shortDetail'],
    'start_at': _time(c['date']) ?? _time(e['date']) ?? 0,
    'end_at': _time(e['endDate']),
    'networks': _networks(c).join(', '),
    'home_logo': h == null ? null : _logo(h),
    'away_logo': a == null ? null : _logo(a),
    'home_color': h == null ? null : _color(h),
    'away_color': a == null ? null : _color(a),
  };
}

/// Reads one scoreboard reply into `game` rows. Team games, tennis draws, fight
/// cards and race weekends share a table but not a shape. Pure, so a big
/// tournament reply can be read away from the UI isolate.
List<Map<String, Object?>> parseScoreboard(League l, String body, int now) {
  final json = jsonDecode(body) as Map<String, dynamic>;
  final out = <Map<String, Object?>>[];
  void add(Map<String, Object?>? r) {
    if (r == null) return;
    final at = r['start_at'] as int;
    // A match is over when it is over. Only a golf week or race weekend runs on.
    final end = r['kind'] == 'field' ? (r['end_at'] as int?) ?? at : at;
    if (end >= now - _keepBehindS && at <= now + _keepAheadS) out.add(r);
  }

  for (final e in (json['events'] as List? ?? const []).cast<Map>()) {
    final groups = (e['groupings'] as List? ?? const []).cast<Map>();
    for (final g in groups) {
      for (final c in (g['competitions'] as List? ?? const []).cast<Map>()) {
        add(_row(l, e, c, many: true, round: (c['round'] as Map?)?['displayName'] as String?, draw: (c['type'] as Map?)?['text'] as String?));
      }
    }
    final comps = (e['competitions'] as List? ?? const []).cast<Map>();
    for (final c in comps) {
      add(_row(l, e, c, many: comps.length > 1, round: ((c['round'] as Map?)?['displayName'] ?? (c['type'] as Map?)?['abbreviation']) as String?));
    }
  }
  return out;
}
