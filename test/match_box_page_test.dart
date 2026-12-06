import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/match_parse.dart';
import 'package:vesper/core/data/match_data.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/game.dart';
import 'package:vesper/screens/match_box.dart';
import 'package:vesper/screens/match_game_stats.dart';
import 'package:vesper/screens/guide_preview.dart' show previewsOff;
import 'package:vesper/ui/look.dart';

import 'match_box_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Real type, because the default test font is far wider than anything shipped.
  setUpAll(() async {
    previewsOff = true;
    final l = FontLoader(uiFont ?? 'Roboto');
    for (final f in ['C:/Windows/Fonts/segoeui.ttf', 'C:/Windows/Fonts/segoeuib.ttf', if (uiFont == null) ...['/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf']]) {
      if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  });

  Widget app(Store s, Widget child) => StoreScope(
    store: s,
    child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: child)),
  );

  Store store() {
    final dir = Directory.systemTemp.createTempSync('vb');
    return Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
  }

  Future<void> close(Store s) async {
    await s.refreshScores(days: 8);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    s.dispose();
  }

  void addGame(Store s, String id, String league, String sport, String state) => s.db.execute(
    'INSERT INTO game (id, league, sport, kind, home, away, home_short, away_short, state, clock, start_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
    [id, league, sport, 'team', 'Celtics', 'Lakers', 'BOS', 'LAL', state, state == 'post' ? 'Final' : 'Q3 4:00', nowS() - 3600],
  );

  void size(WidgetTester t, double width) {
    t.view.physicalSize = Size(width, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> open(WidgetTester t, String tab) async {
    await t.ensureVisible(find.text(tab));
    await t.pump();
    await t.tap(find.text(tab));
    await t.pump(const Duration(milliseconds: 500));
  }

  // A phone is checked on the parts alone below: the game page's own preview
  // box already overflows at phone width, before the match centre.
  for (final width in const [390.0, 375.0]) {
    testWidgets('the stats and box score fit a phone ${width.toInt()} wide', (t) async {
      size(t, width);
      final s = (await t.runAsync(() async => store()))!;
      final v = parseSummary(basketballReply(), '70', 'Basketball');
      const g = {'id': 'NBA:70', 'league': 'NBA', 'sport': 'Basketball', 'state': 'post', 'home': 'Boston Celtics', 'away': 'Los Angeles Lakers', 'home_short': 'BOS', 'away_short': 'LAL'};
      await t.pumpWidget(
        app(
          s,
          ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [GameStatsTab(v, g), const SizedBox(height: 12), BoxScorePart(v, g)],
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      expect(find.text('Scoring by quarter'), findsOneWidget);
      expect(find.text('PTS'), findsWidgets, reason: 'even a phone keeps minutes and points');
      expect(find.text('+/-'), findsNothing, reason: 'columns past the room are left off');
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => close(s));
      // Sized to Windows' own type (Segoe UI); another machine's stand-in is wider and would not fit a phone.
    }, skip: !Platform.isWindows);
  }

  for (final width in const [1500.0, 916.0]) {
    testWidgets('a basketball game opens on its stats and has a box score, at ${width.toInt()} wide', (t) async {
      size(t, width);
      final s = (await t.runAsync(() async => store()))!;
      addGame(s, 'NBA:70', 'NBA', 'Basketball', 'post');
      s.keepMatch('NBA:70', parseSummary(basketballReply(), '70', 'Basketball'));
      await t.pumpWidget(app(s, const GameScreen(id: 'NBA:70')));
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), isNull);
      expect(find.text('Scoring by quarter'), findsOneWidget, reason: 'a finished game opens on its stats');
      expect(find.text('OT'), findsOneWidget);
      expect(find.text('Game leaders'), findsOneWidget);
      expect(find.text('Points in the paint'), findsOneWidget);
      await open(t, 'Box score');
      expect(t.takeException(), isNull);
      expect(find.text('Starters'), findsOneWidget);
      expect(find.text('Bench'), findsOneWidget);
      expect(find.text('A. Star'), findsOneWidget);
      expect(find.text("Coach's decision"), findsOneWidget);
      expect(find.text('Team'), findsOneWidget);
      expect(find.text('MIN'), findsWidgets);
      expect(find.text('PTS'), findsWidgets, reason: 'even a phone keeps minutes and points');
      expect(find.text('+/-'), findsWidgets, reason: 'a wide screen has every column');
      // The other team, from the picker over the tables.
      final picker = find.byWidgetPredicate((w) => w is Picker0<String>);
      await t.tap(find.descendant(of: picker, matching: find.text('Celtics')));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('H. Home'), findsOneWidget);
      expect(find.text('A. Star'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => close(s));
    });
  }

  testWidgets('a football timeline reads quarter by quarter, team and clock on each play', (t) async {
    size(t, 1500);
    final s = (await t.runAsync(() async => store()))!;
    addGame(s, 'NFL:71', 'NFL', 'Football', 'post');
    s.keepMatch('NFL:71', parseSummary(footballReply(), '71', 'Football'));
    await t.pumpWidget(app(s, const GameScreen(id: 'NFL:71')));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Time of possession'), findsOneWidget);
    await open(t, 'Timeline');
    expect(find.text('Scoring summary'), findsOneWidget);
    expect(find.text('1st quarter'), findsOneWidget);
    expect(find.text('2nd quarter'), findsOneWidget);
    expect(find.text('10:23'), findsOneWidget);
    await open(t, 'Box score');
    expect(find.text('Passing'), findsOneWidget);
    expect(find.text('Q. Back'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => close(s));
  });

  testWidgets('a hockey game shows saves and power plays, and its goalies in the box score', (t) async {
    size(t, 1500);
    final s = (await t.runAsync(() async => store()))!;
    addGame(s, 'NHL:72', 'NHL', 'Hockey', 'post');
    s.keepMatch('NHL:72', parseSummary(hockeyReply(), '72', 'Hockey'));
    await t.pumpWidget(app(s, const GameScreen(id: 'NHL:72')));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Scoring by period'), findsOneWidget);
    expect(find.text('Saves'), findsOneWidget);
    expect(find.text('1/4'), findsOneWidget);
    await open(t, 'Box score');
    expect(find.text('Goalies'), findsOneWidget);
    expect(find.text('Forwards'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => close(s));
  });

  testWidgets('a baseball game has runs, hits and errors, and batting and pitching', (t) async {
    size(t, 1500);
    final s = (await t.runAsync(() async => store()))!;
    addGame(s, 'MLB:73', 'MLB', 'Baseball', 'post');
    s.keepMatch('MLB:73', parseSummary(baseballReply(), '73', 'Baseball'));
    await t.pumpWidget(app(s, const GameScreen(id: 'MLB:73')));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Scoring by inning'), findsOneWidget);
    for (final h in ['R', 'H', 'E']) {
      expect(find.text(h), findsWidgets);
    }
    await open(t, 'Box score');
    expect(find.text('Batting'), findsOneWidget);
    expect(find.text('Pitching'), findsOneWidget);
    expect(find.text('Z. Lead'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => close(s));
  });

  testWidgets('hiding scores keeps the box score and line score off until the score is shown', (t) async {
    size(t, 1500);
    final s = (await t.runAsync(() async => store()))!;
    addGame(s, 'NBA:74', 'NBA', 'Basketball', 'post');
    s.keepMatch('NBA:74', parseSummary(basketballReply(), '74', 'Basketball'));
    s.setHideScores(true);
    await t.pumpWidget(app(s, const GameScreen(id: 'NBA:74')));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Box score'), findsNothing);
    expect(find.text('Stats'), findsNothing);
    expect(find.text('Scoring by quarter'), findsNothing);
    expect(find.text('A. Star'), findsNothing);
    expect(find.text('34 PTS'), findsNothing);
    expect(find.textContaining('stays hidden'), findsOneWidget);
    await t.tap(find.text('Show score'));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Box score'), findsOneWidget);
    expect(find.text('Scoring by quarter'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => close(s));
  });

  testWidgets('before tip off the stats are season ones, with season leaders and no box score', (t) async {
    size(t, 1500);
    final s = (await t.runAsync(() async => store()))!;
    addGame(s, 'NBA:75', 'NBA', 'Basketball', 'pre');
    s.keepMatch('NBA:75', parseSummary(basketballReply(state: 'pre'), '75', 'Basketball'));
    await t.pumpWidget(app(s, const GameScreen(id: 'NBA:75')));
    await t.pump(const Duration(milliseconds: 500));
    await open(t, 'Stats');
    expect(find.text('Season leaders'), findsOneWidget);
    expect(find.text('Box score'), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => close(s));
  });
}
