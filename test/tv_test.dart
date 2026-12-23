import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'demo_source.dart';
import 'package:vesper/core/data/for_you_data.dart';
import 'package:vesper/core/data/look_data.dart' show providerVodPref;
import 'package:vesper/core/data/player_prefs.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/engine.dart' show BufferSize;
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/core/tv_box.dart';
import 'package:vesper/core/voice.dart';
import 'package:vesper/main.dart';
import 'package:vesper/core/data/alert_data.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/screens/alerts.dart';
import 'package:vesper/screens/browse.dart';
import 'package:vesper/screens/game.dart';
import 'package:vesper/screens/guide.dart';
import 'package:vesper/screens/feed_search.dart' show feedsInPlace;
import 'package:vesper/screens/guide_preview.dart' show previewsOff;
import 'package:vesper/screens/home.dart';
import 'package:vesper/screens/live.dart';
import 'package:vesper/screens/multi_picker.dart';
import 'package:vesper/screens/matches.dart';
import 'package:vesper/screens/multiview.dart';
import 'package:vesper/screens/page_search.dart';
import 'package:vesper/screens/player_guide.dart';
import 'package:vesper/screens/player_remote.dart';
import 'package:vesper/screens/settings.dart';
import 'package:vesper/screens/sports.dart';
import 'package:vesper/screens/sports_teams.dart' show TeamsDialog;
import 'package:vesper/screens/welcome.dart';
import 'package:vesper/ui/art.dart' show Shelf;
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

typedef K = LogicalKeyboardKey;

/// Everything Vesper's router has, with a stand-in for the player, which needs
/// libmpv. The player's keys have their own tests below.
class _App {
  _App(this.t, this.store, this.router);
  final WidgetTester t;
  final Store store;
  final GoRouter router;
  String get path => router.state.uri.path;
}

Future<Store> _store(WidgetTester t, {bool empty = false, void Function(Store)? prep}) async {
  final dir = Directory.systemTemp.createTempSync('vtv');
  return (await t.runAsync(() async {
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    if (empty) return s;
    expect(await s.addPlaylist(await s.demoPlaylist()), isNull);
    // These tests are about moving around; the For You setup has its own.
    s.setForYouSetup('done');
    // Most of these walk the TV source's own Movies page, which starts hidden.
    s.setPref(providerVodPref, '1');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final now = nowS();
    for (final (id, league, home, away, c) in [
      ('a', 'NBA', 'Golden State Warriors', 'Los Angeles Lakers', 'Q3 4:10'),
      ('b', 'NBA', 'City Lights', 'Lake Kings', 'Q4 2:40'),
      ('c', 'Premier League', 'Northgate FC', 'Southport', "62'"),
    ]) {
      s.db.execute("INSERT INTO game (id, league, home, away, home_short, away_short, home_score, away_score, state, clock, start_at, networks, sport, kind) VALUES (?,?,?,?,'H','A','1','2','in',?,?,'Open Sport',CASE ? WHEN 'NBA' THEN 'Basketball' ELSE 'Soccer' END,'team')", [id, league, home, away, c, now, league]);
    }
    final src = s.sql('SELECT min(id) AS id FROM source').first['id'] as int;
    final cat = s.sql("SELECT min(id) AS id FROM category").first['id'] as int;
    for (var i = 0; i < 24; i++) {
      s.db.execute("INSERT INTO item (id, source_id, kind, name, title, category_id, added_at, year, seen_at) VALUES (?, ?, 'movie', ?, ?, ?, ?, 2020, ?)", ['m$i', src, 'film $i', 'Film $i', cat, now - i, now]);
    }
    prep?.call(s);
    return s;
  }))!;
}

Future<_App> _boot(WidgetTester t, {String at = '/home', bool empty = false, void Function(Store)? prep}) async {
  t.view.physicalSize = const Size(1920, 1080);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final store = await _store(t, empty: empty, prep: prep);
  final root = GlobalKey<NavigatorState>();
  Page<void> page(GoRouterState s, Widget w) => NoTransitionPage<void>(key: s.pageKey, child: w);
  final router = GoRouter(
    navigatorKey: root,
    initialLocation: at,
    routes: [
      ShellRoute(
        builder: (_, s, child) => Shell(path: s.uri.path, child: child),
        routes: [
          for (final (path, screen) in <(String, Widget)>[
            ('/home', const HomeScreen()),
            ('/live', const LiveScreen()),
            ('/guide', const GuideScreen()),
            ('/movies', const MediaScreen(kind: 'movie')),
            ('/series', const MediaScreen(kind: 'series')),
            ('/sports', const SportsScreen()),
            ('/saved', const SavedScreen()),
            ('/recordings', const CapturesScreen()),
            ('/search', const SearchScreen()),
            ('/settings', const SettingsScreen()),
            ('/multiview', const MultiviewScreen()),
            ('/matches', const MatchesScreen()),
          ])
            GoRoute(path: path, pageBuilder: (_, s) => page(s, screen)),
          GoRoute(path: '/game/:id', pageBuilder: (_, s) => page(s, GameScreen(id: s.pathParameters['id']!))),
          GoRoute(path: '/title/:id', pageBuilder: (_, s) => page(s, TitleScreen(id: s.pathParameters['id']!))),
        ],
      ),
      watchRoutes,
      GoRoute(path: '/play', parentNavigatorKey: root, pageBuilder: (_, s) => page(s, const Scaffold(body: Focus(autofocus: true, child: Text('player stand-in'))))),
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

// The simulator has no physical key for Back of its own.
PhysicalKeyboardKey? _physical(K key) => key == K.goBack ? PhysicalKeyboardKey.escape : null;

Future<void> _down(K key) => simulateKeyDownEvent(key, physicalKey: _physical(key));
Future<void> _up(K key) => simulateKeyUpEvent(key, physicalKey: _physical(key));

Future<void> _press(WidgetTester t, K key) async {
  await _down(key);
  await _up(key);
  await _settle(t);
}

Future<void> _hold(WidgetTester t, K key) async {
  await _down(key);
  await t.pump(longPress + const Duration(milliseconds: 40));
  await _up(key);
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

bool _bare() => FocusManager.instance.primaryFocus is FocusScopeNode;

/// For the icon keys in the bar, which have no words to read.
bool _onTab(String path) => FocusManager.instance.primaryFocus.toString().contains('tv tab $path');

void main() {
  // A widget test's clock cannot wait on the isolate that finds a game's feeds.
  feedsInPlace = true;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    tvMode = true;
    previewsOff = true;
  });
  tearDown(() {
    tvMode = null;
    previewsOff = false;
  });

  testWidgets('the bar reaches every page, and OK moves into it', (t) async {
    final a = await _boot(t);
    await _press(t, K.goBack);
    expect(_focused(), contains('Home'));
    // Search sits just above Home, at the top of the one list.
    await _press(t, K.arrowUp);
    expect(_onTab('/search'), isTrue);
    await _press(t, K.select);
    expect(a.path, '/search');
    await _press(t, K.goBack);
    expect(_onTab('/search'), isTrue);
    await _press(t, K.arrowDown);
    for (final (label, path) in [('Home', '/home'), ('Live', '/live'), ('Guide', '/guide'), ('Sports', '/sports'), ('Multi', '/multiview'), ('Movies', '/movies'), ('Series', '/series'), ('Saved', '/saved'), ('Recordings', '/recordings')]) {
      expect(_focused(), contains(label), reason: 'tab for $label');
      await _press(t, K.select);
      expect(a.path, path);
      expect(_bare(), isFalse, reason: 'nothing focused on $path');
      await _press(t, K.goBack);
      // Movies & Shows has its own rail first, then hands back to the bar on its tab.
      if (path == '/watch') await _press(t, K.goBack);
      expect(_focused(), contains(label), reason: 'Back from $path reaches the rail');
      await _press(t, K.arrowDown);
    }
    // Settings comes right after the last place.
    expect(_onTab('/settings'), isTrue);
    await _press(t, K.select);
    expect(a.path, '/settings');
    await _finish(a);
  });

  testWidgets('the slim rail at the left names each place under its icon, and keeps its width with focus', (t) async {
    final a = await _boot(t, at: '/movies');
    Rect rail() => t.getRect(find.byKey(const ValueKey('tv rail')));
    // The canvas is scaled to the window, so widths are compared as a share of it.
    final screen = t.view.physicalSize / t.view.devicePixelRatio;
    final rest = rail().width;
    expect(rail().left, 0);
    expect(find.byIcon(Icons.home_outlined), findsOneWidget, reason: 'an icon per place');
    expect(find.text('Home'), findsOneWidget, reason: 'and its name, always');
    expect(find.text('Movies & Shows'), findsOneWidget);
    expect(rail().height, screen.height, reason: 'the full height of the screen');
    expect(rest / screen.width, lessThan(0.09), reason: 'slim, so the page keeps its room');
    await _press(t, K.goBack);
    await _settle(t);
    expect(rail().width, rest, reason: 'focus on the rail does not widen it');
    expect(t.takeException(), isNull);
    await _press(t, K.arrowRight);
    await _settle(t);
    expect(rail().width, rest);
    await _finish(a);
  });

  testWidgets('Apps joins the rail only while Lumen is the home screen', (t) async {
    final a = await _boot(t, at: '/movies');
    expect(find.byIcon(Icons.apps_rounded), findsNothing, reason: 'the box\'s own screen still has the apps');
    tvBox.state.value = const BoxState(home: true, homeGoes: HomeGoes.vesper, kind: BoxKind.googleTv, startWithTv: false, canOpenItself: false);
    addTearDown(() => tvBox.state.value = null);
    await _settle(t);
    expect(find.byIcon(Icons.apps_rounded), findsOneWidget);
    tvBox.state.value = null;
    await _settle(t);
    expect(find.byIcon(Icons.apps_rounded), findsNothing);
    await _finish(a);
  });

  testWidgets('moving down the rail changes nothing until OK', (t) async {
    final a = await _boot(t);
    await _press(t, K.goBack);
    await _press(t, K.arrowDown);
    await _press(t, K.arrowDown);
    expect(_focused(), contains('Guide'));
    expect(a.path, '/home', reason: 'a slow box loads nothing while focus passes');
    await _finish(a);
  });

  testWidgets('Left from the left edge reaches the rail, and Right comes back to the same place', (t) async {
    final a = await _boot(t, at: '/movies');
    expect(_bare(), isFalse);
    var left = _focused();
    for (var i = 0; i < 12 && !_onTab('/movies'); i++) {
      left = _focused();
      await _press(t, K.arrowLeft);
    }
    expect(_onTab('/movies'), isTrue);
    await _press(t, K.arrowRight);
    expect(_focused(), left, reason: 'back to wherever the page was left');
    await _finish(a);
  });

  testWidgets('a tile opens, Back returns to it, then the bar, then Home, then asks', (t) async {
    final a = await _boot(t, at: '/movies');
    await _press(t, K.arrowRight);
    final spot = _focused();
    await _press(t, K.select);
    expect(a.path, startsWith('/title/'));
    expect(_focused(), contains('Play'), reason: 'a title page starts on Play');
    await _press(t, K.goBack);
    expect(a.path, '/movies');
    expect(_focused(), spot, reason: 'Back lands on the tile that was opened');
    await _press(t, K.goBack);
    expect(_focused(), contains('Movies'));
    await _press(t, K.goBack);
    expect(a.path, '/home');
    expect(_bare(), isFalse, reason: 'Home opens on its own first button');
    await _press(t, K.goBack);
    expect(_focused(), contains('Home'));
    await _press(t, K.goBack);
    expect(find.text('Leave Lumen?'), findsOneWidget);
    expect(_bare(), isFalse);
    await _press(t, K.goBack);
    expect(find.text('Leave Lumen?'), findsNothing);
    expect(_focused(), contains('Home'), reason: 'focus goes back where it was');
    await _finish(a);
  });

  // Android 16 can skip the key and send Back as a route pop.
  testWidgets('Back works the same when it arrives from the system', (t) async {
    final a = await _boot(t, at: '/movies');
    await _press(t, K.select);
    expect(a.path, startsWith('/title/'));
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(a.path, '/movies');
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(_focused(), contains('Movies'), reason: 'content to the bar');
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(a.path, '/home');
    await t.binding.handlePopRoute();
    await _settle(t);
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(find.text('Leave Lumen?'), findsOneWidget);
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(find.text('Leave Lumen?'), findsNothing);
    await _finish(a);
  });

  testWidgets('a note never takes focus, and a long press reaches it', (t) async {
    final a = await _boot(t, at: '/movies');
    final before = FocusManager.instance.primaryFocus;
    a.store.alertBook.raise(AlertNote('Game starting', detail: 'NBA', gameId: 'a'));
    await _settle(t);
    expect(find.text('Game starting'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, before, reason: 'a note waits to be asked');
    await _hold(t, K.select);
    expect(_focused(), anyOf(contains('Watch'), contains('Dismiss')));
    expect(a.path, '/movies', reason: 'the long press went to the note, not the tile');
    await _press(t, K.goBack);
    expect(FocusManager.instance.primaryFocus, before);
    await _hold(t, K.select);
    for (var i = 0; i < 3 && !_focused().contains('Dismiss'); i++) {
      await _press(t, K.arrowRight);
    }
    await _press(t, K.select);
    await _settle(t);
    expect(find.text('Game starting'), findsNothing);
    expect(FocusManager.instance.primaryFocus, before, reason: 'focus comes back when the note goes');
    await t.pump(const Duration(seconds: 9));
    await _finish(a);
  });

  testWidgets('holding OK presses once, however long it is held', (t) async {
    final a = await _boot(t, at: '/movies');
    await _down(K.select);
    await t.pump();
    await simulateKeyRepeatEvent(K.select, physicalKey: _physical(K.select));
    await simulateKeyRepeatEvent(K.select, physicalKey: _physical(K.select));
    await _up(K.select);
    await _settle(t);
    expect(a.path, startsWith('/title/'));
    expect(a.router.canPop(), isTrue);
    await _press(t, K.goBack);
    expect(a.path, '/movies', reason: 'one page opened, so one Back returns');
    await _finish(a);
  });

  testWidgets('nothing is lost walking a list to its end and back', (t) async {
    final a = await _boot(t, at: '/live');
    expect(_focused(), contains('Daily News'));
    final seen = <String>{};
    for (var i = 0; i < 8; i++) {
      seen.add(_focused());
      await _press(t, K.arrowDown);
      expect(_bare(), isFalse);
    }
    expect(seen.length, greaterThanOrEqualTo(5), reason: 'all five channels were visited');
    for (var i = 0; i < 8; i++) {
      await _press(t, K.arrowUp);
    }
    expect(_bare(), isFalse);
    await _finish(a);
  });

  testWidgets('a long press and the menu key both open the channel menu, and Back closes it', (t) async {
    final a = await _boot(t, at: '/live');
    await _hold(t, K.select);
    expect(find.text('Open in Multi'), findsOneWidget);
    expect(a.path, '/live', reason: 'a long press does not also press');
    expect(_bare(), isFalse, reason: 'the menu starts on its first row');
    expect(_focused(), contains('Watch'));
    await _press(t, K.goBack);
    expect(find.text('Open in Multi'), findsNothing);
    expect(_focused(), contains('Daily News'));
    await _press(t, K.contextMenu);
    expect(find.text('Open in Multi'), findsOneWidget);
    await _press(t, K.goBack);
    await _finish(a);
  });

  testWidgets('OK on a channel watches it straight away', (t) async {
    final a = await _boot(t, at: '/live');
    await _press(t, K.select);
    expect(find.text('player stand-in'), findsOneWidget);
    await _finish(a);
  });

  testWidgets('the Guide cursor moves, and its top reaches the toolbar and the bar', (t) async {
    final a = await _boot(t, at: '/guide');
    final first = _focused();
    expect(_bare(), isFalse);
    await _press(t, K.arrowDown);
    expect(find.textContaining('Tuning in'), findsAny);
    await _press(t, K.arrowUp);
    await _press(t, K.arrowUp);
    expect(_focused(), isNot(first), reason: 'Up from the first row reaches the toolbar');
    expect(find.byType(EditableText), findsWidgets);
    await _press(t, K.arrowDown);
    await _press(t, K.arrowUp);
    await _press(t, K.arrowDown);
    await _press(t, K.arrowDown);
    await _press(t, K.arrowLeft);
    await _press(t, K.select);
    expect(find.text('player stand-in'), findsOneWidget, reason: 'OK watches, and Left never left what is on now');
    await _finish(a);
  });

  testWidgets('from the Guide toolbar, Left reaches the rail', (t) async {
    final a = await _boot(t, at: '/guide');
    for (var i = 0; i < 6; i++) {
      await _press(t, K.arrowUp);
    }
    for (var i = 0; i < 8 && !_onTab('/guide'); i++) {
      await _press(t, K.arrowLeft);
    }
    expect(_onTab('/guide'), isTrue);
    await _finish(a);
  });

  // Walks all four directions from everything reachable, so a button the remote
  // can never land on shows up here and not on somebody's sofa.
  Future<List<String>> unreachable(WidgetTester t) async {
    FocusNode? here() => FocusManager.instance.primaryFocus;
    List<FocusNode> all() => [for (final n in FocusManager.instance.rootScope.traversalDescendants) if (n is! FocusScopeNode && n.context != null && n.rect.width > 0 && !n.rect.isEmpty) n];
    String words(FocusNode n) {
      final w = <String>[];
      void walk(Element e) {
        final x = e.widget;
        if (x is Text && x.data != null) w.add(x.data!);
        if (x is EditableText) w.add('[field]');
        if (x is Icon) w.add('icon');
        e.visitChildren(walk);
      }
      if (n.context is Element) walk(n.context! as Element);
      return '${n.debugLabel ?? ''} ${w.take(3).join(' ')}'.trim();
    }

    final seen = <FocusNode>{if (here() != null) here()!};
    final names = <String>{for (final n in seen) words(n)};
    final built = <String>{};
    final queue = [...seen];
    while (queue.isNotEmpty && seen.length < 400) {
      final from = queue.removeLast();
      built.addAll(all().map(words));
      for (final d in TraversalDirection.values) {
        if (from.context?.mounted != true) continue;
        from.requestFocus();
        // Otherwise it would retrace the walk rather than go by what is on screen.
        FocusTraversalGroup.maybeOf(from.context!)?.invalidateScopeData(from.nearestScope!);
        await t.pump();
        await _down(switch (d) {
          TraversalDirection.up => K.arrowUp,
          TraversalDirection.down => K.arrowDown,
          TraversalDirection.left => K.arrowLeft,
          TraversalDirection.right => K.arrowRight,
        });
        await _up(switch (d) {
          TraversalDirection.up => K.arrowUp,
          TraversalDirection.down => K.arrowDown,
          TraversalDirection.left => K.arrowLeft,
          TraversalDirection.right => K.arrowRight,
        });
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 60));
        }
        final at = here();
        if (at != null && at is! FocusScopeNode && seen.add(at)) {
          queue.add(at);
          names.add(words(at));
        }
      }
    }
    return [for (final n in built.followedBy([for (final n in all()) words(n)]).toSet()) if (!names.contains(n) && !n.startsWith('tv tab')) n];
  }

  for (final at in ['/home', '/live', '/guide', '/movies', '/series', '/saved', '/recordings', '/search', '/settings', '/multiview']) {
    testWidgets('every button on $at can be reached', (t) async {
      final a = await _boot(t, at: at);
      final lost = await unreachable(t);
      expect(lost, isEmpty, reason: lost.join(' | '));
      await _finish(a);
    });
  }

  testWidgets('with Movies and Series off, as they start, every button on /home can be reached', (t) async {
    // No games, so every page of the banner is a channel with its Preview key,
    // whichever page it has moved on to while the walk is elsewhere.
    final a = await _boot(
      t,
      prep: (s) => s
        ..setPref(providerVodPref, '')
        ..db.execute('DELETE FROM game'),
    );
    expect(find.text('Movies'), findsNothing);
    expect(find.text('Preview'), findsOneWidget);
    final lost = await unreachable(t);
    expect(lost, isEmpty, reason: lost.join(' | '));
    await _finish(a);
  });

  testWidgets('with the films scrolled down, Right along the header stays on it', (t) async {
    final a = await _boot(t, at: '/movies');
    for (var i = 0; i < 6; i++) {
      await _press(t, K.arrowDown);
    }
    // Movies or Series, then the keys (search, Grid or List, the order…): the order is a menu now (2026-12-23)
    Focus.of(t.element(find.descendant(of: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'MediaScreen'), matching: find.text('Movies')).last)).requestFocus();
    await _settle(t);
    await _press(t, K.arrowRight);
    expect(_focused(), contains('Series'), reason: 'not a film scrolled up under the header');
    await _finish(a);
  });

  testWidgets('every button on the first page can be reached', (t) async {
    final a = await _boot(t, empty: true);
    expect(await unreachable(t), isEmpty);
    await _finish(a);
  });

  testWidgets('Up and Down stop on a text box rather than jumping over it', (t) async {
    final a = await _boot(t, empty: true);
    expect(_focused(), contains('Paste a playlist'), reason: 'the link box takes focus first');
    await _press(t, K.arrowUp);
    expect(_focused(), isNot(contains('Paste a playlist')));
    await _press(t, K.arrowDown);
    expect(_focused(), contains('Paste a playlist'), reason: 'Down from the kinds comes back to the box');
    await _press(t, K.arrowDown);
    expect(_focused(), contains('Check and add'));
    await _press(t, K.arrowUp);
    expect(_focused(), contains('Paste a playlist'), reason: 'Up from Check and add stops on the box');
    await _finish(a);
  });

  testWidgets('a text box keeps its label inside once it holds text', (t) async {
    final a = await _boot(t, empty: true);
    const label = 'Paste a playlist link, account link or server address';
    t.widget<TextField>(find.ancestor(of: find.text(label), matching: find.byType(TextField)).first).controller!.text = 'http://example.test/list.m3u';
    // The label floats up over 167 ms.
    await t.pump(const Duration(milliseconds: 400));
    // A floating label is painted with a transform the finder can't see, so this
    // checks the room the box keeps above the text, where the label floats to.
    final box = t.getRect(find.ancestor(of: find.text(label), matching: find.byType(InputDecorator)).first);
    final text = t.getRect(find.byType(EditableText).first);
    expect(text.top - box.top, greaterThan(30), reason: 'no room inside the box for the label, so it sat on the edge');
    expect(t.widget<InputDecorator>(find.ancestor(of: find.text(label), matching: find.byType(InputDecorator)).first).decoration.border, isA<FieldBorder>());
    await _finish(a);
  });

  testWidgets('Down from a link reaches Check and add, which sits under the boxes', (t) async {
    final a = await _boot(t, empty: true);
    await t.enterText(find.byType(EditableText).first, 'http://example.test/get.php?username=u&password=p');
    await _settle(t);
    for (var i = 0; i < 6 && !_focused().contains('Check and add'); i++) {
      await _press(t, K.arrowDown);
    }
    expect(_focused(), contains('Check and add'));
    await _finish(a);
  });

  Future<void> type(WidgetTester t, String hint, String text) async {
    final box = t.widget<TextField>(find.ancestor(of: find.text(hint), matching: find.byType(TextField)).first);
    box.controller!.text = text;
    box.onChanged!(text);
    await t.pump(const Duration(milliseconds: 200));
    await _settle(t);
  }

  // What a person does with a remote: down a page, across a row, and back up.
  for (final at in ['/home', '/sports', '/live', '/guide', '/movies', '/series', '/saved', '/recordings', '/settings', '/search']) {
    testWidgets('Down, across, then Left and Up always gets back to the rail on $at', (t) async {
      final a = await _boot(t, at: at);
      for (final key in [K.arrowDown, K.arrowDown, K.arrowDown, K.arrowRight, K.arrowDown]) {
        await _press(t, key);
        expect(_bare(), isFalse, reason: 'lost on $at');
      }
      bool onRail() => FocusManager.instance.primaryFocus.toString().contains('tv tab');
      // Left until it moves no further, then Up a row, as a person would.
      var presses = 0;
      while (presses < 24 && !onRail()) {
        final was = FocusManager.instance.primaryFocus;
        await _press(t, K.arrowLeft);
        if (FocusManager.instance.primaryFocus == was) await _press(t, K.arrowUp);
        expect(_bare(), isFalse, reason: 'lost on $at');
        presses++;
      }
      expect(onRail(), isTrue, reason: 'Left and Up from deep in $at should reach the rail');
      await _press(t, K.arrowRight);
      expect(onRail(), isFalse, reason: 'and Right comes back into the page');
      await _finish(a);
    });
  }

  testWidgets('the last channel of a list stays put on Down', (t) async {
    final a = await _boot(t, at: '/live');
    for (var i = 0; i < 12; i++) {
      await _press(t, K.arrowDown);
    }
    expect(_focused(), contains('Kids Zone'), reason: 'not across into the side panel');
    await _finish(a);
  });

  testWidgets('holding a sport opens a solid menu right under its tab', (t) async {
    final a = await _boot(t, at: '/sports');
    // Up from a game reaches the day row first, then the tabs over it.
    await _press(t, K.arrowUp);
    await _press(t, K.arrowUp);
    expect(_focused(), isNot(contains('All')));
    final tab = FocusManager.instance.primaryFocus!.rect;
    await _hold(t, K.select);
    final item = find.text('Add to favorites');
    expect(item, findsOneWidget);
    final at = t.getRect(item);
    expect(at.top - tab.bottom, inInclusiveRange(0, 60), reason: 'under the tab, not somewhere down the page');
    expect((at.left - tab.left).abs(), lessThan(90));
    final plate = t.widget<Material>(find.ancestor(of: item, matching: find.byType(Material)).last);
    expect(plate.color ?? Theme.of(t.element(item)).popupMenuTheme.color, isNot(Ink0.raised));
    await _press(t, K.goBack);
    await _finish(a);
  });

  testWidgets('the channel menu opens beside its row, not lower down the page', (t) async {
    final a = await _boot(t, at: '/live');
    for (var i = 0; i < 6 && !_focused().contains('Daily News'); i++) {
      await _press(t, K.arrowRight);
    }
    final row = FocusManager.instance.primaryFocus!.rect;
    await _hold(t, K.select);
    final first = find.byType(PopupMenuItem<VoidCallback>).first;
    expect(t.getRect(first).top - row.bottom, inInclusiveRange(-20, 40));
    await _press(t, K.goBack);
    await _finish(a);
  });

  testWidgets('Sports sections are rows, so Down moves a section at a time', (t) async {
    final a = await _boot(t, at: '/sports');
    await _press(t, K.goBack);
    expect(find.text('Sports'), findsOneWidget, reason: 'the bar says it, with no second title on the page');
    await _press(t, K.arrowDown);
    final first = _focused();
    await _press(t, K.arrowRight);
    expect(_focused(), isNot(first), reason: 'Right goes along the row');
    await _finish(a);
  });

  testWidgets('the Sports header leaves room for a lit rim and clears the page below it', (t) async {
    final a = await _boot(t, at: '/sports');
    final page = t.getRect(find.byType(CustomScrollView).first);
    final mic = t.getRect(find.ancestor(of: find.byIcon(Icons.mic_rounded), matching: find.byType(Card0)).first);
    expect(mic.top - page.top, greaterThanOrEqualTo(6), reason: 'the page edge cut the mic rim');
    final tabs = find.ancestor(of: find.textContaining('All'), matching: find.byType(ListView)).first;
    final strip = t.getRect(tabs);
    final pill = t.getRect(find.descendant(of: tabs, matching: find.byType(Tag)).first);
    expect(pill.top - strip.top, greaterThanOrEqualTo(6), reason: 'a lit pill keeps its rim');
    expect(strip.bottom, lessThanOrEqualTo(t.getRect(find.byType(Shelf).first).top), reason: 'nothing sits under the tabs');
    await _finish(a);
  });

  testWidgets('a box that cannot listen, such as a Fire TV, shows no mic', (t) async {
    voice.able.value = false;
    addTearDown(() => voice.able.value = true);
    final a = await _boot(t, at: '/sports');
    expect(find.byIcon(Icons.mic_rounded), findsNothing);
    expect(find.text('Find a game or team'), findsOneWidget, reason: 'typing still works');
    await _finish(a);
  });

  testWidgets('the Sports header goes up with the cards and comes back with focus', (t) async {
    final a = await _boot(t, at: '/sports');
    final page = t.getRect(find.byType(CustomScrollView).first);
    Rect mic() => t.getRect(find.ancestor(of: find.byIcon(Icons.mic_rounded), matching: find.byType(Card0)).first);
    final start = mic().top;
    await _press(t, K.arrowDown);
    await _press(t, K.arrowDown);
    await _press(t, K.arrowDown);
    await t.pumpAndSettle();
    expect(mic().top, lessThan(start), reason: 'the header moved up with the page, not pinned over cards');
    for (var i = 0; i < 6 && !_focused().contains('All'); i++) {
      await _press(t, K.arrowUp);
    }
    await t.pumpAndSettle();
    expect(mic().top, greaterThanOrEqualTo(page.top), reason: 'going back up brings the header back');
    await _finish(a);
  });

  testWidgets('Live gives the screen to channels, with no page title', (t) async {
    final a = await _boot(t, at: '/live');
    expect(find.text('Type a number to jump'), findsNothing);
    final rows = find.byType(ListView).evaluate().map((e) => e.widget as ListView).where((l) => l.itemExtent != null);
    expect(rows.first.itemExtent, lessThan(70 * rowScale));
    await _finish(a);
  });

  testWidgets('Sports search stays on the open tab and Back clears it', (t) async {
    final a = await _boot(t, at: '/sports');
    await type(t, 'Find a game or team', 'warriors');
    expect(find.textContaining('Golden State Warriors'), findsWidgets);
    expect(find.textContaining('City Lights'), findsNothing);
    await type(t, 'Find a game or team', 'nobody plays this');
    expect(find.text('No games match "nobody plays this"'), findsOneWidget);
    expect(find.text('Search everything'), findsOneWidget);
    await _press(t, K.goBack);
    expect(find.text('No games match "nobody plays this"'), findsNothing);
    await _finish(a);
  });

  testWidgets('Movies search finds a title and says when nothing matches', (t) async {
    final a = await _boot(t, at: '/movies', prep: (s) {
      for (final (id, title) in [('m1', 'Film 1'), ('m2', 'Film 2')]) {
        s.db.execute("INSERT INTO find (kind, ref, text) VALUES ('movie', ?, ?)", [id, title]);
      }
    });
    await type(t, 'Find a title', 'film 2');
    expect(find.text('Film 2'), findsWidgets);
    expect(find.text('Film 3'), findsNothing);
    await type(t, 'Find a title', 'zzz');
    expect(find.text('No movies match "zzz"'), findsOneWidget);
    await _finish(a);
  });

  for (final at in ['/sports', '/movies', '/series', '/saved', '/recordings']) {
    testWidgets('the search box on $at can be reached by remote', (t) async {
      final a = await _boot(t, at: at);
      final lost = await unreachable(t);
      expect(lost.where((n) => n.contains('[field]')), isEmpty);
      expect(find.byType(PageSearch), findsOneWidget);
      await _finish(a);
    });
  }

  testWidgets('the remote can leave the loading page once channels arrive', (t) async {
    final a = await _boot(t, empty: true);
    final path = (await t.runAsync(() => a.store.demoPlaylist()))!;
    final nav = Navigator.of(t.element(find.text('Welcome to Lumen')), rootNavigator: true);
    final import = a.store.addPlaylist(path);
    final id = a.store.sql('SELECT max(id) AS id FROM source').first['id'] as int;
    unawaited(nav.push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => WelcomeLoading(sourceId: id, import: import), transitionDuration: Duration.zero)));
    for (var i = 0; i < 30 && find.text('Start watching').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await _settle(t);
    expect(find.text('Start watching'), findsOneWidget);
    expect(_focused(), contains('Start watching'), reason: 'focus lands on the way in');
    final lit = t.widget<AnimatedScale>(find.ancestor(of: find.text('Start watching'), matching: find.byType(AnimatedScale)).first).scale;
    expect(lit, greaterThan(1), reason: 'and it shows, so you can see where you are');
    await _press(t, K.select);
    expect(a.path, '/home');
    expect(find.text('Start watching'), findsNothing);
    expect(_bare(), isFalse);
    await _finish(a);
  });

  testWidgets('a text field is passed over until OK, and Down leaves it', (t) async {
    final a = await _boot(t, at: '/search');
    expect(_focused(), contains('Speak'), reason: 'speaking comes first, where typing is the slow way');
    await _press(t, K.arrowRight);
    final field = FocusManager.instance.primaryFocus;
    expect(_focused(), contains('[field]'));
    expect(t.testTextInput.isVisible, isFalse, reason: 'landing on a field does not open the keyboard');
    await _press(t, K.select);
    expect(t.testTextInput.isVisible, isTrue);
    t.testTextInput.enterText('warriors');
    // Results wait for a pause in typing, and games come from another isolate.
    await t.pump(const Duration(milliseconds: 200));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
    await _settle(t);
    expect(find.textContaining('Warriors'), findsWidgets);
    await _press(t, K.arrowDown);
    expect(t.testTextInput.isVisible, isFalse);
    expect(FocusManager.instance.primaryFocus, isNot(field));
    expect(_bare(), isFalse);
    await _finish(a);
  });

  testWidgets('Back leaves a text field before anything else, and Done does too', (t) async {
    final a = await _boot(t, at: '/search');
    await _press(t, K.arrowRight);
    final field = FocusManager.instance.primaryFocus;
    await _press(t, K.select);
    await _press(t, K.goBack);
    expect(t.testTextInput.isVisible, isFalse);
    expect(FocusManager.instance.primaryFocus, field);
    await _press(t, K.select);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await _settle(t);
    expect(t.testTextInput.isVisible, isFalse);
    expect(FocusManager.instance.primaryFocus, field);
    await _finish(a);
  });

  group('voice', () {
    const channel = MethodChannel('vesper/voice');
    void answer(WidgetTester t, Future<Object?> Function() reply) {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) => reply());
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    }

    Future<void> speak(WidgetTester t) async {
      await _press(t, K.select);
      await t.pump(const Duration(milliseconds: 200));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
      await _settle(t);
    }

    testWidgets('OK on Speak searches what was said, with no typing', (t) async {
      final a = await _boot(t, at: '/search');
      answer(t, () async => 'warriors');
      await speak(t);
      expect(find.widgetWithText(TextFormField, 'warriors'), findsOneWidget);
      expect(find.textContaining('Warriors'), findsWidgets);
      await _finish(a);
    });

    testWidgets('a box with no speech service says so', (t) async {
      final a = await _boot(t, at: '/search');
      answer(t, () async => throw PlatformException(code: 'no_service'));
      await speak(t);
      expect(find.textContaining('no speech service'), findsOneWidget);
      await _finish(a);
    });

    testWidgets('a refused microphone says where to allow it', (t) async {
      final a = await _boot(t, at: '/search');
      answer(t, () async => throw PlatformException(code: 'refused'));
      await speak(t);
      expect(find.textContaining('Allow it in your device settings'), findsOneWidget);
      await _finish(a);
    });
  });

  testWidgets('settings: OK goes straight into a section, and its controls answer OK', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    final a = await _boot(t, at: '/settings');
    expect(_focused(), contains('Overview'));
    // By name: the list grew a section (VPN for Live TV) since this was written.
    for (var i = 0; i < 16 && !_focused().contains('Playback'); i++) {
      await _press(t, K.arrowDown);
    }
    expect(_focused(), contains('Playback'));
    final before = a.store.playerPrefs.autoNext;
    await _press(t, K.select);
    expect(_focused(), isNot(contains('Playback')), reason: 'OK goes into the section, no Right needed');
    await _press(t, K.select);
    expect(a.store.playerPrefs.autoNext, !before);
    await _press(t, K.arrowLeft);
    expect(_focused(), contains('Playback'));
    // Back from inside a section returns to the list, not out of Settings.
    await _press(t, K.select);
    await _press(t, K.goBack);
    expect(_focused(), contains('Playback'), reason: 'the owner, 2026-11-11');
    expect(_onTab('/settings'), isFalse, reason: 'still in Settings, not out on the menu');
    await _finish(a);
  });

  testWidgets('in Appearance, Down alone reaches the Side menu switch', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    final a = await _boot(t, at: '/settings');
    for (var i = 0; i < 16 && !_focused().contains('Appearance'); i++) {
      await _press(t, K.arrowDown);
    }
    await _press(t, K.select);
    bool onSwitch() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<Switch>()?.key == const Key('provider-vod');
    for (var i = 0; i < 40 && !onSwitch(); i++) {
      await _press(t, K.arrowDown);
    }
    expect(onSwitch(), isTrue, reason: 'it was jumped over (the owner, 2026-11-11)');
    await _finish(a);
  });

  testWidgets('every settings section can be opened and left with the remote', (t) async {
    final a = await _boot(t, at: '/settings');
    for (var i = 0; i < 14; i++) {
      final at = _focused();
      await _press(t, K.select);
      expect(_bare(), isFalse, reason: 'section $i');
      // Back to the list with Left, where it left off, then on to the next. A
      // section with nothing to press keeps focus on the list.
      if (_focused() != at) {
        await _press(t, K.arrowLeft);
        expect(_focused(), at, reason: 'section $i');
      }
      await _press(t, K.arrowDown);
    }
    await _press(t, K.goBack);
    expect(_onTab('/settings'), isTrue);
    await _finish(a);
  });

  testWidgets('sports tabs and tiles', (t) async {
    final a = await _boot(t, at: '/sports');
    expect(_focused(), contains('Warriors'), reason: 'starts on the first game, not behind the header');
    await _press(t, K.arrowUp);
    expect(_focused(), isNot(contains('Warriors')), reason: 'Up reaches the tabs over the games');
    await _press(t, K.arrowDown);
    await _press(t, K.select);
    expect(a.path, startsWith('/game/'));
    await _press(t, K.goBack);
    expect(a.path, '/sports');
    expect(_focused(), contains('Warriors'));
    await _finish(a);
  });

  testWidgets('home starts on the banner button and rows reach their last tile', (t) async {
    final a = await _boot(t);
    expect(_bare(), isFalse);
    expect(_focused(), isNotEmpty);
    for (var i = 0; i < 6; i++) {
      await _press(t, K.arrowDown);
      expect(_bare(), isFalse);
    }
    await _finish(a);
  });

  testWidgets('a dialog takes focus, holds it, and gives it back', (t) async {
    final a = await _boot(t, at: '/sports');
    // Up past the day row and the tabs, to the keys at the top.
    for (var i = 0; i < 3; i++) {
      await _press(t, K.arrowUp);
    }
    for (var i = 0; i < 6 && !_focused().contains('Favorites'); i++) {
      await _press(t, K.arrowRight);
    }
    expect(_focused(), contains('Favorites'));
    await _press(t, K.select);
    expect(find.text('Find a team or player'), findsOneWidget);
    expect(_focused(), contains('[field]'));
    for (final k in [K.arrowLeft, K.arrowUp, K.arrowRight, K.arrowDown, K.arrowDown]) {
      await _press(t, k);
      expect(find.text('Your favorites'), findsWidgets);
      expect(_bare(), isFalse);
    }
    await _press(t, K.goBack);
    expect(find.text('Find a team or player'), findsNothing);
    expect(_focused(), contains('Favorites'));
    await _finish(a);
  });

  testWidgets('the first run works from the remote alone', (t) async {
    final a = await _boot(t, empty: true);
    expect(find.text('Welcome to Lumen'), findsOneWidget);
    expect(_focused(), contains('[field]'), reason: 'starts on the box that takes a source');
    expect(t.testTextInput.isVisible, isFalse);
    await _press(t, K.select);
    expect(t.testTextInput.isVisible, isTrue);
    await _press(t, K.goBack);
    await _press(t, K.arrowDown);
    expect(_focused(), isNot(contains('[field]')));
    expect(_bare(), isFalse);
    expect(find.byTooltip('Browse for a file'), findsNothing);
    expect(find.text('Playlist file'), findsNothing, reason: 'a TV box has no folder to browse');
    await _finish(a);
  });

  testWidgets('the first page signs in to a Lumen account, by remote', (t) async {
    final a = await _boot(t, empty: true);
    // First in the row of ways in, above the source box (the owner, 2026-11-17).
    for (var i = 0; i < 4 && !_focused().contains('Sign in'); i++) {
      await _press(t, K.arrowUp);
    }
    for (var i = 0; i < 8 && !_focused().contains('Sign in'); i++) {
      await _press(t, K.arrowLeft);
    }
    expect(_focused(), contains('Sign in'), reason: 'the owner, 2026-11-11');
    await _press(t, K.select);
    expect(find.text('Account'), findsWidgets);
    expect(_bare(), isFalse);
    expect(t.testTextInput.isVisible, isFalse, reason: 'its boxes wait for OK');
    await _press(t, K.goBack);
    expect(find.text('Welcome to Lumen'), findsOneWidget);
    await _finish(a);
  });

  testWidgets('a remote can pick each way of adding a source', (t) async {
    final a = await _boot(t, empty: true);
    expect(_focused(), contains('[field]'));
    await _press(t, K.arrowUp);
    expect(_focused(), contains('Backup'), reason: 'the row of choices just above the box');
    expect(_bare(), isFalse);
    // They wrap onto rows on the first-run page, with Sign in, Paste a link and
    // QR code at the top: found by name, as the wrap moves with the page's width.
    for (var i = 0; i < 4 && !_focused().contains('Paste a link'); i++) {
      await _press(t, K.arrowUp);
    }
    for (var i = 0; i < 4 && !_focused().contains('Paste a link'); i++) {
      await _press(t, _focused().contains('Sign in') ? K.arrowRight : K.arrowLeft);
    }
    expect(_focused(), contains('Paste a link'));
    for (var i = 0; i < 8 && !_focused().contains('Xtream login'); i++) {
      await _press(t, i.isEven ? K.arrowDown : K.arrowRight);
    }
    expect(_focused(), contains('Xtream login'));
    await _press(t, K.select);
    expect(find.text('Server'), findsOneWidget);
    expect(_bare(), isFalse);
    await _finish(a);
  });

  testWidgets('the profile picker takes the remote, and Back asks before leaving', (t) async {
    final a = await _boot(t, prep: (s) => s.createProfile('Sam'));
    expect(find.text('Who is watching?'), findsOneWidget);
    expect(_bare(), isFalse);
    await _press(t, K.goBack);
    expect(find.text('Leave Lumen?'), findsOneWidget);
    await _press(t, K.goBack);
    await _press(t, K.select);
    expect(find.text('Who is watching?'), findsNothing);
    expect(_bare(), isFalse, reason: 'focus moves into Home once someone is picked');
    await _finish(a);
  });

  testWidgets('multi adds a channel from the remote', (t) async {
    final a = await _boot(t, at: '/multiview');
    expect(_focused(), contains('Add a channel'), reason: 'starts on the first tile, not the layout numbers');
    await _press(t, K.select);
    expect(find.byType(ChannelPicker), findsOneWidget);
    expect(_bare(), isFalse);
    expect(_focused(), contains('Daily News'), reason: 'the picker starts on its list');
    await _press(t, K.goBack);
    expect(find.byType(ChannelPicker), findsNothing);
    expect(_focused(), contains('Add a channel'));
    await _finish(a);
  });

  testWidgets('a source opens from Settings, and Back closes it before anything else', (t) async {
    final a = await _boot(t, at: '/settings');
    await _press(t, K.arrowRight);
    await _press(t, K.select);
    expect(find.text('All sources'), findsOneWidget);
    expect(_bare(), isFalse);
    await _press(t, K.goBack);
    expect(find.text('All sources'), findsNothing);
    expect(_bare(), isFalse);
    expect(a.path, '/settings');
    await _finish(a);
  });

  testWidgets('the accent can be set with arrows alone', (t) async {
    final a = await _boot(t, at: '/settings');
    // down the list to Appearance, wherever Settings' order puts it
    var opened = false;
    for (var i = 0; i < 30 && !_focused().contains('Appearance'); i++) {
      // the App part opens first, once
      final open = !opened && _focused() == 'App';
      if (open) opened = true;
      await _press(t, open ? K.select : K.arrowDown);
    }
    expect(_focused(), contains('Appearance'));
    await _press(t, K.select);
    await _press(t, K.arrowRight);
    expect(_focused(), contains('Evening'), reason: 'the theme cards take focus first');
    await _press(t, K.arrowDown);
    await _press(t, K.arrowDown);
    expect(_bare(), isFalse, reason: 'the color dots take focus');
    for (var i = 0; i < 6; i++) {
      await _press(t, K.arrowRight);
    }
    await _press(t, K.select);
    await t.pump(const Duration(milliseconds: 200));
    await _press(t, K.arrowDown);
    await _press(t, K.arrowRight);
    await t.pump(const Duration(milliseconds: 200));
    expect(a.store.pref('accent'), startsWith('#'), reason: 'Right moved the color track');
    await _finish(a);
  });

  testWidgets('home can be customized without a mouse', (t) async {
    final a = await _boot(t);
    await _press(t, K.arrowDown);
    for (var i = 0; i < 12 && !_focused().contains('Customize'); i++) {
      await _press(t, K.arrowRight);
    }
    expect(_focused(), contains('Customize'));
    await _press(t, K.select);
    expect(find.text('Empty rows stay out of the way even when they are on.'), findsOneWidget);
    expect(_bare(), isFalse);
    await _press(t, K.goBack);
    expect(_focused(), contains('Customize'));
    await _finish(a);
  });

  testWidgets('the Guide menus open and close from the toolbar', (t) async {
    final a = await _boot(t, at: '/guide');
    await _press(t, K.arrowUp);
    for (var i = 0; i < 12 && !_focused().contains('Style'); i++) {
      await _press(t, K.arrowRight);
    }
    expect(_focused(), contains('Style'));
    await _press(t, K.select);
    expect(find.text('Channel numbers'), findsOneWidget);
    expect(_focused(), contains('Colorful'));
    await _press(t, K.select);
    expect(a.store.pref('guide.tint'), 'color');
    await _press(t, K.arrowDown);
    expect(_focused(), contains('Channel numbers'));
    await _press(t, K.select);
    expect(a.store.pref('guide.numbers'), '0');
    expect(find.text('Channel numbers'), findsOneWidget, reason: 'it stays open for the next switch');
    await _press(t, K.goBack);
    expect(find.text('Channel numbers'), findsNothing);
    expect(_focused(), contains('Style'), reason: 'focus returns to the button');
    await _finish(a);
  });

  testWidgets('a remote edits channels with the buttons, and Back leaves', (t) async {
    final a = await _boot(t, at: '/live');
    // It sits over the channel list, beside the filter box.
    for (var i = 0; i < 6 && !_focused().contains('Edit channels'); i++) {
      await _press(t, _focused().contains('[field]') ? K.arrowLeft : K.arrowUp);
    }
    expect(_focused(), contains('Edit channels'), reason: 'reached from the list');
    await _press(t, K.select);
    expect(_focused(), contains('Done editing'), reason: 'the remote keeps its place');
    await _press(t, K.arrowDown);
    expect(find.text('Top'), findsOneWidget);
    expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing, reason: 'nothing here needs a mouse');
    final s = a.store;
    final ids = [for (final r in s.channelPage(const ChannelView(), limit: 9)) r['id'] as String];
    for (var i = 0; i < 8 && !_focused().contains('Kids Zone'); i++) {
      await _press(t, K.arrowDown);
    }
    await _press(t, K.arrowUp);
    expect(_focused(), contains('Wild Planet'));
    await _press(t, K.select);
    expect(find.text('1 ticked'), findsOneWidget);
    for (var i = 0; i < 12 && !const {'Top', 'Up', 'Down', 'Number'}.contains(_focused().trim()); i++) {
      await _press(t, K.arrowUp);
    }
    for (var i = 0; i < 4 && _focused().trim() != 'Top'; i++) {
      await _press(t, K.arrowLeft);
    }
    expect(_focused(), contains('Top'));
    await _press(t, K.select);
    expect(s.channelPage(const ChannelView(), limit: 1).first['label'], 'Wild Planet');
    expect(_focused(), contains('Top'), reason: 'so it can be pressed again, or moved along to Down');
    await _press(t, K.arrowRight);
    await _press(t, K.arrowRight);
    expect(_focused(), contains('Down'));
    await _press(t, K.select);
    expect(s.channelPage(const ChannelView(), limit: 2).last['label'], 'Wild Planet');
    expect(ids.length, 5);
    await _press(t, K.goBack);
    expect(find.text('Top'), findsNothing, reason: 'Back leaves editing before it leaves the page');
    expect(a.path, '/live');
    await _finish(a);
  });

  testWidgets('every screen fits the TV canvas, at any size the box reports', (t) async {
    final a = await _boot(t);
    for (final (size, ratio) in const [(Size(1920, 1080), 1.0), (Size(1920, 1080), 2.0), (Size(1280, 720), 1.0), (Size(3840, 2160), 2.0)]) {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = ratio;
      for (final path in ['/home', '/live', '/guide', '/sports', '/multiview', '/movies', '/series', '/saved', '/recordings', '/search', '/settings', '/matches']) {
        a.router.go(path);
        await _settle(t);
        expect(t.takeException(), isNull, reason: '$path at $size x$ratio');
      }
      expect(MediaQuery.of(t.element(find.byType(HomeScreen, skipOffstage: false).evaluate().isEmpty ? find.byType(MatchesScreen) : find.byType(HomeScreen))).size.height, tvCanvasHeight);
    }
    await _finish(a);
  });

  testWidgets('no live blur on a TV, and the desktop keeps its own', (t) async {
    final a = await _boot(t, at: '/guide');
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    await _finish(a);
    tvMode = false;
    await t.pumpWidget(const Directionality(textDirection: TextDirection.ltr, child: Glass0(child: SizedBox())));
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  group('player keys', () {
    RemoteAct? act(K k, {bool controls = false, bool panel = false, bool live = true, bool repeat = false}) => remoteAct(k, controls: controls, panel: panel, live: live, repeat: repeat);

    test('Up changes channel on live, with the Channel keys doing the same; Down is the player\'s own', () {
      expect(act(K.arrowUp), RemoteAct.channelUp);
      // Down shows the controls first, then changes channel (PlayerRemote, 2026-11-11).
      expect(act(K.arrowDown), isNull);
      expect(act(K.channelUp), RemoteAct.channelUp);
      expect(act(K.channelDown), RemoteAct.channelDown);
      expect(act(K.arrowUp, repeat: true), isNull, reason: 'holding must not race through channels');
      expect(act(K.arrowUp, live: false), isNull);
    });

    test('Left and Right seek, and hand over to the controls when they are up', () {
      expect(act(K.arrowLeft), RemoteAct.rewind);
      expect(act(K.arrowRight), RemoteAct.forward);
      expect(act(K.arrowRight, repeat: true), RemoteAct.forward);
      expect(act(K.arrowLeft, controls: true), isNull);
      expect(act(K.arrowUp, controls: true), isNull);
      expect(act(K.arrowLeft, panel: true), isNull);
      expect(act(K.channelUp, controls: true), RemoteAct.channelUp);
    });

    test('the extra keys some remotes have reach what the desktop keys do', () {
      expect(act(K.mediaLast), RemoteAct.lastChannel);
      expect(act(K.mediaLast, live: false), isNull, reason: 'a film has no last channel');
      expect(act(K.closedCaptionToggle, controls: true), RemoteAct.subtitles);
      expect(act(K.mediaAudioTrack), RemoteAct.audio);
      expect(act(K.mediaRecord), RemoteAct.record);
      expect(act(K.mediaRecord, live: false), isNull);
      expect(act(K.zoomToggle), RemoteAct.shape);
      expect(act(K.closedCaptionToggle, repeat: true), isNull, reason: 'holding must not flick subtitles on and off');
    });

    test('media keys work whatever is showing', () {
      expect(act(K.mediaPlayPause, controls: true), RemoteAct.playPause);
      expect(act(K.mediaRewind, panel: true), RemoteAct.rewind);
      expect(act(K.mediaFastForward, repeat: true), RemoteAct.forward);
      expect(act(K.mediaStop), RemoteAct.stop);
      expect(act(K.contextMenu), RemoteAct.more);
      expect(act(K.contextMenu, panel: true), isNull);
      expect(act(K.guide, live: false), isNull);
    });

    test('holding a seek key goes faster', () {
      expect(seekStep(0).inSeconds, 10);
      expect(seekStep(10).inSeconds, 30);
      expect(seekStep(30).inSeconds, 60);
    });

    testWidgets('keys reach the player, OK shows controls, and Back closes one thing at a time', (t) async {
      final got = <RemoteAct>[];
      final digits = <int>[];
      var oks = 0;
      var controls = false;
      var left = false;
      late void Function(bool) setControls;
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final root = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: root,
          builder: (_, c) => TvFrame(navigator: root, child: c!),
          home: Builder(
            builder: (c) => Scaffold(
              body: Center(
                child: TextButton(
                  autofocus: true,
                  onPressed: () => Navigator.of(c).push(
                    MaterialPageRoute<void>(
                      builder: (_) => StatefulBuilder(
                        builder: (c2, s) {
                          setControls = (v) => s(() => controls = v);
                          return PopScope(
                            canPop: false,
                            onPopInvokedWithResult: (did, _) {
                              if (did) return;
                              if (controls) {
                                s(() => controls = false);
                              } else {
                                left = true;
                                Navigator.of(c2).pop();
                              }
                            },
                            child: PlayerRemote(
                              focusNode: focus,
                              controls: controls,
                              panel: false,
                              live: true,
                              onAct: (a, _) => got.add(a),
                              onDigit: digits.add,
                              onOk: () {
                                oks++;
                                s(() => controls = true);
                              },
                              onAnyKey: () {},
                              child: const Scaffold(body: SizedBox.expand()),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(t);
      await _press(t, K.select);
      for (final k in [K.arrowUp, K.channelDown, K.arrowLeft, K.mediaPlayPause]) {
        await _press(t, k);
      }
      expect(got, [RemoteAct.channelUp, RemoteAct.channelDown, RemoteAct.rewind, RemoteAct.playPause]);
      // The first Down brings the controls up; with nothing below in them, the
      // second changes to the channel below (the owner, 2026-11-11).
      got.clear();
      await _press(t, K.arrowDown);
      expect(controls, isTrue);
      expect(got, isEmpty);
      await _press(t, K.arrowDown);
      expect(got, [RemoteAct.channelDown]);
      setControls(false);
      await _settle(t);
      got.clear();
      oks = 0;
      await _press(t, K.digit4);
      await _press(t, K.digit2);
      expect(digits, [4, 2]);
      await _press(t, K.select);
      expect(oks, 1);
      expect(controls, isTrue);
      got.clear();
      await _press(t, K.arrowRight);
      expect(got, isEmpty, reason: 'with the controls up, arrows move across them');
      await _press(t, K.goBack);
      expect(controls, isFalse);
      expect(left, isFalse, reason: 'the first Back only hides the controls');
      await _press(t, K.goBack);
      expect(left, isTrue);
    });
  });

  testWidgets('the guide over the player takes OK and Back from a remote', (t) async {
    final store = await _store(t);
    final tuned = <String>[];
    var closed = false;
    await t.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          home: Scaffold(body: FocusScope(autofocus: true, child: GuideOverlay(store: store, current: null, onTune: tuned.add, onClose: () => closed = true))),
        ),
      ),
    );
    await t.pump();
    await _press(t, K.arrowDown);
    await _press(t, K.select);
    expect(tuned, hasLength(1));
    await _press(t, K.goBack);
    expect(closed, isTrue);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async => store.dispose());
  });

  test('a TV spends far less memory than a desktop, in one place', () {
    tvMode = false;
    expect(BufferSize.standard.backMb, 256);
    expect(budget.imageCacheMb, 600);
    tvMode = true;
    expect(BufferSize.standard.backMb, 96);
    expect(BufferSize.large.forwardMb + BufferSize.large.backMb, lessThan(300));
    expect(budget.imageCacheMb, 48);
    expect(budget.multiTiles, 4);
  });

  // Refreshed on request and never compared, as in screens_test.dart: flutter test --update-goldens test/tv_test.dart
  testWidgets('previews', (t) async {
    if (!autoUpdateGoldenFiles) return;
    Future<void> font(String family, List<String> files) async {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
      }
      await l.load();
    }

    await t.runAsync(() async {
      await font(uiFont!, [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\seguisb.ttf', r'C:\Windows\Fonts\segoeuib.ttf']);
      await font('MaterialIcons', [r'C:\Users\benbn\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf']);
    });
    final a = await _boot(t);
    Future<void> shot(String name) async {
      await _settle(t);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('previews/tv-$name.png'));
    }

    await shot('home');
    await _press(t, K.arrowDown);
    await _press(t, K.arrowDown);
    await shot('home-row');
    await _press(t, K.goBack);
    await t.pump(const Duration(milliseconds: 400));
    await shot('rail');
    for (final path in ['/live', '/guide', '/sports', '/movies', '/settings', '/search', '/multiview']) {
      a.router.go(path);
      await _settle(t);
      await _press(t, K.arrowRight);
      await shot(path.substring(1));
    }
    await _finish(a);
  });

  testWidgets('the desktop shell is untouched when TV mode is off', (t) async {
    tvMode = false;
    final store = await _store(t);
    t.view.physicalSize = const Size(1500, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Shell(path: '/saved', child: SavedScreen()))));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Ctrl K'), findsOneWidget);
    expect(find.byTooltip('Minimize'), findsOneWidget);
    expect(find.byType(TvFrame), findsNothing);
    expect(MediaQuery.of(t.element(find.byType(SavedScreen))).size, const Size(1500, 900));
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async => store.dispose());
  });

  testWidgets('a mouse press on the side panel moves at once, before the release', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    tvMode = false;
    final store = await _store(t);
    t.view.physicalSize = const Size(1500, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Page<void> page(GoRouterState s) => NoTransitionPage<void>(key: s.pageKey, child: const SizedBox());
    final router = GoRouter(
      initialLocation: '/saved',
      routes: [
        ShellRoute(
          builder: (_, s, child) => Shell(path: s.uri.path, child: child),
          routes: [for (final path in const ['/saved', '/live']) GoRoute(path: path, pageBuilder: (_, s) => page(s))],
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router)));
    await t.pump(const Duration(milliseconds: 100));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.down(t.getCenter(find.text('Live')));
    await t.pump();
    expect(router.state.uri.path, '/live', reason: 'the page moves on the press');
    await mouse.up();
    await t.pump(const Duration(milliseconds: 300));
    expect(router.state.uri.path, '/live');
    await mouse.removePointer();
    // Leaving a page by the side menu marks it as left for a second, so a
    // preview with sound can go on in the pop-out (popout.dart, leavePage).
    await t.pump(const Duration(seconds: 1));
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async => store.dispose());
  });

  testWidgets('the favorites pop-up keeps its row of sports inside it', (t) async {
    final a = await _boot(t, at: '/sports');
    // A page's own rows still run on past their edge on a TV.
    final page = find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal);
    expect(t.widgetList<SingleChildScrollView>(page).any((w) => w.clipBehavior == Clip.none), isTrue);
    showDialog<void>(context: t.element(find.byType(SportsScreen)), builder: (_) => const TeamsDialog());
    await _settle(t);
    final pop = t.getRect(find.byType(TeamsDialog));
    final sports = find.descendant(of: find.byType(TeamsDialog), matching: page);
    expect(t.widget<SingleChildScrollView>(sports).clipBehavior, Clip.hardEdge, reason: 'cut off at the pop-up, not spilling over the page');
    final row = t.getRect(sports);
    expect(row.left, greaterThanOrEqualTo(pop.left));
    expect(row.right, lessThanOrEqualTo(pop.right));
    await _finish(a);
  });
}
