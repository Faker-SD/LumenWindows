import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/scoreboard.dart';
import 'package:vesper/core/brain/teams.dart';
import 'package:vesper/core/sources/tsdb_scores.dart';

// an hour ago, as the feed writes it: on now unless it says it ended
final _start = DateTime.now().toUtc().subtract(const Duration(hours: 1));
final _hourAgo = _start.toIso8601String().substring(0, 19);

void main() {
  const l = League('tsdb/5650', 'Saudi Super Cup', 'Soccer');
  String day(List<Map<String, Object?>> ev) => jsonEncode({'events': ev});
  Map<String, Object?> ev(String status, {String? hs, String? as, String? progress, String? when}) => {
        'idEvent': '2657267',
        'strEvent': 'Al-Ahli vs Al-Nassr',
        'strHomeTeam': 'Al-Ahli',
        'strAwayTeam': 'Al-Nassr',
        'strTimestamp': when ?? _hourAgo,
        'strStatus': status,
        'intHomeScore': hs,
        'intAwayScore': as,
        'strProgress': progress,
        'strHomeTeamBadge': 'https://r2.thesportsdb.com/a.png',
      };
  final at = DateTime.now().millisecondsSinceEpoch ~/ 1000;

  test('a game on, its score and minute, read as ESPN\'s', () {
    final rows = parseScoreboard(l, jsonEncode(tsdbAsEspn(day([ev('2H', hs: '1', as: '1', progress: '67')]))), at);
    expect(rows, hasLength(1));
    final r = rows.first;
    expect([r['home'], r['away'], r['home_score'], r['away_score'], r['state'], r['clock'], r['league']], ['Al-Ahli', 'Al-Nassr', '1', '1', 'in', "67'", 'Saudi Super Cup']);
    expect(r['start_at'], DateTime.parse('${_hourAgo}Z').millisecondsSinceEpoch ~/ 1000);
    expect(r['home_logo'], 'https://r2.thesportsdb.com/a.png');
  });

  test('before, over with a winner, and put off', () {
    expect(parseScoreboard(l, jsonEncode(tsdbAsEspn(day([ev('NS')]))), at).first['state'], 'pre');
    final over = parseScoreboard(l, jsonEncode(tsdbAsEspn(day([ev('FT', hs: '2', as: '1')]))), at).first;
    expect([over['state'], over['winner'], over['clock']], ['post', 'home', 'FT']);
    expect(parseScoreboard(l, jsonEncode(tsdbAsEspn(day([ev('Match Postponed')]))), at).first['state'], 'off');
  });

  test('nothing that day, or a reply that is not a list, reads as no games', () {
    expect(tsdbAsEspn('{"events":null}'), {'events': []});
    expect(isTsdb('tsdb/5650'), isTrue);
    expect(isTsdb('soccer/ksa.1'), isFalse);
  });

  test('a game the free feed left at the second half is over three hours after it began', () {
    final long = DateTime.now().toUtc().subtract(const Duration(hours: 4)).toIso8601String().substring(0, 19);
    final r = parseScoreboard(l, jsonEncode(tsdbAsEspn(day([ev('2H', hs: '2', as: '1', when: long)]))), at).first;
    expect([r['state'], r['clock'], r['winner'], r['home_short']], ['post', 'FT', 'home', 'AHL']);
  });
}
