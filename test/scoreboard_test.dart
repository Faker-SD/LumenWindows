import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/scoreboard.dart';
import 'package:vesper/core/brain/teams.dart';

const _tennis = League('tennis/atp', 'ATP', 'Tennis');
const _nba = League('basketball/nba', 'NBA', 'Basketball');
const _ufc = League('mma/ufc', 'UFC', 'Fighting');
const _f1 = League('racing/f1', 'Formula 1', 'Racing');

final _now = DateTime.utc(2026, 10, 31, 18).millisecondsSinceEpoch ~/ 1000;

Map<String, Object?> _status(String state, String detail) => {
  'type': {'state': state, 'shortDetail': detail},
};

void main() {
  test('a tennis tournament becomes one row per match', () {
    final body = jsonEncode({
      'events': [
        {
          'id': '13-2026',
          'name': 'Rolex Paris Masters',
          'date': '2026-10-31T04:00Z',
          'endDate': '2026-11-09T04:59Z',
          'groupings': [
            {
              'competitions': [
                {
                  'id': '100',
                  'date': '2026-10-31T17:00Z',
                  'status': _status('in', 'Set 2'),
                  'round': {'displayName': 'Quarterfinal'},
                  'type': {'text': "Men's Singles"},
                  'competitors': [
                    {
                      'homeAway': 'away',
                      'order': 2,
                      'athlete': {
                        'displayName': 'Carlos Alcaraz',
                        'shortName': 'C. Alcaraz',
                        'flag': {'href': 'http://x/esp.png'},
                      },
                      'linescores': [
                        {'value': 6.0},
                        {'value': 7.0, 'tiebreak': 7},
                      ],
                    },
                    {
                      'homeAway': 'home',
                      'order': 1,
                      'athlete': {'displayName': 'Jannik Sinner', 'shortName': 'J. Sinner'},
                      'linescores': [
                        {'value': 4.0},
                        {'value': 6.0, 'tiebreak': 3},
                      ],
                    },
                  ],
                },
                {
                  'id': '101',
                  'date': '2026-10-31T18:00Z',
                  'status': _status('pre', 'TBD'),
                  'type': {'text': "Men's Doubles"},
                  'competitors': [
                    {
                      'homeAway': 'away',
                      'roster': {'displayName': 'A One / B Two'},
                    },
                    {
                      'homeAway': 'home',
                      'roster': {'displayName': 'C Three / D Four'},
                    },
                  ],
                },
                {'id': '102', 'date': '2026-10-01T18:00Z', 'status': _status('post', 'Final'), 'competitors': const []},
              ],
            },
          ],
        },
      ],
    });
    final rows = parseScoreboard(_tennis, body, _now);
    expect(rows.map((r) => r['id']), ['ATP:100', 'ATP:101'], reason: 'a month-old match is dropped even while its tournament runs');
    final m = rows.first;
    expect(m['kind'], 'duel');
    expect(m['sport'], 'Tennis');
    expect(m['event'], 'Rolex Paris Masters');
    expect(m['round'], 'Quarterfinal');
    expect(m['away'], 'Carlos Alcaraz');
    expect(m['away_lines'], '6,7(7)');
    expect(m['home_lines'], '4,6(3)');
    expect(m['away_logo'], 'http://x/esp.png');
    expect(rows.last['home'], 'C Three / D Four');
  });

  test('a team game keeps the shape it always had', () {
    final body = jsonEncode({
      'events': [
        {
          'id': '55',
          'date': '2026-10-31T23:00Z',
          'status': _status('pre', '7:00 PM'),
          'competitions': [
            {
              'competitors': [
                {
                  'homeAway': 'home',
                  'score': '0',
                  'team': {'displayName': 'Golden State Warriors', 'abbreviation': 'GS', 'logo': 'http://x/gs.png'},
                },
                {
                  'homeAway': 'away',
                  'score': '0',
                  'team': {'displayName': 'Los Angeles Lakers', 'abbreviation': 'LAL'},
                },
              ],
              'broadcasts': [
                {
                  'names': ['ESPN'],
                },
              ],
            },
          ],
        },
      ],
    });
    final r = parseScoreboard(_nba, body, _now).single;
    expect(r['id'], 'NBA:55');
    expect(r['kind'], 'team');
    expect(r['home'], 'Golden State Warriors');
    expect(r['networks'], 'ESPN');
    expect(r['event'], isNull);
  });

  test('a fight card lists each bout, named from its order', () {
    final body = jsonEncode({
      'events': [
        {
          'id': '9',
          'name': 'UFC Fight Night',
          'date': '2026-10-31T21:00Z',
          'competitions': [
            {
              'id': '1',
              'date': '2026-10-31T21:00Z',
              'status': _status('post', 'Final'),
              'type': {'abbreviation': 'Flyweight'},
              'competitors': [
                {
                  'order': 1,
                  'winner': true,
                  'athlete': {'displayName': 'Fighter One'},
                },
                {
                  'order': 2,
                  'winner': false,
                  'athlete': {'displayName': 'Fighter Two'},
                },
              ],
            },
            {
              'id': '2',
              'date': '2026-10-31T22:00Z',
              'status': _status('pre', '6:00 PM'),
              'competitors': const [],
            },
          ],
        },
      ],
    });
    final rows = parseScoreboard(_ufc, body, _now);
    expect(rows.first['id'], 'UFC:1');
    expect(rows.first['home'], 'Fighter One');
    expect(rows.first['round'], 'Flyweight');
    expect(rows.first['winner'], 'home');
  });

  test('a race session has a field rather than two sides', () {
    final body = jsonEncode({
      'events': [
        {
          'id': '7',
          'name': 'Mexico City Grand Prix',
          'date': '2026-11-01T20:00Z',
          'competitions': [
            {
              'id': 'q',
              'date': '2026-10-31T22:00Z',
              'status': _status('post', 'Final'),
              'type': {'abbreviation': 'Qual'},
              'competitors': [
                {
                  'order': 2,
                  'athlete': {'displayName': 'Driver Two'},
                },
                {
                  'order': 1,
                  'athlete': {'displayName': 'Driver One'},
                },
                {
                  'order': 3,
                  'athlete': {'displayName': 'Driver Three'},
                },
              ],
            },
            {
              'id': 'r',
              'date': '2026-11-01T20:00Z',
              'status': _status('pre', '2:00 PM'),
              'type': {'abbreviation': 'Race'},
              'competitors': [
                for (final o in [1, 2, 3])
                  {
                    'order': o,
                    'athlete': {'displayName': 'Driver $o'},
                  },
              ],
            },
          ],
        },
      ],
    });
    final rows = parseScoreboard(_f1, body, _now);
    expect(rows.first['kind'], 'field');
    expect(rows.first['home'], isNull);
    expect(rows.first['leader'], 'Driver One');
    expect(rows.last['leader'], isNull, reason: 'nobody leads before the start');
    expect(rows.last['round'], 'Race');
  });

  test('every sport named on the page has a league or a place in the guide search', () {
    for (final l in leagueList) {
      expect(sports, contains(l.sport), reason: l.name);
    }
    for (final s in [...sports, ...unscheduledSports]) {
      expect(sportWords, contains(s), reason: s);
    }
    expect(leagueList.map((l) => l.name).toSet(), hasLength(leagueList.length));
  });
}
