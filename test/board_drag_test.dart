import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/sports_layout_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/sports_board_drag.dart';
import 'package:vesper/screens/sports_board_edit.dart';
import 'package:vesper/screens/sports_board_sort.dart';

// A game put on another moves its whole competition there (the owner, 2026-12-22).

void main() {
  late Directory dir;
  late Store s;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('drag');
    s = Store(p.join(dir.path, 'v.db'), dir.path, p.join(dir.path, 'rec'));
  });
  tearDown(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('a Supercoppa game put on a Premier League game puts the Supercoppa first', () {
    final names = ['Premier League', 'Supercoppa Italiana'];
    moveLeagueBefore(s, {'sport': 'Soccer', 'league': 'Supercoppa Italiana'}, {'sport': 'Soccer', 'league': 'Premier League'});
    expect(s.leagueOrder('Soccer', names), ['Supercoppa Italiana', 'Premier League']);
    expect(boardSort(s), 'mine');
  });

  test('from another sport, its sport goes before and the competition first in it', () {
    moveLeagueBefore(s, {'sport': 'Soccer', 'league': 'Premier League'}, {'sport': 'Basketball', 'league': 'NBA'});
    final order = boardSportOrder(s);
    expect(order.indexOf('Soccer'), lessThan(order.indexOf('Basketball')));
    expect(s.leagueOrder('Soccer', ['La Liga', 'Premier League']).first, 'Premier League');
  });
}
