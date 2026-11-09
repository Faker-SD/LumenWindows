import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'demo_source.dart';
import 'package:vesper/core/brain/match_model.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/feed_search.dart';
import 'package:vesper/screens/game.dart';
import 'package:vesper/screens/guide_preview.dart' show previewsOff;
import 'package:vesper/screens/highlights.dart';
import 'package:vesper/screens/match_lists.dart';
import 'package:vesper/screens/photos_settings.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

// The game page and match centre with a remote: arrows, OK, Back and the menu
// key only. The general TV rules are in tv_test.dart; these are the pieces the
// game page added.

typedef K = LogicalKeyboardKey;

PhysicalKeyboardKey? _physical(K key) => key == K.goBack ? PhysicalKeyboardKey.escape : null;

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _press(WidgetTester t, K key) async {
  await simulateKeyDownEvent(key, physicalKey: _physical(key));
  await simulateKeyUpEvent(key, physicalKey: _physical(key));
  await _settle(t);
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

/// Presses [key] until focus is on something saying [words], at most [most] times.
Future<bool> _walkTo(WidgetTester t, K key, String words, {int most = 30}) async {
  for (var i = 0; i < most; i++) {
    if (_focused().contains(words)) return true;
    await _press(t, key);
  }
  return _focused().contains(words);
}

Future<Store> _store(WidgetTester t, {required String state}) async {
  final dir = Directory.systemTemp.createTempSync('vgtv');
  return (await t.runAsync(() async {
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    expect(await s.addPlaylist(await s.demoPlaylist()), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    s.db.execute(
      "INSERT INTO game (id, league, home, away, home_short, away_short, home_score, away_score, state, clock, start_at, networks, sport, kind) VALUES ('a','NBA','Golden State Warriors','Los Angeles Lakers','H','A','1','2',?,'Q3 4:10',?,'Open Sport','Basketball','team')",
      [state, nowS()],
    );
    // Two channels pinned to the competition, so the page always has feeds to work with.
    for (final r in s.sql("SELECT id FROM item WHERE kind = 'live' AND (title LIKE 'Open Sport%' OR title LIKE 'Daily News%') ORDER BY title")) {
      s.setPinned('NBA', '${r['id']}', true);
    }
    return s;
  }))!;
}

class _App {
  _App(this.store, this.router);
  final Store store;
  final GoRouter router;
  String get path => router.state.uri.path;
}

/// Sports with the game page pushed over it, as a TV opens it.
Future<_App> _boot(WidgetTester t, {String state = 'in'}) async {
  t.view.physicalSize = const Size(1920, 1080);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final store = await _store(t, state: state);
  final root = GlobalKey<NavigatorState>();
  Page<void> page(GoRouterState s, Widget w) => NoTransitionPage<void>(key: s.pageKey, child: Scaffold(body: w));
  final router = GoRouter(
    navigatorKey: root,
    initialLocation: '/sports',
    routes: [
      GoRoute(path: '/sports', pageBuilder: (_, s) => page(s, Action0('Sports stand-in', onTap: () {}))),
      GoRoute(path: '/game/:id', pageBuilder: (_, s) => page(s, GameScreen(id: s.pathParameters['id']!))),
      GoRoute(path: '/play', pageBuilder: (_, s) => page(s, const Focus(autofocus: true, child: Text('player stand-in')))),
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
        builder: (_, child) => TvFrame(navigator: root, child: child!),
      ),
    ),
  );
  await _settle(t);
  router.push('/game/a');
  await _settle(t);
  return _App(store, router);
}

Future<void> _finish(WidgetTester t, Store s) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
  await t.runAsync(() async {
    await s.refreshScores(days: 8);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    s.dispose();
  });
}

/// One widget on a TV canvas, for the parts that need no page around them.
Future<Store> _alone(WidgetTester t, Widget child) async {
  t.view.physicalSize = const Size(1920, 1080);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final dir = Directory.systemTemp.createTempSync('vgtv');
  final s = (await t.runAsync(() async => Store(p.join(dir.path, 'v.db'), dir.path, dir.path)))!;
  final root = GlobalKey<NavigatorState>();
  await t.pumpWidget(
    StoreScope(
      store: s,
      child: MaterialApp(
        navigatorKey: root,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(accentFrom(null)),
        builder: (_, c) => TvFrame(navigator: root, child: c!),
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(40), child: child)),
      ),
    ),
  );
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await _settle(t);
  return s;
}

void main() {
  // A widget test's clock cannot wait on the isolate that finds a game's feeds.
  feedsInPlace = true;
  // An empty keystore, so the card can tell there is no key.
  FlutterSecureStorage.setMockInitialValues({});
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    tvMode = true;
    previewsOff = true;
  });
  tearDown(() {
    tvMode = null;
    previewsOff = false;
  });

  testWidgets('a game that is on starts on Watch, and Back leaves the page', (t) async {
    final a = await _boot(t);
    expect(a.path, '/game/a');
    expect(_focused(), contains('Watch'));
    await _press(t, K.goBack);
    expect(a.path, '/sports');
    await _finish(t, a.store);
  });

  testWidgets('the menu key on a feed removes it from feeds, and Bring back is reachable', (t) async {
    final a = await _boot(t);
    await _press(t, K.contextMenu);
    expect(find.text('Remove from feeds'), findsOneWidget, reason: 'the menu key opens what a right click opens');
    expect(await _walkTo(t, K.arrowDown, 'Remove from feeds', most: 5), isTrue);
    await _press(t, K.select);
    expect(find.text('Remove from feeds'), findsNothing);
    expect(removedFeeds(a.store), hasLength(1));
    expect(find.text('Bring back 1 removed channels'), findsOneWidget);
    expect(find.text('Copy cleanup'), findsNothing, reason: 'a TV has nowhere to paste it');
    expect(await _walkTo(t, K.arrowDown, 'Bring back'), isTrue, reason: 'Bring back can be reached by arrows');
    await _press(t, K.select);
    expect(removedFeeds(a.store), isEmpty);
    await _finish(t, a.store);
  });

  testWidgets('the menu opens on Other feeds rows too, and Back closes it', (t) async {
    final a = await _boot(t);
    final feeds = gameFeeds(a.store, a.store.game('a')!);
    expect(feeds.length, greaterThan(1));
    expect(await _walkTo(t, K.arrowDown, feeds[1].title), isTrue, reason: 'Other feeds can be reached by arrows');
    await _press(t, K.contextMenu);
    expect(find.text('Remove from feeds'), findsOneWidget);
    await _press(t, K.goBack);
    expect(find.text('Remove from feeds'), findsNothing);
    expect(a.path, '/game/a', reason: 'Back closed the menu, not the page');
    await _finish(t, a.store);
  });

  testWidgets('Find another channel is passed over until OK, and Back leaves it', (t) async {
    final a = await _boot(t);
    expect(await _walkTo(t, K.arrowDown, '[field]'), isTrue);
    final field = FocusManager.instance.primaryFocus;
    expect(t.testTextInput.isVisible, isFalse, reason: 'landing on the box does not open the keyboard');
    await _press(t, K.select);
    expect(t.testTextInput.isVisible, isTrue);
    t.testTextInput.enterText('daily');
    await t.pump(const Duration(milliseconds: 250));
    await _settle(t);
    await _press(t, K.goBack);
    expect(t.testTextInput.isVisible, isFalse);
    expect(FocusManager.instance.primaryFocus, field);
    expect(a.path, '/game/a');
    expect(find.text('Clear search'), findsOneWidget, reason: 'a remote cannot reach the clear key inside the box');
    await _finish(t, a.store);
  });

  testWidgets('a finished game shows its highlights card on a TV too', (t) async {
    expect(offersHighlights({'state': 'post', 'kind': 'team'}), isTrue);
    expect(offersHighlights({'state': 'in', 'kind': 'team'}), isFalse);
    final a = await _boot(t, state: 'post');
    expect(find.byType(HighlightsCard), findsOneWidget);
    // This runs on Windows, where the card plays; elsewhere it says highlights play on a PC.
    expect(find.text(highlightsPlayHere ? 'Official highlights' : 'Highlights play in Vesper on a Windows PC. They are not available on this TV.'), findsOneWidget);
    if (highlightsPlayHere) {
      // The card asks the keystore in the background; let that answer land.
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump();
      // A test has no keystore, so no key: the card offers one, and on a TV no browser.
      expect(find.text('Play highlights here with your own free YouTube key.'), findsOneWidget);
      expect(find.text('Add key'), findsOneWidget);
      expect(find.text('Open on YouTube'), findsNothing);
    }
    await _finish(t, a.store);
  });

  testWidgets('a standings team takes focus and OK opens it', (t) async {
    final opened = <String>[];
    final s = await _alone(
      t,
      SingleChildScrollView(
        child: StandingsPart(const [
          StandingGroup(
            title: '',
            columns: ['W', 'L'],
            rows: [
              StandingRow(rank: 1, team: 'Northgate FC', values: ['5', '1']),
              StandingRow(rank: 2, team: 'Southport', values: ['4', '2']),
            ],
          ),
        ], onTeam: opened.add),
      ),
    );
    expect(_focused(), contains('Northgate FC'));
    await _press(t, K.arrowDown);
    expect(_focused(), contains('Southport'));
    await _press(t, K.select);
    expect(opened, ['Southport']);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('the Player photos key goes in by remote', (t) async {
    final s = await _alone(t, const SingleChildScrollView(child: PhotosSection()));
    expect(await _walkTo(t, K.arrowDown, '[field]', most: 4), isTrue);
    expect(t.testTextInput.isVisible, isFalse);
    await _press(t, K.select);
    expect(t.testTextInput.isVisible, isTrue);
    await _press(t, K.goBack);
    expect(t.testTextInput.isVisible, isFalse);
    await _press(t, K.arrowDown);
    expect(_focused(), contains('Check and save'));
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });
}
