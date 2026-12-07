import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/home_data.dart';
import 'package:vesper/core/data/look_data.dart' show providerVodPref, LookData;
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/data/sports_layout_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/game.dart';
import 'package:vesper/screens/feed_search.dart' show feedsInPlace;
import 'package:vesper/screens/guide_preview.dart' show previewsOff;
import 'package:vesper/screens/home.dart';
import 'package:vesper/screens/sports.dart';
import 'package:vesper/screens/sports_board_card.dart' show BoardCard;
import 'package:vesper/screens/sports_fold.dart';
import 'package:vesper/ui/look.dart';

Store _store() {
  final dir = Directory.systemTemp.createTempSync('vh');
  final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
  s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'Test', 'm3u')");
  // These rows hold the TV source's own movies and series, which start hidden.
  s.setPref(providerVodPref, '1');
  return s;
}

// The store fetches scores in the background from the moment it opens.
Future<void> _close(Store s) async {
  await s.refreshScores(days: 8);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  s.dispose();
}

void _item(Store s, String id, String kind, String title, {int? added, String? logo, int hidden = 0}) => s.db.execute(
  'INSERT INTO item (id, source_id, kind, name, title, url, logo, added_at, hidden, seen_at) VALUES (?, 1, ?, ?, ?, ?, ?, ?, ?, 0)',
  [id, kind, title, title, 'http://example.test/$id', logo, added, hidden],
);

void _game(Store s, String id, String state, int start, {String league = 'NBA', String home = 'Golden State Warriors', String away = 'Los Angeles Lakers', String homeShort = 'GS', String awayShort = 'LAL'}) => s.db.execute(
  'INSERT INTO game (id, league, home, away, home_short, away_short, home_score, away_score, state, clock, start_at, networks) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
  [id, league, home, away, homeShort, awayShort, '101', '99', state, 'Q3 4:10', start, 'ESPN'],
);

void main() {
  // A widget test's clock cannot wait on the isolate that finds a game's feeds.
  feedsInPlace = true;
  TestWidgetsFlutterBinding.ensureInitialized();

  // Real type, because the default test font is far wider than anything shipped.
  setUpAll(() async {
    final l = FontLoader(uiFont ?? 'Roboto');
    for (final f in ['C:/Windows/Fonts/segoeui.ttf', 'C:/Windows/Fonts/segoeuib.ttf', if (uiFont == null) ...['/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf']]) {
      if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  });

  group('home layout', () {
    test('defaults, saves, and keeps Spotlight on top', () {
      final s = _store();
      addTearDown(() => _close(s));
      expect(s.homeLayout().map((e) => e.id), homeSections.keys);
      final list = s.homeLayout();
      list.insert(1, list.removeLast()..on = false);
      s.saveHomeLayout(list);
      final back = s.homeLayout();
      expect(back[1].id, 'series');
      expect(back[1].on, isFalse);
      expect(back.first.id, 'spotlight');
      s.setPref('home.sections', 'movies,ghost,-spotlight');
      final odd = s.homeLayout();
      expect(odd.first.id, 'spotlight');
      expect(odd.first.on, isFalse);
      expect(odd[1].id, 'movies');
      expect(odd.length, homeSections.length);
      s.resetHomeLayout();
      expect(s.homeLayout().map((e) => e.id), homeSections.keys);
    });

    test('every section says what it holds', () {
      expect(homeNotes.keys.toSet(), homeSections.keys.toSet());
    });

    test('the heading follows the day and the hour', () {
      expect(greetingFor(DateTime(2026, 10, 31, 14)), 'Saturday afternoon');
      expect(greetingFor(DateTime(2026, 11, 1, 8)), 'Sunday morning');
      expect(greetingFor(DateTime(2026, 11, 1, 19)), 'Sunday evening');
      expect(greetingFor(DateTime(2026, 11, 2, 2)), 'Monday night');
      expect(greetingFor(DateTime(2026, 11, 2, 22)), 'Monday night');
    });
  });

  group('home rows', () {
    test('recent media is newest first and leaves out hidden items', () {
      final s = _store();
      addTearDown(() => _close(s));
      _item(s, 'old', 'movie', 'Old', added: 10);
      _item(s, 'new', 'movie', 'New', added: 20);
      _item(s, 'none', 'movie', 'Undated');
      _item(s, 'gone', 'movie', 'Gone', added: 30, hidden: 1);
      expect(s.recentMedia('movie').map((m) => m['id']), ['new', 'old', 'none']);
    });

    test('continue watching merges live, movies and episodes by recency', () {
      final s = _store();
      addTearDown(() => _close(s));
      _item(s, 'ch', 'live', 'Channel');
      _item(s, 'half', 'movie', 'Half', logo: 'http://example.test/a.png');
      _item(s, 'done', 'movie', 'Done');
      _item(s, 'show', 'series', 'Show');
      s.db.execute("INSERT INTO episode (id, show_id, season, number, url) VALUES ('e1', 'show', 1, 1, 'u'), ('e2', 'show', 1, 2, 'u')");
      s.db.execute('INSERT INTO watched (item_id, at) VALUES (?, 300)', ['ch']);
      s.db.execute("INSERT INTO resume (item_id, pos_ms, len_ms, at) VALUES ('half', 1800000, 3600000, 200), ('done', 3590000, 3600000, 250), ('e1', 60000, 1200000, 100), ('e2', 90000, 1200000, 150)");
      final rows = s.continueWatching();
      expect(rows.map((r) => r.kind), ['live', 'movie', 'episode']);
      expect(rows[1].progress, 0.5);
      expect(rows[1].subtitle, '30 min left');
      expect(rows[2].subtitle, 'S1 E2', reason: 'only the latest episode of a show');
    });

    test('hidden channels leave Continue watching and Starred', () {
      final s = _store();
      addTearDown(() => _close(s));
      _item(s, 'ch', 'live', 'Channel', hidden: 1);
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('ch', 1)");
      s.db.execute("INSERT INTO star (item_id, at) VALUES ('ch', 1)");
      expect(s.continueWatching(), isEmpty);
      expect(s.starredChannels(), isEmpty);
    });

    test('a preview does not count as watching', () async {
      final s = _store();
      addTearDown(() => _close(s));
      _item(s, 'a', 'live', 'Fresh');
      _item(s, 'b', 'live', 'Seen');
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('b', 5)");
      expect((await s.previewOf(const Slide('channel', {'id': 'a'})))?.url, 'http://example.test/a');
      await s.previewOf(const Slide('channel', {'id': 'b'}));
      expect(s.sql('SELECT item_id, at FROM watched'), [
        {'item_id': 'b', 'at': 5},
      ]);
    });

    test('spotlight mixes kinds, needs art for titles, and stops at eight', () {
      final s = _store();
      addTearDown(() => _close(s));
      _game(s, 'g', 'in', nowS());
      for (var i = 0; i < 12; i++) {
        _item(s, 'm$i', 'movie', 'Movie $i', added: 100 - i, logo: i == 0 ? null : 'http://example.test/$i.png');
        _item(s, 't$i', 'series', 'Show $i', added: 100 - i, logo: 'http://example.test/t$i.png');
      }
      final slides = s.shelves().slides;
      expect(slides.first.kind, 'game');
      expect(slides.length, lessThanOrEqualTo(8));
      expect(slides.map((e) => e.kind).toSet(), {'game', 'movie', 'series'});
      expect(slides.where((e) => e.kind == 'movie').every((e) => e.row['logo'] != null), isTrue);
    });

    test('the TV source\'s movies and series stay off Home until turned on', () {
      final s = _store();
      addTearDown(() => _close(s));
      s.setPref(providerVodPref, '');
      _item(s, 'm', 'movie', 'Hidden Film', logo: 'http://example.test/m.png');
      _item(s, 't', 'series', 'Hidden Show', logo: 'http://example.test/t.png');
      expect(s.showProviderVod, isFalse);
      expect(s.shelves().movies, isEmpty);
      expect(s.shelves().series, isEmpty);
      expect(s.shelves().slides.where((e) => e.kind == 'movie' || e.kind == 'series'), isEmpty);
      expect(s.shownActions(), isNot(contains('movies')));
      expect(s.menuLeftOut, containsAll(['/movies', '/series']));
      expect(s.menuHiddenByPerson, isEmpty, reason: 'the Hidden row does not offer them');
      s.setPref(providerVodPref, '1');
      expect(s.shelves().movies, hasLength(1));
      expect(s.shownActions(), containsAll(['movies', 'series']));
      expect(s.menuLeftOut, isEmpty);
    });

    test('kept rows refresh once asked', () {
      final s = _store();
      addTearDown(() => _close(s));
      expect(s.shelves().movies, isEmpty);
      _item(s, 'm', 'movie', 'Later');
      expect(s.shelves().movies, isEmpty);
      s.freshenShelves();
      expect(s.shelves().movies.length, 1);
    });
  });

  group('sports', () {
    test('sections ignore games the score feed left behind', () {
      final s = _store();
      addTearDown(() => _close(s));
      final now = nowS();
      _game(s, 'live', 'in', now - 1800);
      _game(s, 'stuck', 'in', now - 2 * 86400);
      _game(s, 'old-pre', 'pre', now - 86400);
      _game(s, 'done', 'post', now - 7200);
      _game(s, 'older', 'post', now - 3 * 86400);
      _game(s, 'far', 'pre', now + 2 * 86400);
      _game(s, 'beyond', 'pre', now + 6 * 86400);
      final b = s.board();
      expect(b.live.map((g) => g['id']), ['live']);
      expect(b.finished.map((g) => g['id']), ['done']);
      expect(b.soon.map((g) => g['id']), ['far']);
      expect(b.all.map((g) => g['id']), isNot(contains('stuck')));
    });

    test('a game left live on an earlier day is asked about again, so it gets its final score', () {
      final s = _store();
      addTearDown(() => _close(s));
      final now = DateTime(2026, 11, 3, 2, 41);
      int at(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
      _game(s, 'last-night', 'in', at(DateTime(2026, 11, 2, 17)));
      _game(s, 'last-night-too', 'in', at(DateTime(2026, 11, 2, 17, 15)));
      _game(s, 'after-midnight', 'in', at(DateTime(2026, 11, 3, 0, 30)));
      _game(s, 'finished', 'post', at(DateTime(2026, 11, 2, 16)));
      _game(s, 'long-gone', 'in', at(DateTime(2026, 10, 25, 17)));
      _game(s, 'not-ours', 'in', at(DateTime(2026, 11, 1, 12)), league: 'No such league');
      _game(s, 'match', 'in', at(DateTime(2026, 11, 1, 12)), league: 'Premier League', home: 'Arsenal', away: 'Chelsea', homeShort: 'ARS', awayShort: 'CHE');
      final days = s.openEarlierDays(now).map((d) => '${d.$1.name} ${d.$2}').toSet();
      expect(days, {'NBA 20261102', 'Premier League 20261101'}, reason: 'one ask per league and day; today is asked anyway');
    });

    test('followed teams come first and survive a league filter', () {
      final s = _store();
      addTearDown(() => _close(s));
      final now = nowS();
      _game(s, 'a', 'in', now - 60);
      _game(s, 'b', 'in', now - 30, home: 'Boston Celtics', away: 'Miami Heat', homeShort: 'BOS', awayShort: 'MIA');
      _game(s, 'c', 'in', now - 10, league: 'Premier League', home: 'Arsenal', away: 'Chelsea', homeShort: 'ARS', awayShort: 'CHE');
      expect(s.board().live.first['id'], 'a');
      s.toggleFollow('NBA:BOS');
      expect(s.board().live.first['id'], 'b');
      expect(s.board().only('Premier League').live.map((g) => g['id']), ['c']);
      s.toggleFollow('NBA:BOS');
      expect(s.followed, isEmpty);
    });

    test('team keys match the catalog and cover teams outside it', () {
      final s = _store();
      addTearDown(() => _close(s));
      _game(s, 'a', 'in', nowS(), league: 'NHL', home: 'Washington Capitals', away: 'New Jersey Devils', homeShort: 'WAS', awayShort: 'NJ');
      expect(gameKeys(s.game('a')!), ['NHL:NJ', 'NHL:WSH']);
      _game(s, 'b', 'in', nowS(), league: 'MLS', home: 'Austin FC', away: 'St. Louis City', homeShort: 'ATX', awayShort: 'STL');
      expect(gameKeys(s.game('b')!), ['MLS:STL', 'MLS:ATX']);
      s.toggleFollow('MLS:ATX');
      s.toggleFollow('NBA:GS');
      expect(s.followedTeams().map((t) => t.name), containsAll(['Austin FC', 'Golden State Warriors']));
      expect(s.findTeams('austin').single.key, 'MLS:ATX');
      expect(s.findTeams('warriors').single.key, 'NBA:GS');
    });

    test('upcoming games are for these teams only', () {
      final s = _store();
      addTearDown(() => _close(s));
      final now = nowS();
      _game(s, 'now', 'in', now);
      _game(s, 'next', 'pre', now + 86400);
      _game(s, 'flip', 'pre', now + 2 * 86400, home: 'Boston Celtics', away: 'Golden State Warriors', homeShort: 'BOS', awayShort: 'GS');
      _game(s, 'other', 'pre', now + 3600, home: 'Boston Celtics', away: 'Miami Heat', homeShort: 'BOS', awayShort: 'MIA');
      expect(s.nextFor(s.game('now')!).map((g) => g['id']), ['next', 'flip']);
    });
  });

  group('screens', () {
    Widget app(Store s, Widget child) => StoreScope(
      store: s,
      child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: child)),
    );

    Store full() {
      final s = _store();
      final now = nowS();
      _game(s, 'live', 'in', now - 600);
      _game(s, 'later', 'pre', now + 600);
      _game(s, 'done', 'post', now - 9000);
      _item(s, 'ch', 'live', 'Open Sport HD');
      s.db.execute("UPDATE item SET guide_id = 'g', logo = 'not a url' WHERE id = 'ch'");
      s.db.execute("INSERT INTO listing (guide_id, start_at, end_at, title, blurb) VALUES ('g', ?, ?, 'A programme with a rather long title that should wrap', 'Some detail about it.')", [now - 60, now + 600]);
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('ch', 1)");
      s.db.execute("INSERT INTO star (item_id, at) VALUES ('ch', 1)");
      for (var i = 0; i < 6; i++) {
        _item(s, 'm$i', 'movie', 'Movie number $i', added: i, logo: i.isEven ? 'http://example.test/$i.png' : null);
        _item(s, 't$i', 'series', 'Show number $i', added: i);
      }
      return s;
    }

    testWidgets('a feed plays in the page only once Preview is pressed, and goes when stopped', (t) async {
      t.view.physicalSize = const Size(1500, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      previewsOff = true;
      addTearDown(() => previewsOff = false);
      final s = (await t.runAsync(() async {
        final s = full();
        _item(s, 'f1', 'live', 'NBA 01: Lakers at Warriors');
        _item(s, 'f2', 'live', 'NBA 02: Lakers at Warriors');
        return s;
      }))!;
      await t.pumpWidget(app(s, const GameScreen(id: 'live')));
      await t.pump();
      expect(find.byWidgetPredicate((w) => w is Text && (w.data == 'CHANNELS' || w.data == 'THIS GAME')), findsWidgets, reason: 'the channels in their groups (the owner, 2026-12-06)');
      expect(t.getTopLeft(find.text('Preview').first).dx, lessThan(t.getTopLeft(find.descendant(of: find.byType(BoardCard), matching: find.text('Los Angeles Lakers')).first).dx), reason: 'the preview sits left of the score');
      expect(find.byTooltip('Watch full screen'), findsNothing, reason: 'the best feed waits a moment before it plays');
      await t.pump(previewDelay);
      expect(find.byTooltip('Watch full screen'), findsOneWidget, reason: 'then plays by itself, even when it is only likely');
      expect(find.text('Previewing'), findsOneWidget, reason: 'the channel previewing is marked in the list');
      await t.tap(find.byTooltip('Stop preview'));
      await t.pump();
      await t.pump(previewDelay);
      expect(find.byTooltip('Watch full screen'), findsNothing, reason: 'a preview the user closed stays closed');
      await t.tap(find.text('Preview').first);
      await t.pump();
      expect(find.byTooltip('Watch full screen'), findsOneWidget);
      expect(find.text('Previewing'), findsOneWidget, reason: 'the channel previewing is marked in the list');
      await t.tap(find.text('Preview').first);
      await t.pump();
      expect(find.text('Previewing'), findsOneWidget, reason: 'another feed takes the preview over');
      expect(find.text('Stop preview'), findsNothing);
      await t.tap(find.byTooltip('Stop preview'));
      await t.pump();
      expect(find.byTooltip('Watch full screen'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => _close(s));
    });

    testWidgets('Sports shows its sections in the order chosen, without the ones turned off', (t) async {
      t.view.physicalSize = const Size(1500, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = (await t.runAsync(() async => full()))!;
      await t.pumpWidget(app(s, const SportsScreen()));
      await t.pump();
      // A section's own heading, not a game card's status of the same words.
      double top(String title) => t.getTopLeft(find.byWidgetPredicate((w) => w is FoldTitle && w.label == title).first).dy;
      expect(top('Live now'), lessThan(top('Today')), reason: 'as it comes');
      expect(find.byWidgetPredicate((w) => w is FoldTitle && w.label == 'Finished'), findsNothing, reason: 'a result stays with its competition, under Today');
      final rest = s.sportsLayout().where((x) => x.id != 'later' && x.id != 'live').toList();
      s.saveSportsLayout([SportsSection('later', true), SportsSection('live', true), ...rest]);
      await t.pump();
      expect(top('Today'), lessThan(top('Live now')), reason: 'Today moved first');
      s.saveSportsLayout([SportsSection('later', true), SportsSection('live', false), ...rest]);
      await t.pump();
      expect(find.text('Live now'), findsNothing);
      // Arrange sections sits in the header's Customize menu.
      final named = find.text('Customize');
      await t.tap(named.evaluate().isNotEmpty ? named : find.byTooltip('Customize'));
      await t.pumpAndSettle();
      await t.tap(find.text('Arrange sections'));
      await t.pumpAndSettle();
      expect(find.text('Customize Sports'), findsOneWidget);
      await t.tap(find.text('Reset'));
      await t.pumpAndSettle();
      expect(s.sportsShown.first, 'teams');
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => _close(s));
    });

    // Three across, the preview beside the score, and one column.
    for (final size in const [Size(1500, 900), Size(1200, 800), Size(916, 582)]) {
      testWidgets('all lay out at ${size.width.toInt()} wide', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final s = (await t.runAsync(() async => full()))!;
        for (final screen in <Widget>[const HomeScreen(), const SportsScreen(), const GameScreen(id: 'live'), const GameScreen(id: 'done'), const GameScreen(id: 'later'), const GameScreen(id: 'lost')]) {
          await t.pumpWidget(app(s, KeyedSubtree(key: UniqueKey(), child: screen)));
          await t.pump(const Duration(milliseconds: 600));
          expect(t.takeException(), isNull, reason: '$screen');
        }
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() => _close(s));
      });
    }

    testWidgets('hide scores reaches every game card and the game page', (t) async {
      t.view.physicalSize = const Size(1500, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = (await t.runAsync(() async => full()))!;
      await t.pumpWidget(app(s, const SportsScreen()));
      expect(find.text('101'), findsWidgets);
      s.setHideScores(true);
      await t.pump();
      expect(find.text('101'), findsNothing);
      await t.pumpWidget(app(s, const GameScreen(id: 'live')));
      await t.pump();
      expect(find.textContaining('101'), findsNothing);
      await t.tap(find.text('Show score'));
      await t.pump();
      expect(find.textContaining('101'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => _close(s));
    });

    testWidgets('picking games shows the channel before anything opens', (t) async {
      t.view.physicalSize = const Size(1500, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = (await t.runAsync(() async => full()))!;
      s.db.execute("UPDATE item SET name = 'NBA Lakers vs Warriors' WHERE id = 'ch'");
      await t.pumpWidget(app(s, const SportsScreen()));
      await t.tap(find.text('Pick for Multi'));
      await t.pump();
      await t.tap(find.byType(GameCard).first);
      await t.pump();
      expect(find.text('1 of 9 games'), findsOneWidget);
      expect(find.textContaining('Sure match'), findsOneWidget);
      expect(find.text('The channel name lists this game'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => _close(s));
    });

    testWidgets('Customize Home hides a row at once', (t) async {
      t.view.physicalSize = const Size(1500, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = (await t.runAsync(() async => full()))!;
      await t.pumpWidget(app(s, const HomeScreen()));
      await t.pump();
      expect(find.text('Continue watching'), findsOneWidget);
      await t.tap(find.text('Customize Home'));
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.byType(Switch).at(1));
      await t.pump();
      await t.tap(find.text('Done'));
      await t.pump(const Duration(milliseconds: 300));
      expect(s.homeLayout()[1].on, isFalse);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => _close(s));
    }, skip: true); // Lumen's Home replaces this Home on the PC (the owner, 2026-12-02)

    testWidgets('quick actions show on Home, and Customize takes one away', (t) async {
      t.view.physicalSize = const Size(1500, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = (await t.runAsync(() async => full()))!;
      await t.pumpWidget(app(s, const HomeScreen()));
      await t.pump();
      expect(find.text(greetingFor(DateTime.now())), findsOneWidget);
      for (final a in homeActions.values) {
        expect(find.widgetWithText(Action0, a.$1), findsOneWidget);
      }
      await t.tap(find.text('Customize Home'));
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.widgetWithText(Tag, 'Multi'));
      await t.pump();
      await t.tap(find.text('Done'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.widgetWithText(Action0, 'Multi'), findsNothing);
      expect(s.shownActions(), isNot(contains('multi')));
      s.resetHomeLayout();
      expect(s.shownActions(), homeActions.keys);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => _close(s));
    }, skip: true); // Lumen's Home replaces this Home on the PC (the owner, 2026-12-02)
  });
}
