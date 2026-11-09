import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/finder.dart';
import 'package:vesper/core/sources/titles.dart';
import 'package:vesper/screens/player_languages.dart';

Feed _f(String id, String title) => Feed(id, title, null, null, 0, '');

void main() {
  test('a feed says its language in its title, name or group', () {
    expect(feedLanguage('ES: DAZN LaLiga'), 'es');
    expect(feedLanguage('DE | Sky Sport Bundesliga 1'), 'de');
    expect(feedLanguage('US Rennes vs. Olympiacos'), 'en');
    expect(feedLanguage('Rennes vs Olympiacos @ Nov 4 4:20 PM :Disney+ SE 02'), 'sv');
    expect(feedLanguage('STADE RENNAIS - OLYMPIACOS Wed 04 Nov', group: 'FR| EVENTS'), 'fr');
    expect(feedLanguage('Rennes vs Olympiacos', group: 'SPAIN SPORTS'), 'es');
    expect(feedLanguage('beIN Sports 2'), isNull);
  });

  test('words that look like marks are not read past the first word', () {
    expect(markedLanguage('PARTIDO DE HOY'), isNull);
    expect(markedLanguage('Game IT Night'), isNull);
  });

  test('each feed is named by its language, numbered when one repeats', () {
    final rows = languageRows(
      [_f('1', 'a'), _f('2', 'b'), _f('3', 'c'), _f('4', 'd')],
      {'1': 'en', '2': null, '3': 'es', '4': 'en'},
    );
    expect([for (final r in rows) r.label], ['English 1', 'English 2', 'Spanish', 'Unknown language']);
    expect([for (final r in rows) r.feed.id], ['1', '4', '3', '2']);
  });
}
