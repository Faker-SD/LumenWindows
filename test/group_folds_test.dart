import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/data/group_folds.dart';

Map<String, Object?> _g(int id, String name, [int n = 10]) => {'id': id, 'name': name, 'n': n};

void main() {
  group('countryOf', () {
    test('reads a tag at the front, however it is written', () {
      expect(countryOf('FR| SPORTS')?.key, 'fr');
      expect(countryOf('[DE] Filme')?.key, 'de');
      expect(countryOf('UK: Entertainment')?.key, 'uk');
      expect(countryOf('USA - News')?.key, 'us');
      expect(countryOf('(ES) Deportes')?.key, 'es');
    });
    test('reads a bare code as the first word, and a country\'s name', () {
      expect(countryOf('UK SPORTS')?.key, 'uk');
      expect(countryOf('FRANCE VIP')?.key, 'fr');
      expect(countryOf('Movies from Germany')?.key, 'de');
      expect(countryOf('SOUTH AFRICA SUPERSPORT')?.key, 'za', reason: 'longest words first');
    });
    test('says nothing for a group with no country', () {
      expect(countryOf('Documentaries'), isNull);
      expect(countryOf('NBA League Pass'), isNull);
      expect(countryOf('Georgia Bulldogs'), isNull, reason: 'GEORGIA alone could be the state');
    });
    test('a country picked by hand wins, and empty means none', () {
      expect(countryOf('GENERAL', picked: {'GENERAL': 'mx'})?.key, 'mx');
      expect(countryOf('FR| SPORTS', picked: {'FR| SPORTS': ''}), isNull);
    });
  });

  group('foldGroups', () {
    test('gathers a country\'s groups where its first group stood', () {
      final e = foldGroups([_g(1, 'FR| SPORTS'), _g(2, 'Documentaries'), _g(3, 'FR| CINEMA'), _g(4, 'UK| NEWS')]);
      expect(e.length, 3);
      expect(e[0].fold!.label, 'France');
      expect(e[0].fold!.ids, {1, 3});
      expect(e[0].fold!.channels, 20);
      expect(e[1].group!['id'], 2);
      expect(e[2].group!['id'], 4, reason: 'a fold of one group shows that group on its own');
    });
    test('24/7 and Relax win over a country, and a shared tag folds', () {
      final e = foldGroups([_g(1, 'FR| 24/7 CINEMA'), _g(2, 'US| 24/7 SHOWS'), _g(3, 'RELAX FIREPLACE'), _g(4, 'RELAX OCEAN'), _g(5, 'BEE| ONE'), _g(6, 'BEE| TWO')]);
      expect([for (final x in e) x.fold?.label], ['24/7', 'Relax', 'BEE']);
    });
    test('a group\'s name in its fold loses the fold\'s tag', () {
      final e = foldGroups([_g(1, 'FR| SPORTS'), _g(2, 'FR| FRANCE')]);
      expect(foldLabel('FR| SPORTS', e[0].fold!), 'SPORTS');
      expect(foldLabel('FR| FRANCE', e[0].fold!), 'Channels');
    });
    test('a fold\'s list carries its key', () {
      final f = foldGroups([_g(1, 'FR| A'), _g(2, 'FR| B')]).first.fold!;
      expect(foldKeyOf(foldWhere(f)), 'c:fr');
      expect(foldWhere(f), startsWith('i.category_id IN (1,2)'));
    });
  });

  group('moveInFolds', () {
    final entries = foldGroups([_g(1, 'FR| A'), _g(2, 'FR| B'), _g(3, 'Docs'), _g(4, 'UK| A'), _g(5, 'UK| B')]);
    test('a fold moves whole onto the block it lands on', () {
      expect(moveInFolds(entries, 'f:c:uk', 'f:c:fr'), [4, 5, 1, 2, 3]);
      expect(moveInFolds(entries, '3', '2'), [3, 1, 2, 4, 5], reason: 'dropped on a group inside a fold, it lands on the fold');
    });
    test('a group inside a fold moves only within it', () {
      expect(moveInFolds(entries, '2', '1'), [2, 1, 3, 4, 5]);
      expect(moveInFolds(entries, '2', '4'), isNull);
      expect(moveInFolds(entries, '2', '3'), isNull);
    });
  });
}
