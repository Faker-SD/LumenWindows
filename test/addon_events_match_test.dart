import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/addon_events.dart';

void main() {
  bool m(String e, String h, String a, [String hs = '', String as = '']) => eventIsGame(e, home: h, away: a, homeShort: hs, awayShort: as);

  test('an addon\'s event matches the game, not too strictly', () {
    expect(m('Athletic Bilbao vs Real Madrid', 'Athletic Club', 'Real Madrid'), isTrue);
    expect(m('Athletic Bilbao vs Real Madrid', 'Real Madrid', 'Athletic Club'), isTrue);
    expect(m('Schalke 04 vs Borussia Dortmund', 'FC Schalke 04', 'Borussia Dortmund'), isTrue);
    expect(m('Brøndby vs Odense BK', 'Brøndby IF', 'Odense Boldklub'), isTrue);
    expect(m('Los Angeles Lakers @ Boston Celtics', 'Los Angeles Lakers', 'Boston Celtics'), isTrue);
    expect(m('Bayern Munich - Union Berlin', 'Bayern Munich', '1. FC Union Berlin'), isTrue);
    expect(m('Crewe Alexandra vs Plymouth Argyle', 'Crewe Alexandra', 'Plymouth Argyle'), isTrue);
    expect(m('Castellón vs Almería', 'CD Castellón', 'UD Almería'), isTrue);
    expect(m('Man Utd v Wolves', 'Manchester United', 'Wolverhampton Wanderers'), isTrue);
    expect(m('Warriors vs Lakers', 'Golden State Warriors', 'Los Angeles Lakers'), isTrue);
    expect(m('PSG - Marseille', 'Paris Saint-Germain', 'Marseille'), isTrue);
    expect(m('Stade Rennes vs Brest', 'Stade Rennais', 'Stade Brestois 29'), isTrue);
    expect(m('Rennais v Brest', 'Stade Rennais', 'Brest'), isTrue);
    expect(m('Lyon vs Nice', 'Olympique Lyonnais', 'OGC Nice'), isTrue);
  });

  test('and not another game', () {
    expect(m('Manchester City vs Arsenal', 'Manchester United', 'Arsenal'), isFalse);
    expect(m('Real Madrid vs Getafe', 'Athletic Club', 'Real Madrid'), isFalse);
    expect(m('Real Sociedad vs Getafe', 'Real Madrid', 'Getafe'), isFalse, reason: 'a shared word alone and one side is not enough');
    expect(m('Manchester United vs Manchester City', 'Manchester United', 'Arsenal'), isFalse);
    expect(m('Lakers vs Celtics', 'Los Angeles Lakers', 'Golden State Warriors'), isFalse);
    expect(m('Stade Rennes vs Lens', 'Stade Rennais', 'Stade Brestois 29'), isFalse);
    expect(m('Stade de Reims vs Brest', 'Stade Rennais', 'Stade Brestois 29'), isFalse);
    expect(m('Los Angeles Clippers vs Golden State Warriors', 'Los Angeles Lakers', 'Golden State Warriors'), isFalse);
  });
}
