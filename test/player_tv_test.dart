import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/finder.dart';
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/player_languages.dart';
import 'package:vesper/screens/player_remote.dart';
import 'package:vesper/screens/player_round.dart' show closeRound, roundOpen, toggleRound;
import 'package:vesper/screens/popout.dart' show canPopOut;
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

typedef K = LogicalKeyboardKey;

// The player's new pieces on a remote: the Other languages panel, the Games on
// now box, the row of keys that holds them, and the pop-out kept off a TV. The
// player itself needs libmpv and has its own test in tv_player_test.dart.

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
    e.visitChildren(walk);
  }

  if (c is Element) walk(c);
  return words.join(' ');
}

Feed _f(String id, String title) => Feed(id, title, null, null, 0, '');

Future<Store> _store(WidgetTester t, {bool games = false}) async {
  final dir = Directory.systemTemp.createTempSync('vptv');
  return (await t.runAsync(() async {
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    if (games) {
      final now = nowS();
      for (final (id, home, away) in [('a', 'Golden State Warriors', 'Los Angeles Lakers'), ('b', 'City Lights', 'Lake Kings')]) {
        s.db.execute("INSERT INTO game (id, league, home, away, home_short, away_short, home_score, away_score, state, clock, start_at, sport, kind) VALUES (?, 'NBA', ?, ?, 'H', 'A', '1', '2', 'in', 'Q3 4:10', ?, 'Basketball', 'team')", [id, home, away, now]);
      }
    }
    return s;
  }))!;
}

/// A TV frame around a plain page, as main.dart puts one around the app.
Future<void> _boot(WidgetTester t, Store s, Widget page) async {
  t.view.physicalSize = const Size(1920, 1080);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final root = GlobalKey<NavigatorState>();
  await t.pumpWidget(
    StoreScope(
      store: s,
      child: MaterialApp(navigatorKey: root, theme: buildTheme(accentFrom(null)), builder: (_, c) => TvFrame(navigator: root, child: c!), home: Scaffold(body: page)),
    ),
  );
  await _settle(t);
}

Future<void> _done(WidgetTester t, Store s) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
  await t.runAsync(() async => s.dispose());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => tvMode = true);
  tearDown(() {
    tvMode = null;
    watchingGame = null;
    closeRound();
  });

  test('a TV never moves a heard preview to the pop-out', () {
    expect(canPopOut, isFalse);
  });

  test('the list Channel + and - keep to is named in words', () {
    expect(withinName(null), 'All channels');
    expect(withinName(const ChannelView(starred: true)), 'Starred');
  });

  testWidgets('the game keys show only while a game from its page plays', (t) async {
    final s = await _store(t);
    await _boot(t, s, const Text('home'));
    final c = t.element(find.text('home'));
    void tune(String _) {}
    expect(gameRemoteKeys(c, 'x', tune, () => throw StateError('no engine')), isEmpty);

    watchingGame = WatchingGame('Rennes vs Olympiacos', [_f('x', 'US Rennes vs. Olympiacos'), _f('y', 'ES: DAZN LaLiga')], 'g1');
    final keys = gameRemoteKeys(c, 'x', tune, () => throw StateError('no engine'));
    expect([for (final k in keys) (k as RemoteKey).label], ['Languages', 'Games on now']);

    // A channel that is not one of the game's feeds has no other languages to offer.
    expect([for (final k in gameRemoteKeys(c, 'z', tune, () => throw StateError('no engine'))) (k as RemoteKey).label], ['Games on now']);
    await _done(t, s);
  });

  testWidgets('a row of keys too wide for the screen scrolls with focus', (t) async {
    final s = await _store(t);
    final first = FocusNode();
    addTearDown(first.dispose);
    await _boot(
      t,
      s,
      Center(
        child: SizedBox(
          width: 520,
          child: RemoteKeyRow(
            start: [RemoteKey(Icons.pause_rounded, 'Pause', () {}, focusNode: first)],
            end: [for (var i = 1; i <= 10; i++) RemoteKey(Icons.circle, 'Key $i', () {})],
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull, reason: 'nothing runs off the edge');
    first.requestFocus();
    await _settle(t);
    expect(_focused(), 'Pause');
    for (var i = 0; i < 10; i++) {
      await _press(t, K.arrowRight);
    }
    expect(_focused(), 'Key 10');
    // The last key was scrolled into view, not left past the edge.
    expect(t.getRect(find.text('Key 10')).right, lessThanOrEqualTo(t.getRect(find.byType(RemoteKeyRow)).right + 1));
    // Nothing is lost at the end, and Left walks back out to the start.
    await _press(t, K.arrowRight);
    expect(_focused(), 'Key 10');
    for (var i = 0; i < 10; i++) {
      await _press(t, K.arrowLeft);
    }
    expect(_focused(), 'Pause');
    await _done(t, s);
  });

  testWidgets('Other languages by remote: starts on the playing feed, stays open, Back closes it', (t) async {
    final s = await _store(t);
    await _boot(t, s, const Text('home'));
    final tuned = <String>[];
    final feeds = [_f('en1', 'US Rennes vs. Olympiacos'), _f('en2', 'US Rennes vs. Olympiacos 2'), _f('es', 'ES: DAZN LaLiga')];
    final g = WatchingGame('Rennes vs Olympiacos', feeds, 'g1');
    showLanguages(t.element(find.text('home')), g, 'en1', tuned.add);
    await _settle(t);
    expect(find.text('Other languages'), findsOneWidget);
    // A remote closes it with Back, so there is no close key to stop on.
    expect(find.byTooltip('Close'), findsNothing);
    expect(_focused(), contains('English 1'), reason: 'focus starts on the feed playing');

    // A pick switches and leaves the panel open, with focus on the new one.
    await _press(t, K.arrowDown);
    expect(_focused(), contains('English 2'));
    await _press(t, K.select);
    expect(tuned, ['en2']);
    expect(find.text('Other languages'), findsOneWidget);
    expect(_focused(), contains('English 2'));

    // A language opens by OK to show its channels.
    await _press(t, K.arrowDown);
    expect(_focused(), contains('Spanish'));
    expect(find.text('ES: DAZN LaLiga'), findsNothing);
    await _press(t, K.select);
    expect(find.text('ES: DAZN LaLiga'), findsOneWidget);
    await _press(t, K.arrowDown);
    expect(_focused(), contains('ES: DAZN LaLiga'));

    // Back closes the panel and nothing else.
    await _press(t, K.goBack);
    expect(find.text('Other languages'), findsNothing);
    expect(find.text('home'), findsOneWidget);
    await _done(t, s);
  });

  testWidgets('Games on now by remote: a fixed place on the right, focus inside, Back closes it', (t) async {
    final s = await _store(t, games: true);
    await _boot(t, s, const Text('home'));
    watchingGame = WatchingGame('Golden State Warriors vs Los Angeles Lakers', [], 'a');
    toggleRound(t.element(find.text('home')), (_) {}, () => throw StateError('no engine'));
    await _settle(t);
    expect(roundOpen, isTrue);
    expect(t.takeException(), isNull);
    expect(_focused(), contains('Golden State Warriors'), reason: 'focus starts on the game playing');
    // Clear of the middle of the picture, where a drag would have put it on a PC.
    expect(t.getRect(find.text('Golden State Warriors').first).left, greaterThan(1920 / 2));
    expect(find.text('Back closes'), findsOneWidget);

    await _press(t, K.goBack);
    expect(roundOpen, isFalse);
    expect(find.text('Golden State Warriors'), findsNothing);
    expect(find.text('home'), findsOneWidget);
    await _done(t, s);
  });
}
