import 'dart:convert';

// Small summary replies written by hand in ESPN's shapes, for box scores and
// line scores in each sport. Never saved real ones, and never fetched.

Map<String, Object?> lineHeader(String state, {List<Object> away = const [], List<Object> home = const [], Map<String, Object?> awayMore = const {}, Map<String, Object?> homeMore = const {}, int? periods}) => {
  'competitions': [
    {
      'status': {
        'type': {'state': state},
      },
      'format': ?(periods == null
          ? null
          : {
              'regulation': {'periods': periods},
            }),
      'competitors': [
        {
          'id': '1',
          'homeAway': 'home',
          'score': '${home.fold<int>(0, (t, v) => t + (v is int ? v : 0))}',
          'team': {'id': '1', 'displayName': 'Boston Celtics', 'abbreviation': 'BOS'},
          'linescores': [
            for (final v in home) {'displayValue': '$v'},
          ],
          ...homeMore,
        },
        {
          'id': '2',
          'homeAway': 'away',
          'score': '${away.fold<int>(0, (t, v) => t + (v is int ? v : 0))}',
          'team': {'id': '2', 'displayName': 'Los Angeles Lakers', 'abbreviation': 'LAL'},
          'linescores': [
            for (final v in away) {'displayValue': '$v'},
          ],
          ...awayMore,
        },
      ],
    },
  ],
};

List<Map<String, Object?>> stats(Map<String, String> s) => [
  for (final e in s.entries) {'name': e.key, 'displayValue': e.value, 'label': e.key},
];

Map<String, Object?> team(String side, String id, Map<String, String> s) => {
  'homeAway': side,
  'team': {'id': id},
  'statistics': stats(s),
};

Map<String, Object?> athlete(String name, List<String> values, {bool starter = false, String? position, bool out = false, String? reason}) => {
  'starter': starter,
  'didNotPlay': out,
  'reason': ?reason,
  'athlete': {
    'shortName': name,
    'displayName': name,
    'position': ?(position == null ? null : {'abbreviation': position}),
  },
  'stats': out ? const <String>[] : values,
};

Map<String, Object?> players(String id, List<Map<String, Object?>> groups) => {
  'team': {'id': id},
  'statistics': groups,
};

const basketballLabels = ['MIN', 'PTS', 'FG', '3PT', 'FT', 'REB', 'AST', 'TO', 'STL', 'BLK', 'OREB', 'DREB', 'PF', '+/-'];

List<String> hoops(String min, String pts, {String pm = '+5'}) => [min, pts, '10-18', '2-5', '6-7', '9', '7', '3', '1', '0', '2', '7', '2', pm];

Map<String, Object?> hoopsGroup(List<Map<String, Object?>> athletes) => {
  'names': basketballLabels,
  'labels': basketballLabels,
  'athletes': athletes,
  'totals': ['', '120', '44-90', '12-33', '20-25', '45', '28', '12', '8', '5', '10', '35', '20', ''],
};

const _teamStats = {
  'fieldGoalsMade-fieldGoalsAttempted': ('44-90', '41-88'),
  'fieldGoalPct': ('48.9', '46.6'),
  'threePointFieldGoalPct': ('36.4', '30.0'),
  'freeThrowPct': ('80.0', '75.0'),
  'totalRebounds': ('45', '40'),
  'assists': ('28', '22'),
  'totalTurnovers': ('12', '15'),
  'steals': ('8', '6'),
  'blocks': ('5', '7'),
  'pointsInPaint': ('52', '40'),
  'fastBreakPoints': ('18', '9'),
};

/// A finished NBA game: Lakers away beat the Celtics in overtime.
Map<String, Object?> basketballJson({String state = 'post'}) => {
  'header': lineHeader(state, away: [30, 25, 28, 27, 10], home: [28, 27, 25, 30, 8], periods: 4),
  'boxscore': {
    'teams': [
      team('away', '2', {for (final e in _teamStats.entries) e.key: e.value.$1}),
      team('home', '1', {for (final e in _teamStats.entries) e.key: e.value.$2}),
    ],
    'players': [
      players('2', [
        hoopsGroup([
          athlete('B. Bench', hoops('20', '8', pm: '-2'), position: 'G'),
          athlete('A. Star', hoops('38', '34'), starter: true, position: 'F'),
          athlete('C. Sit', const [], out: true, reason: "COACH'S DECISION"),
        ]),
      ]),
      players('1', [
        hoopsGroup([athlete('H. Home', hoops('36', '22'), starter: true, position: 'C')]),
      ]),
    ],
  },
  'leaders': [
    {
      'team': {'id': '2'},
      'leaders': [
        {
          'name': 'points',
          'displayName': 'Points',
          'leaders': [
            {
              'displayValue': '34 PTS',
              'athlete': {'displayName': 'Alex Star'},
            },
          ],
        },
      ],
    },
    {
      'team': {'id': '1'},
      'leaders': [
        {
          'name': 'points',
          'displayName': 'Points',
          'leaders': [
            {
              'displayValue': '22 PTS',
              'athlete': {'displayName': 'Hal Home'},
            },
          ],
        },
      ],
    },
  ],
};

String basketballReply({String state = 'post'}) => jsonEncode(basketballJson(state: state));

Map<String, Object?> scoring(int period, String clock, String text, String teamId, int away, int home, {String? shown}) => {
  'type': {'text': text},
  'text': '$text play',
  'awayScore': away,
  'homeScore': home,
  'period': {'number': period, 'displayValue': ?shown},
  'clock': {'displayValue': clock},
  'team': {'id': teamId},
};

/// A finished NFL game.
String footballReply() => jsonEncode({
  'header': lineHeader('post', away: [7, 3, 0, 7], home: [0, 10, 7, 3]),
  'boxscore': {
    'teams': [
      team('away', '2', {'totalYards': '350', 'netPassingYards': '250', 'rushingYards': '100', 'turnovers': '1', 'possessionTime': '32:10', 'thirdDownEff': '5-12'}),
      team('home', '1', {'totalYards': '320', 'netPassingYards': '200', 'rushingYards': '120', 'turnovers': '3', 'possessionTime': '27:50', 'thirdDownEff': '4-11'}),
    ],
    'players': [
      players('2', [
        {
          'name': 'passing',
          'text': 'Passing',
          'labels': ['C/ATT', 'YDS', 'AVG', 'TD', 'INT', 'SACKS', 'QBR', 'RTG'],
          'athletes': [athlete('Q. Back', ['20/30', '250', '8.3', '2', '0', '1-7', '70.1', '115.2'])],
          'totals': ['20/30', '250', '8.3', '2', '0', '1-7', '--', '115.2'],
        },
        {
          'name': 'fumbles',
          'labels': ['FUM', 'LOST', 'REC'],
          'athletes': [athlete('R. Back', ['1', '0', '0'])],
        },
      ]),
    ],
  },
  'scoringPlays': [
    scoring(1, '10:23', 'Passing Touchdown', '2', 7, 0),
    scoring(2, '5:00', 'Field Goal', '1', 7, 3),
    scoring(2, '0:04', 'Field Goal', '2', 10, 3),
  ],
});

/// A finished NHL game won in overtime, with goals only in the plays.
String hockeyReply() => jsonEncode({
  'header': lineHeader('post', away: [1, 0, 1, 1], home: [0, 2, 0, 0]),
  'boxscore': {
    'teams': [
      team('away', '2', {'shotsTotal': '30', 'powerPlayGoals': '1', 'powerPlayOpportunities': '4', 'faceoffsWon': '28', 'faceoffPercent': '52.8', 'hits': '20'}),
      team('home', '1', {'shotsTotal': '25', 'powerPlayGoals': '0', 'powerPlayOpportunities': '3', 'faceoffsWon': '25', 'faceoffPercent': '47.2', 'hits': '24'}),
    ],
    'players': [
      for (final (id, saves) in [('2', '23'), ('1', '27')])
        players(id, [
          {
            'name': 'forwards',
            'labels': ['G', 'A', '+/-', 'S', 'TOI', 'HT', 'BS', 'PIM'],
            'athletes': [athlete('F. Wing$id', ['1', '0', '+1', '4', '18:22', '2', '1', '0'])],
          },
          {
            'name': 'goalies',
            'labels': ['GA', 'SA', 'SOS', 'SV', 'SV%', 'ESSV', 'PPSV', 'SHSV', 'TOI', 'PIM'],
            'athletes': [athlete('G. Keeper$id', ['2', '25', '0', saves, '.920', '20', '3', '0', '62:10', '0'])],
          },
        ]),
    ],
  },
  'plays': [
    {...scoring(1, '12:00', 'Goal', '2', 1, 0, shown: '1st Period'), 'scoringPlay': true},
    {...scoring(2, '3:10', 'Goal', '1', 1, 1, shown: '2nd Period'), 'scoringPlay': true},
    {...scoring(2, '1:00', 'Shot', '1', 1, 1, shown: '2nd Period'), 'scoringPlay': false},
    {...scoring(4, '2:30', 'Goal', '2', 3, 2, shown: 'OT'), 'scoringPlay': true},
  ],
});

/// A finished MLB game: the home side didn't need to bat in the 9th.
String baseballReply() => jsonEncode({
  'header': lineHeader('post', away: [0, 1, 0, 0, 2, 0, 0, 0, 0], home: [1, 0, 0, 3, 0, 0, 0, 1]),
  'boxscore': {
    'teams': [
      for (final (side, id, hits, errors) in [('away', '2', '7', '1'), ('home', '1', '10', '0')])
        {
          'homeAway': side,
          'team': {'id': id},
          'statistics': [
            {
              'name': 'batting',
              'stats': [
                {'name': 'hits', 'displayValue': hits},
              ],
            },
            {
              'name': 'fielding',
              'stats': [
                {'name': 'errors', 'displayValue': errors},
              ],
            },
          ],
        },
    ],
    'players': [
      players('1', [
        {
          'name': 'batting',
          'labels': ['H-AB', 'AB', 'R', 'H', 'RBI', 'HR', 'BB', 'K', '#P', 'AVG', 'OBP', 'SLG'],
          'athletes': [
            athlete('Z. Lead', ['2-4', '4', '1', '2', '1', '0', '0', '1', '18', '.301', '.360', '.450'], starter: true, position: 'CF'),
            athlete('A. Second', ['1-3', '3', '1', '1', '2', '1', '1', '0', '15', '.250', '.330', '.480'], starter: true, position: 'SS'),
          ],
        },
        {
          'name': 'pitching',
          'labels': ['IP', 'H', 'R', 'ER', 'BB', 'K', 'HR', 'PC-ST', 'ERA', 'PC'],
          'athletes': [athlete('P. Arm', ['7.0', '5', '2', '2', '1', '9', '1', '98-66', '3.10', '98'], starter: true)],
        },
      ]),
    ],
  },
});
