import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/data/channel_game_data.dart';
import 'package:vesper/core/data/live_sections_data.dart';

void main() {
  test('marking channels name their part', () {
    expect(sectionName('###### UK ######'), 'UK');
    expect(sectionName('====== NETHERLAND ======'), 'NETHERLAND');
    expect(sectionName('- NO EVENT STREAMING - EXCLUSIVE ES: MLS PPV 17'), isNull);
    expect(sectionName('#VAMOS FHD'), isNull);
  });

  test('a folded part hides its channels but keeps its mark', () {
    // Marks at 0 (3 channels) and 4 (2 channels), 7 rows in all.
    final s = LiveSections([LiveSection('a', 'UK', 0, 4, null), LiveSection('b', 'NL', 4, 7, null)], 7);
    expect(s.count({}), 7);
    expect(s.count({'a'}), 4);
    expect([for (var i = 0; i < 4; i++) s.at(i, {'a'})], [0, 4, 5, 6]);
    expect(s.shown(5, {'a'}), 2);
    expect(s.shown(2, {'a'}), isNull);
    expect(s.partOf(2)?.name, 'UK');
    expect(s.markAt(4)?.name, 'NL');
  });

  test('a day in a channel name that has gone by', () {
    final now = DateTime(2026, 11, 6, 9);
    expect(namedDayGone('GSW - WARRIORS VS MIA - HEAT Thu 05 Nov', now: now), isTrue);
    expect(namedDayGone('GSW - WARRIORS VS MIA - HEAT Fri 06 Nov', now: now), isFalse);
    expect(namedDayGone('Celtic vs Besiktas', now: now), isFalse);
  });
}
