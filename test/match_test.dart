import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/match_field.dart';
import 'package:vesper/core/brain/match_parse.dart';
import 'package:vesper/core/data/match_data.dart';
import 'package:vesper/core/db.dart';

import 'match_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reading a summary', () {
    test('soccer moments keep goals, cards and substitutions and drop the rest', () {
      final m = fullMatch();
      expect(m.moments.map((x) => x.title), ['Goal', 'Yellow card', 'Red card', 'Substitution', 'Penalty scored', 'Penalty saved']);
      expect(m.moments.map((x) => x.kind), ['score', 'yellow', 'red', 'sub', 'score', 'miss']);
      expect(m.moments.first.who, 'Palmer');
      expect(m.moments.first.note, 'Assist from Lavia');
      expect(m.moments[3].who, 'Neto', reason: 'who came on');
      expect(m.moments[3].note, 'Replaces Sancho');
      expect(m.moments[1].side, 'away');
    });

    test('lineups come away first, starters in order, bench apart', () {
      final m = fullMatch();
      expect(m.lineups.map((l) => l.side), ['away', 'home']);
      final home = m.lineups[1];
      expect(home.formation, '4-2-3-1');
      expect(home.starters.map((p) => p.name), ['Sanchez', 'Palmer']);
      expect(home.bench.map((p) => p.name), ['Sub']);
    });

    test('team stats follow the sport list, with away on the left', () {
      final m = fullMatch();
      expect(m.stats.map((s) => s.label), ['Possession', 'Shots', 'Corners']);
      expect(m.stats[0].away, '40%');
      expect(m.stats[0].home, '60%');
      expect(m.stats[0].awayShare, closeTo(0.4, 0.001));
      expect(m.stats[2].awayShare, 0.5, reason: 'nothing to split still draws an even bar');
    });

    test('the whole table shows, with both teams marked', () {
      final g = fullMatch().standings.single;
      expect(g.title, 'Premier League');
      expect(g.columns, ['W', 'Pts']);
      expect(g.rows.map((r) => r.rank), [for (var i = 1; i <= 12; i++) i]);
      expect(g.rows.where((r) => r.mine).map((r) => r.rank), [1, 12]);
      expect(g.rows.first.logo, 'http://example.test/1.png');
    });

    test('form reads newest first with the score from the team\'s side', () {
      final t = fullMatch().form.single;
      expect(t.side, 'home');
      expect(t.games.map((g) => g.id), ['500', '78', '77']);
      expect(t.games[1].score, '1-3');
      expect(t.games[1].home, isFalse);
    });

    test('head to head counts finished games only', () {
      final m = fullMatch();
      expect(m.meetings.map((x) => x.id), ['500']);
      expect(m.meetings.single.awayScore, '0');
      expect(m.series, 'Chelsea leads series 1-0');
    });

    test('basketball keeps only the latest baskets, and thins win chances', () {
      final json = {
        'header': header('in'),
        'plays': [
          for (var i = 0; i < 40; i++)
            {
              'scoringPlay': true,
              'type': {'text': 'Jump Shot'},
              'text': 'Shot $i',
              'awayScore': i,
              'homeScore': 0,
              'period': {'number': 1, 'displayValue': '1st Quarter'},
              'clock': {'displayValue': '10:36'},
              'team': {'id': '2'},
            },
          {'scoringPlay': false, 'text': 'A miss'},
        ],
        'winprobability': [
          for (var i = 0; i < 500; i++) {'homeWinPercentage': i / 499},
        ],
      };
      final m = parseSummary(jsonEncode(json), '1', 'Basketball');
      expect(m.moments, hasLength(12));
      expect(m.momentsTitle, 'Latest scoring');
      expect(m.moments.last.note, 'Shot 39');
      expect(m.moments.last.when, 'Q1 10:36');
      expect(m.moments.last.score, '39-0');
      expect(m.winHome, hasLength(120));
      expect(m.winHome.first, 0);
      expect(m.winHome.last, 1);
    });

    test('a couple of win chances are not a chart', () {
      final m = parseSummary(
        jsonEncode({
          'winprobability': [
            {'homeWinPercentage': 0.5},
            {'homeWinPercentage': 0.6},
          ],
        }),
        '1',
        'Football',
      );
      expect(m.winHome, isEmpty);
    });

    test('player tables pick the columns that matter and rank by them', () {
      final json = {
        'header': header('post'),
        'boxscore': {
          'players': [
            {
              'team': {'id': '2'},
              'statistics': [
                {
                  'labels': ['MIN', 'PTS', 'FG', '3PT', 'REB', 'AST', 'PF'],
                  'athletes': [
                    {
                      'athlete': {'shortName': 'A. Low'},
                      'stats': ['30', '4', '1-5', '0-1', '2', '1', '3'],
                    },
                    {
                      'athlete': {'shortName': 'B. High'},
                      'stats': ['34', '31', '9-15', '3-6', '7', '5', '1'],
                    },
                    {
                      'athlete': {'shortName': 'C. Out'},
                      'didNotPlay': true,
                      'stats': const <String>[],
                    },
                  ],
                },
              ],
            },
          ],
        },
      };
      final t = parseSummary(jsonEncode(json), '1', 'Basketball').tables.single;
      expect(t.side, 'away');
      expect(t.columns, ['MIN', 'PTS', 'REB', 'AST', 'FG', '3PT']);
      expect(t.rows.map((r) => r.name), ['B. High', 'A. Low']);
      expect(t.rows.first.values, ['34', '31', '7', '5', '9-15', '3-6']);
    });

    test('football scoring plays carry the running score, away first', () {
      final json = {
        'header': header('post'),
        'scoringPlays': [
          {
            'type': {'text': 'Rushing Touchdown'},
            'text': 'Run for 1 yd',
            'awayScore': 0,
            'homeScore': 7,
            'period': {'number': 1},
            'clock': {'displayValue': '1:50'},
            'team': {'id': '1'},
          },
        ],
      };
      final m = parseSummary(jsonEncode(json), '1', 'Football').moments.single;
      expect(m.title, 'Rushing touchdown');
      expect(m.when, 'Q1 1:50');
      expect(m.score, '0-7');
      expect(m.side, 'home');
    });

    test('a baseball scoring play says which half of which inning', () {
      final json = {
        'header': header('post'),
        'plays': [
          {
            'scoringPlay': true,
            'type': {'text': 'Play Result'},
            'alternativeType': {'text': 'Single'},
            'period': {'type': 'Top', 'number': 2, 'displayValue': '2nd Inning'},
            'awayScore': 1,
            'homeScore': 0,
          },
        ],
      };
      final m = parseSummary(jsonEncode(json), '1', 'Baseball').moments.single;
      expect(m.title, 'Single');
      expect(m.when, 'Top 2nd');
    });

    test('rugby reads tries from the header and names starters by number', () {
      final head = header('post');
      ((head['competitions'] as List).first as Map)['details'] = [
        {
          'type': {'text': 'try'},
          'clock': {'displayValue': "3'"},
          'team': {'id': '2'},
          'awayScore': 5,
          'homeScore': 0,
          'participants': [
            {
              'athlete': {'displayName': 'Murley'},
            },
          ],
        },
        {
          'type': {'text': 'conversion'},
          'clock': {'displayValue': "4'"},
        },
        {
          'type': {'text': 'player substituted'},
          'clock': {'displayValue': "50'"},
        },
        {
          'type': {'text': 'yellow card'},
          'clock': {'displayValue': "23'"},
          'athletesInvolved': [
            {'displayName': 'Bradley'},
          ],
        },
      ];
      final json = {
        'header': head,
        'rosters': [
          {
            'homeAway': 'away',
            'team': {'displayName': 'Harlequins'},
            'roster': [for (var i = 23; i >= 1; i--) rosterPlayer('P$i', '$i', starter: false)],
          },
        ],
      };
      final m = parseSummary(jsonEncode(json), '1', 'Rugby');
      expect(m.moments.map((x) => x.title), ['Try', 'Yellow card']);
      expect(m.moments.first.who, 'Murley');
      expect(m.moments.first.score, '5-0');
      expect(m.moments[1].who, 'Bradley');
      final l = m.lineups.single;
      expect(l.starters, hasLength(15));
      expect(l.starters.first.name, 'P1');
      expect(l.bench.first.name, 'P16');
    });

    test('season averages stand in before a game, without a record as a bar', () {
      final body = jsonEncode({
        'header': header('pre'),
        'boxscore': {
          'teams': [
            {
              'homeAway': 'home',
              'statistics': [
                {'name': 'avgPoints', 'label': 'Points Per Game', 'displayValue': '120.8'},
                {'name': 'streak', 'label': 'Streak', 'displayValue': 'W4'},
                {'name': 'Last Ten Games', 'label': 'Last Ten Games', 'displayValue': '4-1'},
              ],
            },
            {
              'homeAway': 'away',
              'statistics': [
                {'name': 'avgPoints', 'label': 'Points Per Game', 'displayValue': '109.8'},
                {'name': 'streak', 'label': 'Streak', 'displayValue': 'L1'},
                {'name': 'Last Ten Games', 'label': 'Last Ten Games', 'displayValue': '2-3'},
              ],
            },
          ],
        },
      });
      final m = parseSummary(body, '1', 'Basketball');
      expect(m.statsTitle, 'This season');
      expect(m.stats.map((s) => s.label), ['Points per game']);
    });

    test('odd shapes leave a section empty instead of failing the reply', () {
      final m = parseSummary(jsonEncode({'header': 3, 'keyEvents': 'x', 'rosters': {}, 'boxscore': [], 'standings': 7, 'winprobability': null}), '1', 'Soccer');
      expect(m.isEmpty, isTrue);
    });

    test('an empty sport has nothing to show', () {
      expect(parseSummary(jsonEncode({'header': header('post'), 'boxscore': {'teams': const []}}), '1', 'Volleyball').isEmpty, isTrue);
    });

    test('a reply that is not JSON reads as nothing', () {
      expect(readMatch('Soccer', '<html>', '1'), isNull);
      expect(readMatch('Golf', '<html>', '1'), isNull);
    });
  });

  group('sports without a summary', () {
    Map<String, Object?> golfer(int order, String name, String score, {int holes = 18, String today = '-4'}) => {
      'order': order,
      'score': score,
      'athlete': {
        'displayName': name,
        'flag': {'href': 'http://example.test/$name.png'},
      },
      'linescores': [
        {'value': 67, 'displayValue': '-5', 'linescores': List.filled(18, const <String, Object?>{})},
        {'value': 68, 'displayValue': today, 'linescores': List.filled(holes, const <String, Object?>{})},
        {'period': 3},
      ],
    };

    String golf(String state, List<Map<String, Object?>> field) => jsonEncode({
      'events': [
        {
          'id': '77',
          'competitions': [
            {
              'id': '77',
              'status': {
                'type': {'state': state},
              },
              'competitors': field,
            },
          ],
        },
      ],
    });

    test('golf is in order, marks ties, and counts holes in the open round', () {
      final b = parseGolf(golf('in', [golfer(3, 'Cam', '-7', holes: 12), golfer(1, 'Ann', '-9'), golfer(2, 'Bo', '-7')]), '77').board!;
      expect(b.rows.map((r) => r.name), ['Ann', 'Bo', 'Cam']);
      expect(b.rows.map((r) => r.pos), ['1', 'T2', 'T2']);
      expect(b.rows[0].thru, 'F');
      expect(b.rows[2].thru, '12');
      expect(b.rows[0].today, '-4');
      expect(b.rows[0].total, '-9');
    });

    test('golf has no leaderboard before it starts or for another event', () {
      expect(parseGolf(golf('pre', [golfer(1, 'Ann', '-9')]), '77').board, isNull);
      expect(parseGolf(golf('in', [golfer(1, 'Ann', '-9')]), '1').board, isNull);
    });

    String race({String last = 'pre'}) {
      Map<String, Object?> session(String id, String kind, String state, List<String> names) => {
        'id': id,
        'type': {'abbreviation': kind},
        'status': {
          'type': {'state': state},
        },
        'competitors': [
          for (final (i, n) in names.indexed)
            {
              'order': i + 1,
              'athlete': {'displayName': n},
            },
        ],
      };
      return jsonEncode({
        'events': [
          {
            'id': '9',
            'competitions': [
              session('1', 'FP1', 'post', ['Practice Pete']),
              session('2', 'Qual', 'post', ['Lewis', 'George']),
              session('3', 'Race', last, ['Max', 'Lando']),
            ],
          },
        ],
      });
    }

    test('a race yet to start shows the last session, marked as earlier', () {
      final b = parseRacing(race(), '3').board!;
      expect(b.title, 'Qualifying result');
      expect(b.earlier, isTrue);
      expect(b.rows.map((r) => r.name), ['Lewis', 'George']);
    });

    test('a session under way or over shows its own order', () {
      expect(parseRacing(race(last: 'in'), '3').board!.title, 'Running order');
      final done = parseRacing(race(last: 'post'), '3').board!;
      expect(done.title, 'Race result');
      expect(done.earlier, isFalse);
      expect(done.rows.first.name, 'Max');
    });

    String fight({String state = 'post', List<String> events = const []}) => jsonEncode({
      'events': [
        {
          'id': '6',
          'competitions': [
            {
              'id': '61',
              'status': {
                'period': 3,
                'displayClock': '3:20',
                'type': {'state': state},
              },
              'details': [
                for (final e in events)
                  {
                    'type': {'text': e},
                  },
              ],
              'competitors': [
                {
                  'order': 1,
                  'records': [
                    {'summary': '13-0-0'},
                  ],
                },
                {
                  'order': 2,
                  'records': [
                    {'summary': '7-5-0'},
                  ],
                },
              ],
            },
          ],
        },
      ],
    });

    test('a bout gives records, counted events and how it ended', () {
      final m = parseFight(fight(events: ['Unofficial Winner Kotko', 'Unofficial Winner Decision', 'Results', 'Fight Over', 'Takedown Attempt', 'Takedown Attempt', 'Knockdown']), '61');
      expect(m.records, {'home': '13-0-0', 'away': '7-5-0'});
      expect(m.moments.map((x) => x.title), ['Knockdown', 'Takedown attempt', 'Ended by knockout']);
      expect(m.moments[1].note, '2 times');
      expect(m.moments.last.when, 'R3 3:20');
    });

    test('a bout yet to start has only records', () {
      final m = parseFight(fight(state: 'pre'), '61');
      expect(m.moments, isEmpty);
      expect(m.records, hasLength(2));
    });

    test('rankings read by player name', () {
      final body = jsonEncode({
        'rankings': [
          {
            'ranks': [
              {
                'current': 1,
                'athlete': {'displayName': 'Jannik Sinner'},
              },
              {
                'current': 2,
                'athlete': {'displayName': 'Carlos Alcaraz'},
              },
            ],
          },
        ],
      });
      expect(parseRanks(body), {'Jannik Sinner': 1, 'Carlos Alcaraz': 2});
    });
  });

  group('asking the feed', () {
    Row0 row(String league, String feed, {int? start, String? draw}) => {'id': '$league:$feed', 'league': league, 'start_at': start, 'draw': draw};
    final saturday = DateTime.utc(2026, 11, 1, 2).millisecondsSinceEpoch ~/ 1000;

    test('team sports use summary with the feed id', () {
      final a = matchAsk(row('Premier League', '401879248'))!;
      expect(a.url.toString(), 'https://site.api.espn.com/apis/site/v2/sports/soccer/eng.1/summary?event=401879248');
      expect(a.sport, 'Soccer');
      expect(a.id, '401879248');
    });

    test('golf, racing and fights use the scoreboard around their day', () {
      for (final (league, path, sport) in [('PGA Tour', 'golf/pga', 'Golf'), ('Formula 1', 'racing/f1', 'Racing'), ('UFC', 'mma/ufc', 'Fighting')]) {
        final a = matchAsk(row(league, '5', start: saturday))!;
        expect(a.url.toString(), 'https://site.api.espn.com/apis/site/v2/sports/$path/scoreboard?dates=20261031-20261102&limit=300');
        expect(a.sport, sport);
      }
    });

    test('tennis asks for rankings, and not for doubles', () {
      expect(matchAsk(row('WTA', '5'))!.url.path, endsWith('/tennis/wta/rankings'));
      expect(matchAsk(row('ATP', '5', draw: "Men's Doubles")), isNull);
    });

    test('a row the feed does not know asks nothing', () {
      expect(matchAsk({'id': 'live', 'league': 'NBA'}), isNull);
      expect(matchAsk({'id': 'Darts:1', 'league': 'Darts'}), isNull);
    });

    test('live data ages fastest and rankings slowest', () {
      expect(matchKeepS('in', 'Soccer'), lessThan(45));
      expect(matchKeepS('pre', 'Soccer'), lessThan(matchKeepS('post', 'Soccer')));
      expect(matchKeepS('in', 'Tennis'), greaterThan(matchKeepS('post', 'Soccer')));
    });
  });
}
