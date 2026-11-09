import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/watch/watch_play_args.dart';
import 'package:vesper/screens/watch/watch_player.dart';
import 'package:vesper/screens/watch/watch_player_controls.dart';
import 'package:vesper/screens/watch/watch_player_deck.dart';
import 'package:vesper/screens/watch/watch_routes.dart' show watchPlayRoute;
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';
import 'package:vesper/ui/watch_look.dart';

import 'quiet_store.dart';
import 'watch_fake_deck.dart';
import 'watch_fixtures.dart';

// The Movies & Shows player's controls showing what the player is really doing,
// whichever way that changed. The engine is a stand-in, as in watch_player_test.

const _len = Duration(minutes: 50);

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _key(WidgetTester t, LogicalKeyboardKey key) async {
  await simulateKeyDownEvent(key);
  await simulateKeyUpEvent(key);
  await _settle(t);
}

double _controls(WidgetTester t) => t.widget<AnimatedOpacity>(find.ancestor(of: find.byType(WatchControls), matching: find.byType(AnimatedOpacity)).first).opacity;

// The round Play or Pause key at the bottom left, and the big one in the middle.
IconData _bottomKey(WidgetTester t) => t.widget<WRound>(find.byWidgetPredicate((w) => w is WRound && (w.tip == 'Play' || w.tip == 'Pause'))).icon;
IconData _middleKey(WidgetTester t) => t.widget<WRound>(find.byWidgetPredicate((w) => w is WRound && w.tip.endsWith('(Space)') && w.size == 84)).icon;

void main() {
  late Store store;
  late Directory dir;
  final decks = <FakeDeck>[];

  setUp(() {
    decks.clear();
    makeWatchDeck = (_) {
      final d = FakeDeck();
      decks.add(d);
      return d;
    };
  });
  tearDown(() => makeWatchDeck = EngineDeck.new);

  final show = parseMeta(fakeShowMeta)!;
  final stream = parseStreams({
    'streams': [
      {'name': 'Duck\n1080p', 'description': 'Northbound.S01E01.1080p.WEB', 'url': 'https://cdn.example.test/e1'},
    ],
  }, addonId: 1, addonName: 'Test Streams').single;

  Future<void> boot(WidgetTester t, {bool tv = false}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwps');
    store = (await t.runAsync(() async => quietStore(p.join(dir.path, 'v.db'), dir.path)))!;
    final router = GoRouter(
      initialLocation: '/start',
      routes: [
        GoRoute(path: '/start', builder: (_, _) => const Scaffold(body: Center(child: Text('Start')))),
        GoRoute(path: '/watch', builder: (_, _) => const Scaffold(body: Text('Movies home'))),
        GoRoute(path: '/watch/streams/:type/:id', builder: (_, _) => const Scaffold(body: Text('Streams'))),
        watchPlayRoute,
      ],
    );
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
      tvMode = null;
    });
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router)));
    await t.pump();
    unawaited(router.push('/watch/play', extra: WatchPlayArgs(meta: show, videoId: 'tt9100001:1:1', stream: stream, label: 'S1 · E1', streams: [stream])));
    await _settle(t);
    decks.single.play(const Duration(minutes: 5), _len);
    await _settle(t);
  }

  testWidgets('the Play and Pause keys follow the player however it changed', (t) async {
    await boot(t);
    final d = decks.single;
    void expectPlaying(bool on, String how) {
      final icon = on ? Icons.pause_rounded : Icons.play_arrow_rounded;
      expect(d.playing, on, reason: how);
      expect(_bottomKey(t), icon, reason: '$how: the key at the bottom left');
      expect(_middleKey(t), icon, reason: '$how: the big key in the middle');
    }

    expectPlaying(true, 'playing from the start');

    // A click on the picture waits a moment, in case it is a double click,
    // which the player times by the real clock.
    Future<void> click() async {
      await t.tapAt(const Offset(500, 420));
      await t.pump(const Duration(milliseconds: 300));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await _settle(t);
    }

    await click();
    expectPlaying(false, 'a click on the picture');
    await click();
    expectPlaying(true, 'a second click on the picture');

    await _key(t, LogicalKeyboardKey.space);
    expectPlaying(false, 'Space');
    await _key(t, LogicalKeyboardKey.keyK);
    expectPlaying(true, 'K');

    await t.tap(find.byWidgetPredicate((w) => w is WRound && w.tip == 'Pause'));
    await _settle(t);
    expectPlaying(false, 'the key itself');
    await t.tap(find.byWidgetPredicate((w) => w is WRound && w.tip == 'Play (Space)'));
    await _settle(t);
    expectPlaying(true, 'the big key');

    await _key(t, LogicalKeyboardKey.mediaPlayPause);
    expectPlaying(false, "the keyboard's Play/Pause media key");
    await _key(t, LogicalKeyboardKey.mediaPlay);
    expectPlaying(true, 'the Play media key');
    await _key(t, LogicalKeyboardKey.mediaPause);
    expectPlaying(false, 'the Pause media key');
    await _key(t, LogicalKeyboardKey.mediaPause);
    expectPlaying(false, 'Pause again leaves it paused');
    expect(d.toggles, 9);

    // The engine changing by itself, as when a stream picks up again or stops.
    // The end of an episode moves on to the next, in watch_player_test.
    d
      ..playing = true
      ..notifyListeners();
    await _settle(t);
    expectPlaying(true, 'the engine playing again by itself');
    d
      ..playing = false
      ..notifyListeners();
    await _settle(t);
    expectPlaying(false, 'the engine stopping by itself');
  });

  testWidgets('a click on the timeline seeks there and does not pause', (t) async {
    await boot(t);
    final d = decks.single;
    final bar = t.getRect(find.byType(WatchSeekBar));
    await t.tapAt(Offset(bar.left + bar.width / 2, bar.center.dy));
    await t.pump(const Duration(milliseconds: 300));
    await _settle(t);
    expect(d.seeks.single, const Duration(minutes: 25));
    expect(d.toggles, 0);
    expect(find.text('25:00 / 50:00'), findsOneWidget, reason: 'the time follows the seek');
  });

  testWidgets('the controls hide again once playing picks up by itself', (t) async {
    await boot(t);
    final d = decks.single;
    d
      ..playing = false
      ..notifyListeners();
    await t.pump(const Duration(seconds: 4));
    await _settle(t);
    expect(_controls(t), 1, reason: 'paused, the controls stay');

    d
      ..playing = true
      ..notifyListeners();
    await t.pump(const Duration(seconds: 4));
    await _settle(t);
    expect(_controls(t), 0);
  });

  testWidgets('a long drag along the timeline keeps the controls up', (t) async {
    await boot(t);
    final bar = t.getRect(find.byType(WatchSeekBar));
    final g = await t.startGesture(Offset(bar.left + 100, bar.center.dy), kind: PointerDeviceKind.mouse);
    for (var i = 1; i <= 25; i++) {
      await g.moveBy(const Offset(20, 0));
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(_controls(t), 1, reason: 'five seconds of dragging');
    await g.up();
    await t.pump(const Duration(seconds: 4));
    await _settle(t);
    expect(_controls(t), 0, reason: 'let go, they hide as usual');
  });

  testWidgets('on a remote, the Play and Pause media keys follow the player too', (t) async {
    await boot(t, tv: true);
    final d = decks.single;
    await _key(t, LogicalKeyboardKey.arrowUp);
    expect(_controls(t), 1);
    expect(_bottomKey(t), Icons.pause_rounded);
    await _key(t, LogicalKeyboardKey.mediaPlayPause);
    expect(d.playing, isFalse);
    expect(_bottomKey(t), Icons.play_arrow_rounded);
    await _key(t, LogicalKeyboardKey.select);
    expect(d.playing, isTrue, reason: 'OK on the focused key');
    expect(_bottomKey(t), Icons.pause_rounded);
  });
}
