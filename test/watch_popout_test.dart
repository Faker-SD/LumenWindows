import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/popout.dart';
import 'package:vesper/screens/watch/watch_play_args.dart';
import 'package:vesper/screens/watch/watch_player.dart';
import 'package:vesper/screens/watch/watch_player_controls.dart';
import 'package:vesper/screens/watch/watch_player_deck.dart';
import 'package:vesper/screens/watch/watch_routes.dart' show watchPlayRoute;
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/subtitle_look.dart' show LiveSubtitles;
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fake_deck.dart';
import 'watch_fixtures.dart';

// Movies & Shows in the pop-out window, with a stand-in for the engine:
// nothing plays, so these cover handing the playback over, the window's keys,
// coming back, closing and the next episode. Real video, and moving a real
// window around the screen, need libmpv and the owner's eyes.

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

List<WatchStream> _ep1() => parseStreams(
  {
    'streams': [
      {
        'name': '[TB⚡] Duck\n1080p',
        'description': 'Northbound.S01E01.1080p.WEB\n⚙️ FLUX',
        'url': 'https://cdn.example.test/e1-a',
        'behaviorHints': {'bingeGroup': 'duck|1080p|FLUX'},
      },
      {
        'name': '[TB⚡] Duck\n720p',
        'description': 'Northbound.S01E01.720p.WEB\n⚙️ OTHER',
        'url': 'https://cdn.example.test/e1-b',
        'behaviorHints': {'bingeGroup': 'duck|720p|OTHER'},
      },
    ],
  },
  addonId: 1,
  addonName: 'Test Streams',
);

const _ep2 = {
  'streams': [
    {
      'name': '[TB⚡] Duck\n720p',
      'description': 'Northbound.S01E02.720p\n⚙️ OTHER',
      'url': 'https://cdn.example.test/e2-b',
      'behaviorHints': {'bingeGroup': 'duck|720p|OTHER'},
    },
    {
      'name': '[TB⚡] Duck\n1080p',
      'description': 'Northbound.S01E02.1080p\n⚙️ FLUX',
      'url': 'https://cdn.example.test/e2-a',
      'behaviorHints': {'bingeGroup': 'duck|1080p|FLUX'},
    },
  ],
};

const _len = Duration(minutes: 50);
const _ep1Id = 'tt9100001:1:1';

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  late Store store;
  late Directory dir;
  final decks = <FakeDeck>[];

  setUp(() {
    decks.clear();
    watchQuietEpisodes = 0;
    makeWatchDeck = (_) {
      final d = FakeDeck();
      decks.add(d);
      return d;
    };
    clearStreamCache();
    addonHttp = MockClient((r) async {
      final path = Uri.decodeComponent(r.url.path);
      if (path.endsWith('/manifest.json')) return _json(fakeStreamManifest);
      if (path.contains('/stream/series/tt9100001:1:2')) return _json(_ep2);
      return _json({'streams': []});
    });
  });
  tearDown(() {
    makeWatchDeck = EngineDeck.new;
    addonHttp = null;
  });

  final show = parseMeta(fakeShowMeta)!;
  WatchPlayArgs args() {
    final s = _ep1();
    return WatchPlayArgs(meta: show, videoId: _ep1Id, stream: s.first, label: 'S1 · E1', episodeTitle: 'The Long Haul', streams: s, from: const Duration(minutes: 5));
  }

  Future<GoRouter> boot(WidgetTester t, [WatchPlayArgs? a]) async {
    tvMode = false;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwpo');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://streams.example.test/k/manifest.json');
      return s;
    }))!;
    final router = GoRouter(
      initialLocation: '/start',
      routes: [
        GoRoute(
          path: '/start',
          builder: (_, _) => const Scaffold(body: Center(child: Text('Start'))),
        ),
        watchPlayRoute,
      ],
    );
    addTearDown(() async {
      // The pop-out is one for the whole app, so it is emptied between tests.
      await popOut.close();
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
      tvMode = null;
    });
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp.router(
          theme: buildTheme(accentFrom(null)),
          routerConfig: router,
          builder: (_, c) => PopOutLayer(onExpand: (_) {}, child: c!),
        ),
      ),
    );
    await t.pump();
    unawaited(router.push('/watch/play', extra: a ?? args()));
    await _settle(t);
    return router;
  }

  // The window's keys show while the mouse is over it.
  Future<void> hover(WidgetTester t) async {
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: Offset.zero);
    addTearDown(g.removePointer);
    await g.moveTo(t.getCenter(find.byType(LiveSubtitles)));
    await _settle(t);
  }

  // The window's keys have no tooltips, so they are found by what they say to a screen reader.
  Future<void> press(WidgetTester t, String label) async {
    await t.tap(find.byWidgetPredicate((w) => w is PopOutKey && w.label == label));
    // The window waits a moment for a second click, which goes back to full size.
    await _settle(t);
  }

  testWidgets('the Pop out key carries the same playback into the small window and leaves full screen', (t) async {
    var full = false;
    final sets = <bool>[];
    const channel = MethodChannel('window_manager');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'isFullScreen') return full;
      if (c.method == 'setFullScreen') sets.add(full = (c.arguments as Map)['isFullScreen'] as bool);
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await boot(t);
    final d = decks.single..play(const Duration(minutes: 10), _len);
    await _settle(t);
    await simulateKeyDownEvent(LogicalKeyboardKey.keyF);
    await simulateKeyUpEvent(LogicalKeyboardKey.keyF);
    await _settle(t);
    expect(sets, [true]);

    await t.tap(find.byTooltip('Pop out (P)'));
    await _settle(t);
    expect(find.text('Start'), findsOneWidget, reason: 'the full player has gone');
    expect(find.byType(WatchControls), findsNothing);
    expect(popOut.active, isTrue);
    expect(popOut.busy, isFalse, reason: 'a film uses no live connection, so live previews may still play');
    expect(decks, hasLength(1));
    expect(d.opens, hasLength(1), reason: 'never reopened');
    expect(d.gone, isFalse);
    expect(d.playing, isTrue);
    expect(sets.last, isFalse, reason: 'popping out leaves full screen');
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.posMs, const Duration(minutes: 10).inMilliseconds);
    await popOut.close();
    await _settle(t);
  });

  testWidgets('P pops out too, and the window plays, pauses, seeks and mutes', (t) async {
    await boot(t);
    final d = decks.single..play(const Duration(minutes: 10), _len);
    await _settle(t);
    await simulateKeyDownEvent(LogicalKeyboardKey.keyP);
    await simulateKeyUpEvent(LogicalKeyboardKey.keyP);
    await _settle(t);
    expect(popOut.active, isTrue);
    expect(find.byType(WatchControls), findsNothing);

    await hover(t);
    expect(find.text('Northbound · S1 · E1'), findsOneWidget);
    expect(find.text('10:00 / 50:00'), findsOneWidget);
    await press(t, 'Pause');
    expect(d.toggles, 1);
    expect(d.playing, isFalse);
    await press(t, 'Play');
    expect(d.playing, isTrue);
    await press(t, 'Forward 10 seconds');
    expect(d.seeks.last, const Duration(minutes: 10, seconds: 10));
    await press(t, 'Back 10 seconds');
    expect(d.seeks.last, const Duration(minutes: 10));

    await press(t, 'Mute');
    expect(d.volume, 0);
    await press(t, 'Turn sound on');
    expect(d.volume, 100);
    expect(d.opens, hasLength(1));
    await press(t, 'Close');
    expect(d.gone, isTrue);
  });

  testWidgets('Back to full player returns to the same playback at the same place', (t) async {
    await boot(t);
    final d = decks.single..play(const Duration(minutes: 10), _len);
    await _settle(t);
    await d.setVolume(60);
    await t.tap(find.byTooltip('Pop out (P)'));
    await _settle(t);
    d.at(const Duration(minutes: 12));
    await hover(t);
    await press(t, 'Back to full player');
    expect(popOut.active, isFalse);
    expect(find.byType(WatchControls), findsOneWidget, reason: 'the full player is back');
    expect(decks, hasLength(1), reason: 'the same deck, not a new one');
    expect(d.opens, hasLength(1), reason: 'nothing reopened');
    expect(d.gone, isFalse);
    expect(d.volume, 60);
    expect(find.text('12:00 / 50:00'), findsOneWidget);
    expect(find.text('S1 · E1 · The Long Haul'), findsOneWidget);

    await t.tap(find.byTooltip('Back (Esc)'));
    await _settle(t);
    expect(d.gone, isTrue, reason: 'closing that player ends it as usual');
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.posMs, const Duration(minutes: 12).inMilliseconds);
  });

  testWidgets('the window keeps the place every 10 s, and Close stops it and keeps the place', (t) async {
    await boot(t);
    final d = decks.single..play(const Duration(minutes: 10), _len);
    await _settle(t);
    await t.tap(find.byTooltip('Pop out (P)'));
    await _settle(t);
    d.at(const Duration(minutes: 15));
    await t.pump(const Duration(seconds: 10));
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.posMs, const Duration(minutes: 15).inMilliseconds);

    d.at(const Duration(minutes: 20));
    await hover(t);
    await press(t, 'Close');
    expect(popOut.active, isFalse);
    expect(find.byType(LiveSubtitles), findsNothing, reason: 'the window has gone');
    expect(d.gone, isTrue);
    final w = store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!;
    expect(w.posMs, const Duration(minutes: 20).inMilliseconds);
    expect(w.label, 'S1 · E1');
    expect(w.pick?.bingeGroup, 'duck|1080p|FLUX');
  });

  testWidgets('at the end of an episode the window plays the next one on the same source', (t) async {
    await boot(t);
    final d = decks.single..play(const Duration(minutes: 48), _len);
    await _settle(t);
    await t.tap(find.byTooltip('Pop out (P)'));
    await _settle(t);
    d.at(const Duration(minutes: 49, seconds: 50));
    d.end();
    await _settle(t);
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.done, isTrue);
    expect(popOut.active, isTrue);
    expect(decks, hasLength(1), reason: 'the same window and deck go on');
    expect(d.opens.last, ('https://cdn.example.test/e2-a', null), reason: 'same binge group, from the start');

    d.play(const Duration(minutes: 1), _len);
    await hover(t);
    expect(find.text('Northbound · S1 · E2'), findsOneWidget);
    await press(t, 'Close');
    expect(store.watchProgress('series', 'tt9100001', videoId: 'tt9100001:1:2')!.posMs, const Duration(minutes: 1).inMilliseconds);
  });

  testWidgets('a film that ends in the window stops there and keeps the place', (t) async {
    final film = parseMeta(fakeMovieMeta)!;
    final s = _ep1();
    await boot(t, WatchPlayArgs(meta: film, videoId: film.id, stream: s.first, streams: s));
    final d = decks.single..play(const Duration(minutes: 10), _len);
    await _settle(t);
    await t.tap(find.byTooltip('Pop out (P)'));
    await _settle(t);
    d.at(const Duration(minutes: 49, seconds: 50));
    d.end();
    await _settle(t);
    expect(popOut.active, isFalse);
    expect(d.gone, isTrue);
    expect(store.watchProgress('movie', film.id)!.done, isTrue);
  });

  testWidgets('a new title replaces what the window is playing, keeping its place', (t) async {
    final router = await boot(t);
    final d = decks.single..play(const Duration(minutes: 10), _len);
    await _settle(t);
    await t.tap(find.byTooltip('Pop out (P)'));
    await _settle(t);
    d.at(const Duration(minutes: 11));
    unawaited(router.push('/watch/play', extra: args()));
    await _settle(t);
    expect(popOut.active, isFalse);
    expect(d.gone, isTrue);
    expect(decks, hasLength(2));
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.posMs, const Duration(minutes: 11).inMilliseconds);
  });
}
