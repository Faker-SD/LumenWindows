import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/data/photos_data.dart';
import 'package:vesper/core/sources/api_football.dart';

void main() {
  const squad = [
    SquadPlayer('J. Bellingham', 5, 'p/1.png'),
    SquadPlayer('K. Mbappé', 10, 'p/2.png'),
    SquadPlayer('F. Valverde', 8, 'p/3.png'),
    SquadPlayer('A. Silva', 22, 'p/4.png'),
    SquadPlayer('B. Silva', 23, 'p/5.png'),
  ];

  test('a player is found by shirt and family name', () {
    expect(photoIn(squad, 'Jude Bellingham', '5'), 'p/1.png');
    expect(photoIn(squad, 'Kylian Mbappe', '10'), 'p/2.png', reason: 'accents do not matter');
  });

  test('a shirt alone is enough, and a family name only when it is the only one', () {
    expect(photoIn(squad, 'Fede Valverde Dipetta', '8'), 'p/3.png');
    expect(photoIn(squad, 'Federico Valverde', null), 'p/3.png');
    expect(photoIn(squad, 'Someone Silva', null), isNull, reason: 'two players are called Silva');
  });
}
