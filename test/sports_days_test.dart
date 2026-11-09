import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/highlights.dart';
import 'package:vesper/screens/sports_days.dart';

void main() {
  test('days read as Today, Tomorrow, Yesterday or a short date', () {
    final t = dayOnly(DateTime.now());
    expect(dayLabel(t), 'Today');
    expect(dayLabel(DateTime(t.year, t.month, t.day + 1)), 'Tomorrow');
    expect(dayLabel(DateTime(t.year, t.month, t.day - 1)), 'Yesterday');
    expect(dayLabel(DateTime(2030, 1, 7)), 'Mon, Jan 7');
  });

  test('only days outside the week ahead are read from the feed', () {
    final t = dayOnly(DateTime.now());
    expect(dayNeedsFetch(t), isFalse);
    expect(dayNeedsFetch(DateTime(t.year, t.month, t.day + daysAhead)), isFalse);
    expect(dayNeedsFetch(DateTime(t.year, t.month, t.day + daysAhead + 1)), isTrue);
    expect(dayNeedsFetch(DateTime(t.year, t.month, t.day - 1)), isTrue);
  });

  test("a day's board holds that day's games, split by state", () {
    final dir = Directory.systemTemp.createTempSync('vdays');
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    addTearDown(s.dispose);
    final t = dayOnly(DateTime.now());
    int at(int days, int hour) => DateTime(t.year, t.month, t.day + days, hour).millisecondsSinceEpoch ~/ 1000;
    void add(String id, String state, int start) => s.db.execute("INSERT INTO game (id, league, sport, state, start_at) VALUES (?, 'NBA', 'Basketball', ?, ?)", [id, state, start]);
    add('a', 'pre', at(2, 19));
    add('b', 'pre', at(2, 21));
    add('c', 'pre', at(3, 19));
    add('d', 'post', at(-1, 19));
    final later = s.dayBoard(DateTime(t.year, t.month, t.day + 2));
    expect([for (final g in later.all) g['id']], ['a', 'b']);
    expect(later.soon, hasLength(2), reason: 'another day goes under Coming up, not Later today');
    expect(later.later, isEmpty);
    final before = s.dayBoard(DateTime(t.year, t.month, t.day - 1));
    expect([for (final g in before.finished) g['id']], ['d']);
  });

  test('results stay with the day they were played, in time order', () {
    Row0 g(String id, String state, int at) => {'id': id, 'state': state, 'start_at': at};
    final b = Board([g('live', 'in', 50)], [g('later', 'pre', 300)], [g('old', 'post', 5), g('done', 'post', 100)], [g('soon', 'pre', 900)]);
    final today = b.resultsInPlace(today: true, since: 10);
    expect([for (final x in today.later) x['id']], ['done', 'later'], reason: 'yesterday\'s result is left out');
    expect(today.finished, isEmpty);
    expect([for (final x in today.soon) x['id']], ['soon']);
    final other = b.resultsInPlace(today: false);
    expect([for (final x in other.soon) x['id']], ['old', 'done', 'soon']);
  });

  test("a team's game nearest this one, in the same competition, is found", () {
    final dir = Directory.systemTemp.createTempSync('vnear');
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    addTearDown(s.dispose);
    void add(String id, String league, String home, String away, int at) =>
        s.db.execute("INSERT INTO game (id, league, home, away, state, start_at) VALUES (?, ?, ?, ?, 'pre', ?)", [id, league, home, away, at]);
    add('a', 'Champions League', 'Barcelona', 'Lille', 1000);
    add('b', 'La Liga', 'Barcelona', 'Sevilla', 2000);
    add('c', 'Champions League', 'Napoli', 'Barcelona', 1000 + 9 * 86400);
    expect(s.gameNear('Champions League', 'Barcelona', 1500)?['id'], 'a');
    expect(s.gameNear('Champions League', 'Napoli', 1500), isNull, reason: 'a week and more away is another round');
  });

  test('soccer shows the home side first, and its highlights search says so', () {
    final soccer = <String, Object?>{'sport': 'Soccer', 'league': 'Champions League', 'home': 'Shakhtar Donetsk', 'away': 'Sporting CP', 'kind': 'team'};
    final nba = <String, Object?>{'sport': 'Basketball', 'league': 'NBA', 'home': 'Warriors', 'away': 'Lakers', 'kind': 'team'};
    expect(sidesInOrder(soccer), ('home', 'away'));
    expect(sidesInOrder(nba), ('away', 'home'));
    expect(gameTitle(soccer), 'Shakhtar Donetsk vs Sporting CP');
    expect(gameTitle(nba), 'Lakers at Warriors');
    expect(highlightsSearch(soccer).queryParameters['search_query'], 'Shakhtar Donetsk vs Sporting CP highlights Champions League');
  });

  test('a channel pinned to a competition is kept in pin order, and can be unpinned', () {
    final dir = Directory.systemTemp.createTempSync('vpins');
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    addTearDown(s.dispose);
    s.setPinned('Champions League', 'a:1', true);
    s.setPinned('Champions League', 'a:2', true);
    s.setPinned('La Liga', 'a:3', true);
    expect(s.pinnedChannels('Champions League'), ['a:1', 'a:2']);
    s.setPinned('Champions League', 'a:1', false);
    expect(s.pinnedChannels('Champions League'), ['a:2']);
    expect(s.pinnedChannels('La Liga'), ['a:3'], reason: 'each competition keeps its own');
  });
}
