import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/league_table.dart';

Map<String, Object?> _entry(String id, String name, int rank, int pts, {String? color, String? zone}) => {
  'team': {'id': id, 'displayName': name, 'logos': [{'href': 'https://a.espncdn.com/i/teamlogos/soccer/500/$id.png'}]},
  if (color != null) 'note': {'color': color, 'description': zone, 'rank': rank},
  'stats': [
    {'name': 'rank', 'value': rank},
    {'name': 'gamesPlayed', 'value': 3},
    {'name': 'wins', 'value': pts ~/ 3},
    {'name': 'ties', 'value': pts % 3},
    {'name': 'losses', 'value': 0},
    {'name': 'pointsFor', 'value': 7},
    {'name': 'pointsAgainst', 'value': 2},
    {'name': 'points', 'value': pts},
  ],
};

Map<String, Object?> _game(String date, String state, String home, String away, String hs, String as) => {
  'date': date,
  'competitions': [
    {
      'status': {'type': {'state': state}},
      'competitors': [
        {'homeAway': 'home', 'id': home, 'score': hs, 'team': {'id': home, 'displayName': 'Team $home', 'logo': 'h$home'}},
        {'homeAway': 'away', 'id': away, 'score': as, 'team': {'id': away, 'displayName': 'Team $away', 'logo': 'h$away'}},
      ],
    },
  ],
};

void main() {
  test('the table is read in rank order with zones, form and the next game', () {
    final standings = jsonEncode({
      'children': [
        {
          'name': 'League phase',
          'standings': {
            'entries': [
              _entry('2', 'Team 2', 2, 6, color: '#81D6AC', zone: 'Round of 16'),
              _entry('1', 'Team 1', 1, 9, color: '#81D6AC', zone: 'Round of 16'),
              _entry('3', 'Team 3', 3, 3, color: '#B5D4F5', zone: 'Play-offs'),
            ],
          },
        },
      ],
    });
    final board = jsonEncode({
      'events': [
        _game('2026-09-10T19:00Z', 'post', '1', '2', '2', '0'),
        _game('2026-09-30T19:00Z', 'post', '3', '1', '1', '1'),
        _game('2026-10-20T19:00Z', 'post', '1', '3', '0', '1'),
        _game('2026-11-25T20:00Z', 'pre', '2', '1', '0', '0'),
      ],
    });
    final groups = readLeagueTable(standings, dayGames(board))!;
    final lines = groups.single.lines;
    expect([for (final l in lines) l.team], ['Team 1', 'Team 2', 'Team 3']);
    expect(lines.first.form, ['W', 'D', 'L']);
    expect(lines.first.next, 'Team 2');
    expect(lines.first.difference, 5);
    expect(groups.single.zones.map((z) => z.label), ['Round of 16', 'Play-offs']);
  });

  test('a reply with no table gives nothing', () {
    expect(readLeagueTable('{}'), isNull);
    expect(readLeagueTable('not json'), isNull);
  });

  test('the days of the season come from the calendar in a reply', () {
    final board = jsonEncode({
      'leagues': [
        {'calendarType': 'day', 'calendar': ['2026-09-17T07:00Z', '2026-09-16T07:00Z', '2026-09-16T07:00Z']},
      ],
    });
    expect(seasonDays(board), ['20260916', '20260917']);
  });

  test('a cup lists rounds with matchdays as stretches of days', () {
    final board = jsonEncode({
      'leagues': [
        {
          'calendarType': 'list',
          'calendar': [
            {
              'label': 'League Phase',
              'startDate': '2026-09-08T07:00Z',
              'endDate': '2027-01-28T07:59Z',
              'entries': [
                {'label': 'Matchday 1', 'startDate': '2026-09-08T07:00Z', 'endDate': '2026-09-10T06:59Z'},
                {'label': 'Matchday 2', 'startDate': '2026-09-30T07:00Z', 'endDate': '2026-10-01T06:59Z'},
              ],
            },
          ],
        },
      ],
    });
    expect(seasonDays(board), ['20260908', '20260909', '20260910', '20260930', '20261001']);
  });
}
