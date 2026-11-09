import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'demo_source.dart';
import 'package:vesper/core/brain/teams.dart';
import 'package:vesper/core/data/for_you_data.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/data/sports_layout_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/alerts.dart';
import 'package:vesper/screens/guide_preview.dart' show previewsOff;
import 'package:vesper/screens/page_search.dart';
import 'package:vesper/screens/sports.dart';
import 'package:vesper/screens/sports_refresh.dart';
import 'package:vesper/screens/sports_tray.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

// The Sports page by remote alone: arrows, OK, Back and the menu key. The
// shared moves are in tv_test.dart; these are the Sports page's own.

typedef K = LogicalKeyboardKey;

class _App {
  _App(this.t, this.store, this.router);
  final WidgetTester t;
  final Store store;
  final GoRouter router;
  String get path => router.state.uri.path;
}

Future<Store> _store(WidgetTester t) async {
  final dir = Directory.systemTemp.createTempSync('vsportstv');
  return (await t.runAsync(() async {
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    expect(await s.addPlaylist(await s.demoPlaylist()), isNull);
    s.setForYouSetup('done');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final now = nowS();
    for (final (id, league, home, away, c) in [
      ('a', 'NBA', 'Golden State Warriors', 'Los Angeles Lakers', 'Q3 4:10'),
      ('b', 'NBA', 'City Lights', 'Lake Kings', 'Q4 2:40'),
      ('c', 'Premier League', 'Northgate FC', 'Southport', "62'"),
    ]) {
      s.db.execute("INSERT INTO game (id, league, home, away, home_short, away_short, home_score, away_score, state, clock, start_at, networks, sport, kind) VALUES (?,?,?,?,'H','A','1','2','in',?,?,'Open Sport',CASE ? WHEN 'NBA' THEN 'Basketball' ELSE 'Soccer' END,'team')", [id, league, home, away, c, now, league]);
    }
    return s;
  }))!;
}

Future<_App> _boot(WidgetTester t) async {
  t.view.physicalSize = const Size(1920, 1080);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final store = await _store(t);
  final root = GlobalKey<NavigatorState>();
  Page<void> page(GoRouterState s, Widget w) => NoTransitionPage<void>(key: s.pageKey, child: w);
  final router = GoRouter(
    navigatorKey: root,
    initialLocation: '/sports',
    routes: [
      ShellRoute(
        builder: (_, s, child) => Shell(path: s.uri.path, child: child),
        routes: [
          GoRoute(path: '/sports', pageBuilder: (_, s) => page(s, const SportsScreen())),
          GoRoute(path: '/home', pageBuilder: (_, s) => page(s, const Center(child: Text('home stand-in')))),
          GoRoute(path: '/multiview', pageBuilder: (_, s) => page(s, const Center(child: Text('multi stand-in')))),
          GoRoute(path: '/game/:id', pageBuilder: (_, s) => page(s, const Center(child: Text('game stand-in')))),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    StoreScope(
      store: store,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(accentFrom(null)),
        routerConfig: router,
        builder: (_, child) => TvFrame(navigator: root, child: AlertLayer(open: (_, {extra}) {}, child: child!)),
      ),
    ),
  );
  await _settle(t);
  return _App(t, store, router);
}

Future<void> _finish(_App a) async {
  await a.t.pumpWidget(const SizedBox());
  await a.t.pump(const Duration(seconds: 2));
  await a.t.runAsync(() async {
    await a.store.refreshScores(days: 8);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    a.store.dispose();
  });
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

PhysicalKeyboardKey? _physical(K key) => key == K.goBack ? PhysicalKeyboardKey.escape : null;

Future<void> _press(WidgetTester t, K key) async {
  await simulateKeyDownEvent(key, physicalKey: _physical(key));
  await simulateKeyUpEvent(key, physicalKey: _physical(key));
  await _settle(t);
}

Future<void> _hold(WidgetTester t, K key) async {
  await simulateKeyDownEvent(key, physicalKey: _physical(key));
  await t.pump(longPress + const Duration(milliseconds: 40));
  await simulateKeyUpEvent(key, physicalKey: _physical(key));
  await _settle(t);
}

/// Presses [key] until [there] holds, a few times at most.
Future<bool> _seek(WidgetTester t, K key, bool Function() there, {int times = 12}) async {
  for (var i = 0; i < times && !there(); i++) {
    await _press(t, key);
  }
  return there();
}

/// The words on whatever holds focus now.
String _focused() {
  final c = FocusManager.instance.primaryFocus?.context;
  final words = <String>[];
  void walk(Element e) {
    final w = e.widget;
    if (w is Text && w.data != null) words.add(w.data!);
    if (w is EditableText) words.add('[field]');
    e.visitChildren(walk);
  }

  if (c is Element) walk(c);
  return words.join(' ');
}

bool _bare() => FocusManager.instance.primaryFocus is FocusScopeNode;

/// Whether focus is somewhere inside a [T].
bool _inside<T extends Widget>() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<T>() != null;

/// The tooltip of the icon key holding focus, which has no words of its own.
String? _tip() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<Tooltip>()?.message;

bool _inHeader() => _inside<RefreshScoresKey>() || _inside<PageSearch>() || const ['Hide scores', 'Favorites', 'Pick for Multi', 'Hide sports', 'Customize'].any(_focused().startsWith);

/// From the first game up to the row of keys at the top of the page.
Future<void> _toHeader(WidgetTester t) async {
  expect(await _seek(t, K.arrowUp, _inHeader, times: 8), isTrue, reason: 'Up reaches the keys over the tabs');
}

/// The keys may run onto a second line, ending on the right under the first,
/// so a key not on the first line is Down from its end.
Future<void> _toKey(WidgetTester t, String label) async {
  await _toHeader(t);
  bool there() => _focused().startsWith(label);
  if (!await _seek(t, K.arrowRight, there)) {
    await _press(t, K.arrowDown);
    if (!there()) await _seek(t, K.arrowLeft, there);
  }
  expect(_focused(), startsWith(label));
}

/// Whether focus is on a sport tab, All among them.
bool _onTab() => _focused().startsWith('All  ') || [...sports, ...unscheduledSports].any(_focused().startsWith);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    tvMode = true;
    previewsOff = true;
  });
  tearDown(() {
    tvMode = null;
    previewsOff = false;
  });

  testWidgets('the refresh key is reached by remote, and keeps focus while it spins', (t) async {
    final a = await _boot(t);
    await _toHeader(t);
    await _seek(t, K.arrowLeft, () => _inside<PageSearch>(), times: 8);
    expect(await _seek(t, K.arrowRight, () => _inside<RefreshScoresKey>()), isTrue);
    await _press(t, K.select);
    expect(_inside<RefreshScoresKey>(), isTrue, reason: 'a key that turns itself off drops the remote');
    expect(_bare(), isFalse);
    // Past the key's longest wait, and any note it shows.
    await t.pump(const Duration(seconds: 21));
    await _settle(t);
    expect(_inside<RefreshScoresKey>(), isTrue);
    await _finish(a);
  });

  testWidgets('the day row takes the remote, and Back goes back to every day', (t) async {
    final a = await _boot(t);
    expect(await _seek(t, K.arrowUp, () => _inside<Picker0<DateTime?>>(), times: 4), isTrue, reason: 'the day row sits over the games');
    expect(await _seek(t, K.arrowRight, () => _focused() == 'Tomorrow'), isTrue);
    await _press(t, K.select);
    expect(find.text('No games Tomorrow'), findsOneWidget);
    expect(_focused(), 'Tomorrow', reason: 'picking a day keeps the remote on it');
    await _press(t, K.goBack);
    expect(find.text('No games Tomorrow'), findsNothing, reason: 'Back goes back to every day before leaving');
    expect(a.path, '/sports');
    await _finish(a);
  });

  testWidgets('Pick a date starts on Today, picks it with OK, and Back closes it', (t) async {
    final a = await _boot(t);
    expect(await _seek(t, K.arrowUp, () => _inside<Picker0<DateTime?>>(), times: 4), isTrue);
    expect(await _seek(t, K.arrowRight, () => _focused() == 'Pick a date'), isTrue);
    await _press(t, K.select);
    expect(find.text('Show games on'), findsOneWidget);
    expect(_focused(), 'Today', reason: 'in the month the arrows never leave it, so focus starts beside it');
    await _press(t, K.arrowDown);
    expect(_focused(), 'Cancel');
    await _press(t, K.goBack);
    expect(find.text('Show games on'), findsNothing);
    expect(_focused(), 'Pick a date', reason: 'Back gives focus back to the key');
    await _press(t, K.select);
    expect(_focused(), 'Today');
    await _press(t, K.select);
    expect(find.text('Show games on'), findsNothing, reason: 'OK on Today picks it');
    expect(find.textContaining('Warriors'), findsWidgets, reason: "today's games show");
    await _finish(a);
  });

  testWidgets('the Pick for Multi tray sits under the page, holding OK reaches it, and Back closes it', (t) async {
    final a = await _boot(t);
    await _toKey(t, 'Pick for Multi');
    await _press(t, K.select);
    expect(find.byType(PickTray), findsOneWidget);
    expect(t.getRect(find.byType(CustomScrollView).first).bottom, lessThanOrEqualTo(t.getRect(find.byType(PickTray)).top), reason: 'nothing focused can hide behind it');
    expect(await _seek(t, K.arrowDown, () => _inside<GameCard>()), isTrue);
    await _press(t, K.select);
    expect(find.text('1 of ${budget.multiTiles} games'), findsOneWidget);
    expect(budget.multiTiles, 4, reason: 'a box holds four tiles');
    expect(_inside<GameCard>(), isTrue, reason: 'picking keeps the remote on the game');
    await _hold(t, K.select);
    expect(_inside<PickTray>(), isTrue, reason: 'holding OK on a game goes down to the tray');
    await _press(t, K.arrowUp);
    expect(_inside<PickTray>(), isFalse, reason: 'Up goes back to the games');
    expect(_bare(), isFalse);
    expect(await _seek(t, K.arrowDown, () => _inside<PickTray>(), times: 16), isTrue, reason: 'Down past the last row reaches it too');
    await _press(t, K.goBack);
    expect(find.byType(PickTray), findsNothing, reason: 'Back stops picking');
    expect(_bare(), isFalse);
    expect(a.path, '/sports');
    await _finish(a);
  });

  testWidgets('the menu key on Leagues opens Customize leagues, and its arrows move a league', (t) async {
    final a = await _boot(t);
    expect(await _seek(t, K.arrowUp, _onTab, times: 6), isTrue, reason: 'the tabs, over the days');
    expect(await _seek(t, K.arrowRight, () => _focused().startsWith('Soccer'), times: 20), isTrue);
    await _press(t, K.select);
    // Down lands on whichever league sits under the tab, so Left walks back to Leagues.
    expect(await _seek(t, K.arrowDown, () => _inside<Picker0<String?>>(), times: 4), isTrue, reason: 'the row of leagues, under the days');
    expect(await _seek(t, K.arrowLeft, () => _focused() == 'Leagues', times: 20), isTrue);
    await _press(t, K.contextMenu);
    expect(find.text('Customize leagues'), findsOneWidget);
    await _press(t, K.select);
    expect(find.text('Move Soccer leagues into the order you want, and hide the ones you don\'t follow.'), findsOneWidget);
    expect(_tip(), 'Move up', reason: 'focus starts on the first row, at a key that stays pressable');
    await _press(t, K.select);
    expect(_tip(), 'Move up', reason: 'at the top it does nothing and keeps focus');
    await _press(t, K.arrowRight);
    expect(_tip(), 'Move down');
    final usual = [for (final l in leagueList) if (l.sport == 'Soccer') l.name];
    await _press(t, K.select);
    expect(a.store.leagueOrder('Soccer', usual).take(2), [usual[1], usual[0]]);
    expect(_tip(), 'Move down', reason: 'focus went down with the league');
    await _press(t, K.goBack);
    expect(find.text('Customize leagues'), findsNothing);
    expect(_focused(), 'Leagues');
    await _finish(a);
  });

  testWidgets('Hide sports takes the remote, and a pressed sport keeps its place and the focus', (t) async {
    final a = await _boot(t);
    await _toKey(t, 'Hide sports');
    await _press(t, K.select);
    expect(find.textContaining('hold OK on Leagues'), findsOneWidget, reason: 'it tells a remote how to reach leagues');
    expect(_focused(), contains(sports.first));
    await _press(t, K.select);
    expect(a.store.hiddenSports, [sports.first]);
    expect(_focused(), contains(sports.first), reason: 'the row stays where it was, under the remote');
    expect(_focused(), contains('Hidden'));
    await _press(t, K.select);
    expect(a.store.hiddenSports, isEmpty);
    await _press(t, K.goBack);
    expect(find.textContaining('Press a sport to hide it'), findsNothing);
    expect(_focused(), startsWith('Hide sports'));
    await _finish(a);
  });

  testWidgets('Customize orders the sport rows on All by remote, and opens their leagues', (t) async {
    final a = await _boot(t);
    await _toKey(t, 'Customize');
    await _press(t, K.select);
    expect(find.text('Sport rows on All'), findsOneWidget);
    expect(_tip(), 'Move up', reason: 'focus starts on the first section');
    expect(await _seek(t, K.arrowDown, () => _focused() == 'Leagues', times: 10), isTrue, reason: 'the first sport row, past the sections');
    await _press(t, K.select);
    expect(find.text('Customize leagues'), findsOneWidget, reason: 'Leagues opens that sport\'s leagues');
    await _press(t, K.goBack);
    expect(find.text('Customize leagues'), findsNothing);
    expect(_focused(), 'Leagues');
    expect(await _seek(t, K.arrowRight, () => _tip() == 'Move down', times: 3), isTrue);
    final first = sportsInOrder(const []).first;
    final second = sportsInOrder(const [])[1];
    await _press(t, K.select);
    expect(a.store.allOrder.take(2), ['sport:$second', 'sport:$first']);
    expect(_tip(), 'Move down', reason: 'focus went down with the sport');
    expect(allSections(a.store.sportsShown, sportsInOrder(const []), a.store.allOrder).where((k) => k.startsWith('sport:')).take(2), ['sport:$second', 'sport:$first'], reason: 'All follows it');
    await _press(t, K.goBack);
    expect(find.text('Sport rows on All'), findsNothing);
    await _finish(a);
  });

  test('a remote moves sport rows among themselves, and the sections keep Customize\'s order', () {
    const shown = ['teams', 'live', 'shelves', 'later', 'soon'];
    const three = ['Football', 'Basketball', 'Soccer'];
    expect(allSections(shown, three, const []), ['teams', 'live', 'sport:Football', 'sport:Basketball', 'sport:Soccer', 'later', 'soon']);
    const rows = ['sport:Soccer', 'sport:Football', 'sport:Basketball'];
    expect(allSections(shown, three, rows), ['teams', 'live', ...rows, 'later', 'soon']);
    expect(allSections(const ['later', 'teams', 'live', 'shelves', 'soon'], three, rows), ['later', 'teams', 'live', ...rows, 'soon'], reason: 'a section moved in Customize still moves');
    const dragged = ['soon', 'sport:Soccer', 'live', 'sport:Basketball', 'teams', 'sport:Football', 'later'];
    expect(allSections(shown, three, dragged), dragged, reason: 'a desktop drag keeps the whole order');
    expect(allSections(const ['teams', 'live', 'later'], three, rows), ['teams', 'live', 'later'], reason: 'with Each sport off, no rows');
    expect(sportsInOrder(const ['Soccer', 'Boxing']).take(2), ['Soccer', sports.first], reason: 'favorites lead, and a sport with no schedule has no row');
  });
}
