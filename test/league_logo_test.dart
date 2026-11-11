import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/teams.dart';

void main() {
  test('a competition with no logo of its own takes the one its scoreboard gave', () {
    expect(leagueMark('Nations League'), 'https://a.espncdn.com/i/leaguelogos/soccer/500/2395.png');
    expect(leagueMark('Africa Cup of Nations'), isNull);
    feedLeagueLogos['Africa Cup of Nations'] = 'https://a.espncdn.com/i/leaguelogos/soccer/500/76.png';
    expect(leagueMark('Africa Cup of Nations'), 'https://a.espncdn.com/i/leaguelogos/soccer/500/76.png');
    expect(leagueLogo('Africa Cup of Nations'), 'https://a.espncdn.com/i/leaguelogos/soccer/500/76.png');
    expect(leagueMark('Premier League'), contains('countries'), reason: 'a league in one country keeps its flag');
  });
}
