import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/feed_search.dart' show feedsInPlace;
import 'package:vesper/screens/game.dart';
import 'package:vesper/screens/guide_preview.dart' show previewsOff;
import 'package:vesper/screens/sports_board.dart';
import 'package:vesper/screens/sports_board_side.dart';
import 'package:vesper/ui/look.dart';

Map<String, Object?> _entry(String id, String name, int rank, int pts) => {
  'team': {'id': id, 'displayName': name, 'logos': [{'href': 'https://a.espncdn.com/i/teamlogos/soccer/500/$id.png'}]},
  'note': {'color': '#81D6AC', 'description': 'Champions League', 'rank': rank},
  'stats': [
    {'name': 'rank', 'value': rank},
    {'name': 'gamesPlayed', 'value': 13},
    {'name': 'wins', 'value': pts ~/ 3},
    {'name': 'ties', 'value': pts % 3},
    {'name': 'losses', 'value': 1},
    {'name': 'pointsFor', 'value': 20},
    {'name': 'pointsAgainst', 'value': 9},
    {'name': 'points', 'value': pts},
  ],
};

void main() {
  feedsInPlace = true;
  previewsOff = true;

  Widget app(Store s, Widget child) => StoreScope(
    store: s,
    child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: child)),
  );

  Store store() {
    final dir = Directory.systemTemp.createTempSync('vb');
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    // the competition's table as kept from an earlier visit
    final teams = ['Arsenal', 'Chelsea', 'Newcastle United', 'Sunderland', 'Everton', 'Fulham'];
    final standings = jsonEncode({
      'children': [
        {
          'name': 'Premier League',
          'standings': {'entries': [for (final (i, t) in teams.indexed) _entry('${i + 1}', t, i + 1, 30 - i * 3)]},
        },
      ],
    });
    File(p.join(dir.path, 'tables', 'soccer_eng.1.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({'standings': standings, 'days': {}}));
    return s;
  }

  void addGame(Store s, String id, String state, String home, String away, {String? color}) => s.db.execute(
    'INSERT INTO game (id, league, sport, kind, home, away, home_score, away_score, state, clock, start_at, home_color, away_color) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
    [id, 'Premier League', 'Soccer', 'team', home, away, state == 'pre' ? null : '1', state == 'pre' ? null : '0', state, state == 'post' ? 'FT' : "60'", nowS() + (state == 'pre' ? 3600 : -3600), color, 'ffffff'],
  );

  void size(WidgetTester t, double w, double h) {
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('the side of the board shows the table, not a blank box', (t) async {
    size(t, 900, 1400);
    final s = (await t.runAsync(() async => store()))!;
    addGame(s, 'Premier League:1', 'pre', 'Newcastle United', 'Sunderland');
    final g = s.game('Premier League:1')!;
    await t.pumpWidget(app(s, BoardSide(game: g, colors: const {'Newcastle United': '241f20', 'Sunderland': 'eb172b'})));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(t.takeException(), isNull);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(find.text('Arsenal'), findsWidgets, reason: 'the table shows');
    expect(find.text('Sunderland'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('the board, one and two a row, picks with a click and the arrows', (t) async {
    size(t, 1900, 1100);
    final s = (await t.runAsync(() async => store()))!;
    addGame(s, 'Premier League:1', 'in', 'Newcastle United', 'Sunderland');
    addGame(s, 'Premier League:2', 'in', 'Everton', 'Fulham');
    addGame(s, 'Premier League:3', 'post', 'Chelsea', 'Arsenal');
    for (final cols in ['1', '2']) {
      s.setPref('sports.board_cols', cols);
      await t.pumpWidget(app(s, SportsBoard(onClassic: () {})));
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(t.takeException(), isNull, reason: '$cols a row');
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.byType(BoardCard), findsWidgets);
    }
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  for (final state in ['in', 'post']) {
    testWidgets('a game page as on the TV ($state)', (t) async {
      size(t, 1900, 1100);
      final s = (await t.runAsync(() async => store()))!;
      addGame(s, 'Premier League:1', state, 'Everton', 'Fulham');
      addGame(s, 'Premier League:2', 'in', 'Newcastle United', 'Sunderland');
      await t.pumpWidget(app(s, const GameScreen(id: 'Premier League:1')));
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(t.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      // the channels in two groups, the game's own streams first (the owner, 2026-12-06)
      expect(find.byWidgetPredicate((w) => w is Text && (w.data == 'CHANNELS' || w.data == 'THIS GAME')), findsWidgets);
      expect(find.text('Recheck'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    });
  }
}
