import 'dart:convert';

import 'match_model.dart';
import 'match_parse.dart';

// Tennis, golf, racing and fights have no `summary` reply. Their detail is in the
// league scoreboard, already public and already in this shape.

// The feed lists a fight's last ten events, newest first. These are the fighting.
const _fightEvents = {'Takedown', 'Takedown Attempt', 'Knockdown', 'Submission Attempt', 'Reversal'};
const _winPrefix = 'Unofficial Winner ';
const _methods = {'Kotko': 'knockout', 'Decision': 'decision', 'Submission': 'submission'};
const _sessions = {'Qual': 'Qualifying', 'FP1': 'Practice 1', 'FP2': 'Practice 2', 'FP3': 'Practice 3', 'SR': 'Sprint', 'SS': 'Sprint qualifying'};

Iterable<Map<dynamic, dynamic>> _events(Map<dynamic, dynamic> json) => asMaps(json['events']);

/// The one competition a game row stands for, and the event around it. A race
/// weekend or fight card is known by the competition, a golf week by the event.
(Map<dynamic, dynamic>, Map<dynamic, dynamic>)? _find(Map<dynamic, dynamic> json, String id) {
  for (final e in _events(json)) {
    final comps = asMaps(e['competitions']);
    for (final c in comps) {
      if ('${c['id']}' == id) return (e, c);
    }
    if ('${e['id']}' == id && comps.isNotEmpty) return (e, comps.first);
  }
  return null;
}

String? _state(Map<dynamic, dynamic> c) => asText(asMap(asMap(c['status'])['type'])['state']);

String? _flag(Map<dynamic, dynamic> side) => asText(asMap(asMap(side['athlete'])['flag'])['href']);

String _name(Map<dynamic, dynamic> side) => asText(asMap(side['athlete'])['displayName']) ?? '';

int _order(Map<dynamic, dynamic> c) => c['order'] is num ? (c['order'] as num).toInt() : 1 << 20;

List<Map<dynamic, dynamic>> _ordered(Map<dynamic, dynamic> c) => asMaps(c['competitors'])..sort((a, b) => _order(a).compareTo(_order(b)));

/// A golf field in order, with ties marked the usual way: T2.
MatchData parseGolf(String body, String id) {
  final found = _find(asMap(jsonDecode(body)), id);
  if (found == null) return MatchData(id: id);
  final c = found.$2;
  final state = _state(c);
  final field = _ordered(c).where((p) => asText(p['score']) != null).toList();
  if (state == 'pre' || field.isEmpty) return MatchData(id: id, state: state);
  String score(int i) => '${field[i]['score']}';
  final rows = <BoardRow>[];
  var place = 1;
  for (var i = 0; i < field.length; i++) {
    if (i > 0 && score(i) != score(i - 1)) place = i + 1;
    final tied = (i > 0 && score(i) == score(i - 1)) || (i + 1 < field.length && score(i) == score(i + 1));
    // The round in progress is the last one with any score in it.
    final rounds = asMaps(field[i]['linescores']).where((r) => asText(r['displayValue']) != null).toList();
    final holes = asList(rounds.lastOrNull?['linescores']).length;
    rows.add(
      BoardRow(
        pos: tied ? 'T$place' : '$place',
        name: _name(field[i]),
        logo: _flag(field[i]),
        total: score(i),
        today: asText(rounds.lastOrNull?['displayValue']),
        thru: holes == 0 ? null : (holes >= 18 ? 'F' : '$holes'),
      ),
    );
  }
  return MatchData(id: id, state: state, board: Leaderboard(title: 'Leaderboard', rows: rows));
}

String _session(Map<dynamic, dynamic> c) {
  final t = asText(asMap(c['type'])['abbreviation']) ?? '';
  return _sessions[t] ?? t;
}

Leaderboard? _running(Map<dynamic, dynamic> c, {required bool earlier}) {
  final rows = [
    for (final (i, p) in _ordered(c).indexed) BoardRow(pos: '${i + 1}', name: _name(p), logo: _flag(p)),
  ];
  final done = earlier || _state(c) == 'post';
  return rows.isEmpty ? null : Leaderboard(title: done ? '${_session(c)} result' : 'Running order', rows: rows, earlier: earlier);
}

/// A racing session's order. Before a session starts its order means nothing, so
/// the last session to finish stands in: qualifying, on race day.
MatchData parseRacing(String body, String id) {
  final found = _find(asMap(jsonDecode(body)), id);
  if (found == null) return MatchData(id: id);
  final (event, c) = found;
  final state = _state(c);
  if (state != 'pre') return MatchData(id: id, state: state, board: _running(c, earlier: false));
  final done = asMaps(event['competitions']).where((x) => _state(x) == 'post').lastOrNull;
  return MatchData(id: id, state: state, board: done == null ? null : _running(done, earlier: true));
}

/// A bout: each fighter's record and how it went. The feed gives no times inside
/// a fight, so moments are counted rather than placed on a clock.
MatchData parseFight(String body, String id) {
  final found = _find(asMap(jsonDecode(body)), id);
  if (found == null) return MatchData(id: id);
  final c = found.$2;
  final state = _state(c);
  final records = <String, String>{};
  for (final side in asMaps(c['competitors'])) {
    final w = asText(side['homeAway']) ?? (side['order'] == 1 ? 'home' : 'away');
    final r = asText(asMaps(side['records']).firstOrNull?['summary']);
    if (r != null) records[w] = r;
  }
  final details = [for (final d in asMaps(c['details'])) ?asText(asMap(d['type'])['text'])];
  final count = <String, int>{};
  for (final d in details.reversed.where(_fightEvents.contains)) {
    count.update(d, (n) => n + 1, ifAbsent: () => 1);
  }
  final won = details.where((d) => d.startsWith(_winPrefix)).firstOrNull?.substring(_winPrefix.length);
  final how = _methods[won] ?? won?.toLowerCase();
  final status = asMap(c['status']);
  final moments = [
    for (final e in count.entries) Moment(when: '', title: sentence(e.key), kind: 'other', note: e.value > 1 ? '${e.value} times' : null),
    if (state == 'post' && status['period'] != null)
      Moment(when: 'R${status['period']} ${asText(status['displayClock']) ?? ''}'.trim(), title: how == null ? 'Ended' : 'Ended by $how', kind: 'other'),
  ];
  return MatchData(id: id, state: state, records: records, moments: moments, momentsTitle: 'End of the fight');
}

/// World rankings by player name.
Map<String, int> parseRanks(String body) {
  final list = asMaps(asMap(jsonDecode(body))['rankings']).firstOrNull;
  return {
    for (final r in asMaps(list?['ranks']))
      if (asText(asMap(r['athlete'])['displayName']) case final String name)
        if (r['current'] is num) name: (r['current'] as num).toInt(),
  };
}
