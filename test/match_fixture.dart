import 'dart:convert';

import 'package:vesper/core/brain/match_model.dart';
import 'package:vesper/core/brain/match_parse.dart';

// Small replies written by hand, in the feed's shapes. Never saved real ones.

Map<String, Object?> header(String state) => {
  'competitions': [
    {
      'status': {
        'type': {'state': state},
      },
      'competitors': [
        {
          'id': '1',
          'homeAway': 'home',
          'team': {'id': '1', 'displayName': 'Chelsea'},
        },
        {
          'id': '2',
          'homeAway': 'away',
          'team': {'id': '2', 'displayName': 'Arsenal'},
        },
      ],
    },
  ],
};

Map<String, Object?> keyEvent(String type, String text, String clock, {bool goal = false, String team = '1', List<String> who = const []}) => {
  'type': {'type': type, 'text': text},
  'clock': {'displayValue': clock},
  'scoringPlay': goal,
  'team': {'id': team},
  'participants': [
    for (final w in who)
      {
        'athlete': {'displayName': w},
      },
  ],
};

List<Map<String, Object?>> statList(Map<String, String> s) => [
  for (final e in s.entries) {'name': e.key, 'displayValue': e.value, 'label': e.key},
];

Map<String, Object?> teamBox(String side, Map<String, String> s) => {'homeAway': side, 'statistics': statList(s)};

Map<String, Object?> rosterPlayer(String name, String jersey, {bool starter = true, int? place}) => {
  'starter': starter,
  'jersey': jersey,
  'formationPlace': ?place?.toString(),
  'athlete': {'displayName': name},
  'position': {'abbreviation': 'F'},
};

Map<String, Object?> standing(String name, String id, int points) => {
  'team': name,
  'id': id,
  'logo': [
    {'href': 'http://example.test/$id.png'},
  ],
  'stats': [
    {'name': 'wins', 'abbreviation': 'W', 'displayValue': '3'},
    {'name': 'points', 'abbreviation': 'P', 'displayValue': '$points'},
  ],
};

Map<String, Object?> formGame(String id, String date, String result, {String home = '1', String away = '9', String hs = '2', String as = '0'}) => {
  'id': id,
  'gameDate': date,
  'gameResult': result,
  'homeTeamId': home,
  'awayTeamId': away,
  'homeTeamScore': hs,
  'awayTeamScore': as,
  'opponent': {'displayName': 'Fulham'},
};

String soccerReply({String state = 'post'}) => jsonEncode({
  'header': header(state),
  'keyEvents': [
    keyEvent('kickoff', 'Kickoff', ''),
    keyEvent('goal', 'Goal', "50'", goal: true, who: ['Palmer', 'Lavia']),
    keyEvent('yellow-card', 'Yellow Card', "59'", team: '2', who: ['Rice']),
    keyEvent('red-card', 'Red Card', "63'", team: '2', who: ['Rice']),
    keyEvent('substitution', 'Substitution', "70'", who: ['Neto', 'Sancho']),
    keyEvent('penalty---scored', 'Penalty - Scored', "75'", goal: true, who: ['Palmer']),
    keyEvent('penalty---saved', 'Penalty - Saved', "88'", team: '2', who: ['Saka']),
  ],
  'rosters': [
    {
      'homeAway': 'home',
      'formation': '4-2-3-1',
      'team': {'displayName': 'Chelsea'},
      'roster': [rosterPlayer('Sub', '30', starter: false), rosterPlayer('Palmer', '10', place: 10), rosterPlayer('Sanchez', '1', place: 1)],
    },
    {
      'homeAway': 'away',
      'formation': '4-3-3',
      'team': {'displayName': 'Arsenal'},
      'roster': [rosterPlayer('Raya', '1', place: 1)],
    },
  ],
  'boxscore': {
    'teams': [
      teamBox('home', {'possessionPct': '60', 'totalShots': '18', 'wonCorners': '0', 'unknownStat': '4'}),
      teamBox('away', {'possessionPct': '40', 'totalShots': '12', 'wonCorners': '0', 'unknownStat': '5'}),
    ],
  },
  'standings': {
    'groups': [
      {
        'header': 'Premier League Standings',
        'standings': {
          'entries': [for (var i = 1; i <= 12; i++) standing('Team $i', i == 1 ? '1' : (i == 12 ? '2' : '${i + 100}'), 40 - i)],
        },
      },
    ],
  },
  'lastFiveGames': [
    {
      'team': {'id': '1', 'displayName': 'Chelsea'},
      'events': [
        formGame('77', '2026-10-01T12:00Z', 'W'),
        formGame('78', '2026-10-08T12:00Z', 'L', home: '9', away: '1', hs: '3', as: '1'),
        formGame('500', '2026-10-31T12:00Z', 'W'),
      ],
    },
  ],
  'seasonseries': [
    {
      'summary': 'Chelsea leads series 1-0',
      'events': [
        {
          'id': '500',
          'date': '2026-10-31T12:00Z',
          'statusType': {'state': 'post'},
          'competitors': [
            {
              'homeAway': 'home',
              'score': '2',
              'team': {'displayName': 'Chelsea'},
            },
            {
              'homeAway': 'away',
              'score': '0',
              'team': {'displayName': 'Arsenal'},
            },
          ],
        },
        {
          'id': '501',
          'date': '2027-02-01T12:00Z',
          'statusType': {'state': 'pre'},
          'competitors': const [],
        },
      ],
    },
  ],
  'leaders': [
    {
      'team': {'id': '1'},
      'leaders': [
        {
          'displayName': 'Total Shots',
          'leaders': [
            {
              'displayValue': '6',
              'athlete': {'displayName': 'Palmer'},
            },
          ],
        },
      ],
    },
  ],
});

MatchData fullMatch() => parseSummary(soccerReply(), '500', 'Soccer');
