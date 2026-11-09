import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/match_lineups.dart';
import 'package:vesper/core/brain/match_model.dart';
import 'package:vesper/screens/match_momentum.dart';
import 'package:vesper/screens/match_pitch.dart';

// A small reply shaped like the feed's soccer summary, November 2026.
Map<String, Object?> _player(String name, String jersey, String pos, int place, {bool starter = true, String? off, String? on, int yellow = 0, int goals = 0}) => {
  'starter': starter,
  'jersey': jersey,
  'athlete': {'id': '1$jersey', 'displayName': name},
  'position': {'abbreviation': pos},
  'formationPlace': '$place',
  'subbedOut': off != null,
  'subbedIn': on != null,
  if (off != null || on != null)
    'plays': [
      {
        'clock': {'displayValue': off ?? on},
        'substitution': true,
      },
    ],
  'stats': [
    {'name': 'yellowCards', 'value': yellow},
    {'name': 'totalGoals', 'value': goals},
  ],
};

Map<dynamic, dynamic> _reply() => jsonDecode(jsonEncode({
  'header': {
    'competitions': [
      {
        'competitors': [
          {
            'homeAway': 'home',
            'team': {'displayName': 'Home FC', 'color': 'ff5900'},
          },
          {
            'homeAway': 'away',
            'team': {'displayName': 'Away FC', 'color': '008127'},
          },
        ],
      },
    ],
  },
  'rosters': [
    {
      'homeAway': 'home',
      'formation': '4-1-4-1',
      'team': {'displayName': 'Home FC'},
      'roster': [
        _player('Keeper One', '31', 'G', 1),
        _player('Left Centre', '22', 'CD-L', 6, off: "90'"),
        _player('Right Centre', '5', 'CD-R', 5),
        _player('Holding Mid', '29', 'DM', 4),
        _player('Left Back', '13', 'LB', 3),
        _player('Right Back', '17', 'RB', 2),
        _player('Left Mid', '6', 'CM-L', 10),
        _player('Right Mid', '27', 'CM-R', 8, yellow: 1),
        _player('Left Wide', '77', 'LM', 11),
        _player('Right Wide', '30', 'RM', 7),
        _player('The Striker', '9', 'F', 9, goals: 2),
        _player('Sub Man', '2', 'SUB', 0, starter: false, on: "90'"),
      ],
    },
  ],
  'commentary': [
    {
      'play': {
        'type': {'type': 'shot-on-target'},
        'clock': {'value': 354},
        'team': {'displayName': 'Home FC'},
      },
    },
    {
      'play': {
        'type': {'type': 'goal'},
        'clock': {'value': 3504},
        'team': {'displayName': 'Away FC'},
      },
    },
    {
      'play': {
        'type': {'type': 'foul'},
        'clock': {'value': 400},
        'team': {'displayName': 'Away FC'},
      },
    },
  ],
})) as Map<dynamic, dynamic>;

void main() {
  test('a lineup carries photos, places, substitutions, cards and goals, and drops them when plain', () {
    final l = parseLineups(_reply()).single;
    expect(l.color, 'ff5900');
    expect(l.starters, hasLength(11));
    final striker = l.starters.firstWhere((p) => p.name == 'The Striker');
    expect(striker.goals, 2);
    expect(striker.id, '19');
    expect(l.starters.firstWhere((p) => p.name == 'Left Centre').off, "90'");
    expect(l.starters.firstWhere((p) => p.name == 'Right Mid').yellow, isTrue);
    expect(l.bench.single.on, "90'");
    final plain = l.plain.starters.firstWhere((p) => p.name == 'The Striker');
    expect(plain.goals, 0, reason: 'Hide scores keeps a lineup from giving anything away');
    expect(plain.id, '19', reason: 'the photo stays');
  });

  test('the formation puts each starter on their line, left to right', () {
    final rows = pitchRows(parseLineups(_reply()).single);
    expect([for (final r in rows) r.length], [1, 4, 1, 4, 1]);
    expect([for (final p in rows[1]) p.position], ['LB', 'CD-L', 'CD-R', 'RB']);
    expect([for (final p in rows[3]) p.position], ['LM', 'CM-L', 'CM-R', 'RM']);
    expect(rows.last.single.name, 'The Striker');
    expect(pitchRows(const Lineup(side: 'home', team: 'X', starters: [Player('A')], formation: '4-4-2')), isEmpty);
  });

  test('momentum comes from shots, corners and goals, and leans to the side that made them', () {
    final beats = parseBeats(_reply());
    expect(beats.map((b) => (b.side, b.kind)), [('home', 'onTarget'), ('away', 'goal')], reason: 'a foul is not pressure');
    expect(beats.first.minute, closeTo(5.9, 0.01));
    final curve = momentum(beats, end: 90);
    expect(curve[12], lessThan(0), reason: 'home is drawn below the line');
    expect(curve[117], 1, reason: 'away is above, and the biggest moment reaches the top');
    expect(curve[60], 0);
  });
}
