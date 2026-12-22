import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/lumen_picks.dart';
import 'package:vesper/core/data/sports_layout_data.dart';
import 'package:vesper/core/store.dart';

// After signing out and in again, the sports keep the account's order, Soccer first
// as on the phone, not Basketball (the owner, 2026-12-22).

void main() {
  late Directory dir;
  late Store s;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('order');
    s = Store(p.join(dir.path, 'v.db'), dir.path, p.join(dir.path, 'rec'));
  });
  tearDown(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('the competitions put on the phone give the sports and their competitions', () {
    s.setPref(lumenSportsPref, jsonEncode({'league_order': ['LaLiga', 'Premier League', 'NBA']}));
    expect(s.sportTabOrder.take(2), ['Soccer', 'Basketball']);
    expect(s.leagueOrder('Soccer', ['Premier League', 'La Liga']), ['La Liga', 'Premier League']);
  });

  test('with no order, the followed teams\' sports come first', () {
    s.setPref(lumenSportsPref, jsonEncode({'team_paths': jsonEncode({'86': ['soccer/eng.1']})}));
    expect(s.sportTabOrder, ['Soccer']);
  });

  test('an order set on this PC wins', () {
    s.setPref(lumenSportsPref, jsonEncode({'league_order': ['Premier League']}));
    s.setSportTabOrder(['Hockey']);
    expect(s.sportTabOrder, ['Hockey']);
  });
}
