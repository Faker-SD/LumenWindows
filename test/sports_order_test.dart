import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/teams.dart';

// The big leagues lead every list of games, NBA first (the owner's call,
// 2026-11-06), and each league keeps its games in time order.

void main() {
  test('the big leagues come first, NBA first, and each keeps its time order', () {
    final games = [
      {'id': 1, 'league': 'Saudi Pro League'},
      {'id': 2, 'league': 'NFL'},
      {'id': 3, 'league': 'NCAAW'},
      {'id': 4, 'league': 'NBA'},
      {'id': 5, 'league': 'NBA'},
      {'id': 6, 'league': 'Premier League'},
      {'id': 7, 'league': null},
    ];
    final ordered = bigLeaguesFirst(games, (g) => g['league'] as String?);
    expect([for (final g in ordered) g['id']], [4, 5, 2, 6, 1, 3, 7], reason: 'NBA, NFL, Premier League, then the rest as they came');
  });

  test('Basketball leads the sports, and each sport lists its biggest league first', () {
    expect(sports.first, 'Basketball');
    String first(String sport) => leagueList.firstWhere((l) => l.sport == sport).name;
    expect(first('Basketball'), 'NBA');
    expect(first('Football'), 'NFL');
    expect(first('Baseball'), 'MLB');
    expect(first('Hockey'), 'NHL');
    expect(first('Fighting'), 'UFC');
    expect(first('Racing'), 'Formula 1');
    final soccer = [for (final l in leagueList) if (l.sport == 'Soccer') l.name];
    expect(soccer.indexOf('Champions League'), lessThan(soccer.indexOf('Copa del Rey')));
    expect(soccer.indexOf('Premier League'), lessThan(soccer.indexOf('Championship')));
  });
}
