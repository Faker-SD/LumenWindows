import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/league_names.dart';
import 'package:vesper/core/data/sports_layout_data.dart';
import 'package:vesper/ui/team_split.dart';

Map<String, Object?> _g(String id, String league, String sport) => {'id': id, 'league': league, 'sport': sport};

void main() {
  test('Live now follows your order of sports, then each sport\'s order of leagues', () {
    final games = [_g('1', 'NBA', 'Basketball'), _g('2', 'La Liga', 'Soccer'), _g('3', 'Premier League', 'Soccer'), _g('4', 'NHL', 'Hockey'), _g('5', 'Premier League', 'Soccer')];
    final out = inSportOrder(games, ['Soccer', 'Basketball', 'Hockey'], (sport, usual) => sport == 'Soccer' ? ['Premier League', 'La Liga'] : usual);
    expect([for (final g in out) g['id']], ['3', '5', '2', '1', '4']);
  });

  test('a guide names a competition under its other names, as whole words', () {
    expect(leagueNamed('laliga ea sports barcelona', 'La Liga'), isTrue);
    expect(leagueNamed('liga de campeones directo', 'Champions League'), isTrue);
    expect(leagueNamed('premier league darts', 'Premier League'), isTrue);
    expect(leagueNamed('nbatv tonight', 'NBA'), isFalse, reason: 'a whole word only');
    expect(leagueNamed('cooking show', 'Premier League'), isFalse);
  });

  test('a team without a colour gets the same one every time', () {
    expect(teamColor(null, 'Northgate'), teamColor(null, 'Northgate'));
    expect(teamColor(null, 'Northgate'), isNot(teamColor(null, 'Southport')));
    expect(teamColor('zzzzzz', 'Northgate'), teamColor(null, 'Northgate'), reason: 'a bad colour is ignored');
  });
}
