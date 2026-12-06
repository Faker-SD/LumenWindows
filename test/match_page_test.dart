import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/match_model.dart';
import 'package:vesper/core/data/match_data.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/game.dart';
import 'package:vesper/screens/feed_search.dart' show feedsInPlace;
import 'package:vesper/screens/guide_preview.dart' show previewsOff;
import 'package:vesper/ui/look.dart';

import 'match_fixture.dart';

void main() {
  // A widget test's clock cannot wait on the isolate that finds a game's feeds.
  feedsInPlace = true;
  TestWidgetsFlutterBinding.ensureInitialized();

  // Real type, because the default test font is far wider than anything shipped.
  setUpAll(() async {
    // A game page now previews its best feed by itself; tests have no video engine.
    previewsOff = true;
    final l = FontLoader(uiFont ?? 'Roboto');
    for (final f in ['C:/Windows/Fonts/segoeui.ttf', 'C:/Windows/Fonts/segoeuib.ttf', if (uiFont == null) ...['/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf']]) {
      if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  });

  group('fetching', () {
    late Store s;
    final g = {'id': 'NBA:9', 'league': 'NBA', 'state': 'post'};

    setUp(() {
      final dir = Directory.systemTemp.createTempSync('vm');
      s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    });

    tearDown(() async {
      await s.refreshScores(days: 8);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      s.dispose();
    });

    test('one game asks once and the next caller gets the kept reply', () async {
      var asked = 0;
      await http.runWithClient(
        () async {
          final both = await Future.wait([s.matchFor(g), s.matchFor(g)]);
          await s.matchFor(g);
          expect(both.first?.lineups, hasLength(2));
        },
        () => MockClient((_) async {
          asked++;
          return http.Response(soccerReply(), 200);
        }),
      );
      expect(asked, 1);
      expect(s.matchKnown(g)?.lineups, hasLength(2));
    });

    test('a failed fetch keeps what was already known', () async {
      s.keepMatch('NBA:9', fullMatch(), keepS: 0);
      await http.runWithClient(() async {
        final got = await s.matchFor(g);
        expect(got?.lineups, hasLength(2));
      }, () => MockClient((_) async => http.Response('nope', 500)));
    });

    test('a dropped connection gives null rather than an error', () async {
      await http.runWithClient(() async {
        expect(await s.matchFor(g), isNull);
      }, () => MockClient((_) async => throw const SocketException('down')));
    });

    test('sports turned off asks nothing', () async {
      var asked = 0;
      s.setPref('sports_enabled', '0');
      await http.runWithClient(() async {
        expect(await s.matchFor(g), isNull);
      }, () => MockClient((_) async {
        asked++;
        return http.Response('{}', 200);
      }));
      expect(asked, 0);
    });

    test('a big reply is read away from this isolate and comes back whole', () async {
      final padded = jsonEncode({...(jsonDecode(soccerReply()) as Map), 'news': 'x' * 40000});
      await http.runWithClient(() async {
        final got = await s.matchFor(g);
        expect(got?.moments, hasLength(6));
      }, () => MockClient((_) async => http.Response(padded, 200)));
    });
  });

  group('the page', () {
    Widget app(Store s, Widget child) => StoreScope(
      store: s,
      child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: child)),
    );

    Store store() {
      final dir = Directory.systemTemp.createTempSync('vm');
      return Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    }

    Future<void> close(Store s) async {
      await s.refreshScores(days: 8);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      s.dispose();
    }

    void addGame(Store s, String id, String state, {String league = 'Premier League', String kind = 'team', String sport = 'Soccer', String? event, String? round, String home = 'Chelsea', String away = 'Arsenal', String? winner, int? start}) => s.db.execute(
      'INSERT INTO game (id, league, sport, kind, event, round, home, away, state, clock, start_at, winner, home_lines, away_lines) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [id, league, sport, kind, event, round, home, away, state, state == 'post' ? 'Final' : 'Set 2', start ?? nowS() - 3600, winner, kind == 'duel' ? '6,6' : null, kind == 'duel' ? '4,3' : null],
    );

    void size(WidgetTester t) {
      t.view.physicalSize = const Size(1500, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
    }

    testWidgets('tabs offer only what the game has, and every one opens', (t) async {
      size(t);
      final s = (await t.runAsync(() async => store()))!;
      addGame(s, 'Premier League:500', 'post');
      s.keepMatch('Premier League:500', fullMatch());
      await t.pumpWidget(app(s, const GameScreen(id: 'Premier League:500')));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Summary'), findsOneWidget, reason: 'a soccer game has its timeline and stats on one tab');
      expect(find.text('Leaderboard'), findsNothing);
      expect(find.text('Possession'), findsOneWidget, reason: 'a finished game opens on its stats');
      for (final tab in ['Lineups', 'Table', 'Form', 'Summary']) {
        await t.tap(find.text(tab));
        await t.pump(const Duration(milliseconds: 500));
        expect(t.takeException(), isNull, reason: tab);
      }
      expect(find.text('assist by Lavia'), findsOneWidget, reason: 'soccer reads down a centre line');
      expect(find.text('HT  0 - 0'), findsOneWidget, reason: 'half time splits the halves, with the score at the break');
      expect(find.text('FT  2 - 0'), findsOneWidget, reason: 'soccer reads home first, as on the board');
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => close(s));
    });

    for (final width in const [1500.0, 916.0]) {
      testWidgets('every part lays out at ${width.toInt()} wide', (t) async {
        t.view.physicalSize = Size(width, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final s = (await t.runAsync(() async => store()))!;
        addGame(s, 'NBA:7', 'in', league: 'NBA', sport: 'Basketball', home: 'A team with a rather long name indeed', away: 'Another team with a long name');
        final long = 'A very long description of what happened on this play that goes on for a while and wraps ' * 2;
        final full = fullMatch();
        s.keepMatch(
          'NBA:7',
          MatchData(
            id: '7',
            state: 'in',
            moments: [Moment(when: 'Top 12th 10:36', title: long, note: long, side: 'away', score: '101-100')],
            winHome: [for (var i = 0; i < 40; i++) i / 39],
            stats: const [StatPair('A stat with quite a long label to fit', '1,234-5,678', '1,234-5,678', 0.5)],
            lineups: const [
              Lineup(side: 'away', team: 'A team with a rather long name indeed', formation: '4-2-3-1', starters: [Player('A player with a very long name indeed for a jersey', jersey: '99', position: 'CD-L')], bench: [Player('Sub')]),
              Lineup(side: 'home', team: 'Home', starters: [Player('B')]),
            ],
            tables: const [
              PlayerTable(side: 'away', title: 'Players', columns: ['MIN', 'PTS', 'REB', 'AST', 'FG', '3PT'], rows: [PlayerRow('A player with a very long name', ['34', '31', '7', '5', '12-22', '3-10'])]),
            ],
            standings: full.standings,
            form: full.form,
            meetings: full.meetings,
            series: full.series,
          ),
        );
        await t.pumpWidget(app(s, const GameScreen(id: 'NBA:7')));
        await t.pump(const Duration(milliseconds: 500));
        for (final tab in ['Timeline', 'Stats', 'Lineups', 'Table', 'Form']) {
          await t.ensureVisible(find.text(tab));
          await t.pump();
          await t.tap(find.text(tab));
          await t.pump(const Duration(milliseconds: 500));
          expect(t.takeException(), isNull, reason: tab);
        }
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() => close(s));
      });
    }

    testWidgets('a leaderboard opens short and shows the whole field on request', (t) async {
      size(t);
      final s = (await t.runAsync(() async => store()))!;
      addGame(s, 'PGA Tour:8', 'in', league: 'PGA Tour', sport: 'Golf', kind: 'field', event: 'Open', round: 'Round 3');
      s.keepMatch(
        'PGA Tour:8',
        MatchData(
          id: '8',
          state: 'in',
          board: Leaderboard(title: 'Leaderboard', rows: [for (var i = 1; i <= 30; i++) BoardRow(pos: '$i', name: 'Golfer $i', total: '-${31 - i}', today: '-2', thru: '12')]),
        ),
      );
      await t.pumpWidget(app(s, const GameScreen(id: 'PGA Tour:8')));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Golfer 15'), findsOneWidget);
      expect(find.text('Golfer 16'), findsNothing);
      await t.tap(find.text('Show all 30'));
      await t.pump(const Duration(milliseconds: 500));
      await t.scrollUntilVisible(find.text('Golfer 16'), 200, scrollable: find.ancestor(of: find.text('Golfer 15'), matching: find.byType(Scrollable)).first);
      expect(find.text('Golfer 16'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => close(s));
    });

    testWidgets('a live game asks again only while its page is on screen', (t) async {
      size(t);
      final s = (await t.runAsync(() async => store()))!;
      addGame(s, 'Premier League:9', 'in');
      var asked = 0;
      final covered = ValueNotifier(false);
      await http.runWithClient(() async {
        await t.pumpWidget(
          app(
            s,
            ValueListenableBuilder<bool>(
              valueListenable: covered,
              builder: (_, c, child) => TickerMode(enabled: !c, child: child!),
              child: const GameScreen(id: 'Premier League:9'),
            ),
          ),
        );
        await t.pump();
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        expect(asked, 1);
        s.keepMatch('Premier League:9', fullMatch(), keepS: 0);
        covered.value = true;
        await t.pump();
        await t.pump(const Duration(seconds: 50));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        expect(asked, 1, reason: 'the player covers this page and nothing should poll');
        covered.value = false;
        await t.pump();
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        expect(asked, 2, reason: 'coming back catches up at once');
      }, () => MockClient((_) async {
        asked++;
        return http.Response(jsonEncode({'header': header('in')}), 200);
      }));
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => close(s));
    });

    testWidgets('a game with no detail leaves the page as it was', (t) async {
      size(t);
      final s = (await t.runAsync(() async => store()))!;
      addGame(s, 'Premier League:501', 'pre', start: nowS() + 3600);
      await t.pumpWidget(app(s, const GameScreen(id: 'Premier League:501')));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('No feed found'), findsOneWidget);
      expect(find.text('Timeline'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => close(s));
    });

    testWidgets('hiding scores empties the centre until the score is shown', (t) async {
      size(t);
      final s = (await t.runAsync(() async => store()))!;
      addGame(s, 'Premier League:500', 'post');
      s.keepMatch('Premier League:500', fullMatch());
      s.setHideScores(true);
      await t.pumpWidget(app(s, const GameScreen(id: 'Premier League:500')));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Summary'), findsNothing);
      expect(find.text('Stats'), findsNothing);
      expect(find.text('Table'), findsNothing);
      expect(find.textContaining('Palmer. Assist'), findsNothing);
      expect(find.textContaining('leads series'), findsNothing);
      expect(find.textContaining('stays hidden'), findsOneWidget);
      await t.tap(find.text('Show score'));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Summary'), findsOneWidget);
      expect(find.textContaining('stays hidden'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => close(s));
    });

    testWidgets('a fight card keeps results of other bouts hidden', (t) async {
      size(t);
      final s = (await t.runAsync(() async => store()))!;
      addGame(s, 'UFC:1', 'post', league: 'UFC', sport: 'Fighting', kind: 'duel', event: 'Fight Night', round: 'Flyweight', home: 'Lee', away: 'Kim', winner: 'home');
      addGame(s, 'UFC:2', 'post', league: 'UFC', sport: 'Fighting', kind: 'duel', event: 'Fight Night', round: 'Welterweight', home: 'Ono', away: 'Ray', winner: 'away');
      addGame(s, 'UFC:3', 'pre', league: 'UFC', sport: 'Fighting', kind: 'duel', event: 'Fight Night', round: 'Lightweight', home: 'Dee', away: 'Fox', start: nowS() + 3600);
      s.setHideScores(true);
      await t.pumpWidget(app(s, const GameScreen(id: 'UFC:1')));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Fight card'), findsOneWidget);
      expect(find.text('Welterweight'), findsOneWidget);
      expect(find.text('Finished'), findsWidgets);
      expect(find.text('4-6 3-6'), findsNothing);
      final ray = t.widget<Text>(find.text('Ray'));
      final ono = t.widget<Text>(find.text('Ono'));
      expect(ray.style?.fontWeight, ono.style?.fontWeight, reason: 'a bolder name would give the winner away');
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => close(s));
    });

    testWidgets('a tennis round shows sets only when scores are on', (t) async {
      size(t);
      final s = (await t.runAsync(() async => store()))!;
      for (final (id, away) in [('ATP:1', 'Alex'), ('ATP:2', 'Bea')]) {
        addGame(s, id, 'post', league: 'ATP', sport: 'Tennis', kind: 'duel', event: 'Paris', round: 'Quarterfinal', home: 'Home $away', away: away, winner: 'home');
      }
      addGame(s, 'ATP:3', 'pre', league: 'ATP', sport: 'Tennis', kind: 'duel', event: 'Paris', round: 'Final', home: 'Home Alex', away: 'Cid', start: nowS() + 3600);
      await t.pumpWidget(app(s, const GameScreen(id: 'ATP:1')));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('This round'), findsOneWidget);
      // League this round lists the same round's games too.
      expect(find.text('Bea'), findsWidgets);
      expect(find.text('4-6 3-6'), findsNWidgets(2));
      expect(find.text('Coming up for these players'), findsOneWidget);
      s.setHideScores(true);
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Bea'), findsOneWidget);
      expect(find.text('4-6 3-6'), findsNothing);
      expect(find.text('Coming up for these players'), findsNothing, reason: 'who plays next has won this match');
      expect(find.text('Cid'), findsNothing, reason: 'the next round is not this round');
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => close(s));
    });
  });
}
