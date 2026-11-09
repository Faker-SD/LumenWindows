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
import 'package:vesper/core/addons/skip_times.dart';
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_next.dart' show WatchChapter;
import 'package:vesper/core/addons/watch_playing.dart';
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/addons/watch_subtitles.dart' show showAudioPref, showSubtitlesPref;
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/player_prefs.dart';
import 'package:vesper/core/data/skip_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/watch/watch_play_args.dart';
import 'package:vesper/screens/watch/watch_player.dart';
import 'package:vesper/screens/watch/watch_player_controls.dart';
import 'package:vesper/screens/watch/watch_player_deck.dart';
import 'package:vesper/screens/watch/watch_routes.dart' show watchPlayRoute;
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fake_deck.dart';
import 'watch_fixtures.dart';

typedef K = LogicalKeyboardKey;

// The Movies & Shows player with a stand-in for the engine: nothing plays, so
// these cover the controls, keys, panels, saving the place and Up next. Real
// video needs libmpv and the owner's eyes.

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

// Two ways to watch episode 1, in two release groups.
List<WatchStream> _ep1() => parseStreams(
  {
    'streams': [
      {
        'name': '[TB⚡] Duck\n1080p',
        'description': 'Northbound.S01E01.1080p.WEB\n⚙️ FLUX',
        'url': 'https://cdn.example.test/e1-a',
        'behaviorHints': {'bingeGroup': 'duck|1080p|FLUX', 'filename': 'Northbound.S01E01.1080p.WEB.FLUX.mkv'},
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

const _subsManifest = {
  'id': 'test.vesper.subs',
  'version': '1.0.0',
  'name': 'Test Subs',
  'types': ['movie', 'series'],
  'idPrefixes': ['tt'],
  'catalogs': [],
  'resources': ['subtitles'],
};

const _len = Duration(minutes: 50);
Duration _pct(double f) => Duration(milliseconds: (_len.inMilliseconds * f).round());

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _key(WidgetTester t, K key, {bool shift = false}) async {
  if (shift) await simulateKeyDownEvent(K.shiftLeft);
  await simulateKeyDownEvent(key, physicalKey: key == K.goBack ? PhysicalKeyboardKey.escape : null);
  await simulateKeyUpEvent(key, physicalKey: key == K.goBack ? PhysicalKeyboardKey.escape : null);
  if (shift) await simulateKeyUpEvent(K.shiftLeft);
  await _settle(t);
}

double _controls(WidgetTester t) => t.widget<AnimatedOpacity>(find.ancestor(of: find.byType(WatchControls), matching: find.byType(AnimatedOpacity)).first).opacity;

void main() {
  late Store store;
  late Directory dir;
  final decks = <FakeDeck>[];
  var nextStreams = _ep2 as Map<String, Object?>;
  // The episode before, for Previous. None unless a test gives some.
  var prevStreams = <String, Object?>{'streams': <Object>[]};
  final asked = <String>[];
  // Holds the next episode's streams back until a test lets them through.
  Completer<void>? hold;
  // What the subtitles addon answers, when a test adds it.
  var subs = <Object>[];

  setUp(() {
    decks.clear();
    asked.clear();
    nextStreams = _ep2;
    prevStreams = {'streams': <Object>[]};
    hold = null;
    watchQuietEpisodes = 0;
    subs = [
      {'id': 'en-1', 'url': 'https://dl.example.test/en-1', 'lang': 'eng', 'label': 'Northbound.S01E01.720p.HDTV-OTHER'},
      {'id': 'en-2', 'url': 'https://dl.example.test/en-2', 'lang': 'eng', 'label': 'Northbound.S01E01.1080p.WEB.FLUX'},
      {'id': 'es-1', 'url': 'https://dl.example.test/es-1', 'lang': 'spa', 'label': 'Northbound.S01E01.WEB'},
    ];
    makeWatchDeck = (_) {
      final d = FakeDeck();
      decks.add(d);
      return d;
    };
    clearStreamCache();
    addonHttp = MockClient((r) async {
      final path = Uri.decodeComponent(r.url.path);
      if (path.endsWith('/manifest.json')) return _json(r.url.host.startsWith('subs') ? _subsManifest : fakeStreamManifest);
      asked.add(path);
      if (path.contains('/subtitles/')) return _json({'subtitles': subs});
      if (path.contains('/stream/series/tt9100001:1:1')) return _json(prevStreams);
      if (path.contains('/stream/series/tt9100001:1:2')) {
        await hold?.future;
        return _json(nextStreams);
      }
      return _json({'streams': []});
    });
  });
  tearDown(() {
    makeWatchDeck = EngineDeck.new;
    addonHttp = null;
  });

  final show = parseMeta(fakeShowMeta)!;
  WatchPlayArgs args({Duration? from = const Duration(minutes: 5)}) {
    final s = _ep1();
    return WatchPlayArgs(meta: show, videoId: 'tt9100001:1:1', stream: s.first, label: 'S1 · E1', episodeTitle: 'The Long Haul', streams: s, from: from);
  }

  Future<GoRouter> boot(WidgetTester t, WatchPlayArgs a, {bool tv = false, bool withSubs = false, Map<String, String> prefs = const {}}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwp');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://streams.example.test/k/manifest.json');
      if (withSubs) await s.addAddon('https://subs.example.test/manifest.json');
      for (final e in prefs.entries) {
        e.key.startsWith('watch.') ? s.setWatchPref(e.key, e.value) : s.setPref(e.key, e.value);
      }
      return s;
    }))!;
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/start',
      routes: [
        GoRoute(
          path: '/start',
          builder: (_, _) => const Scaffold(body: Center(child: Text('Start'))),
        ),
        GoRoute(
          path: '/watch',
          builder: (_, _) => const Scaffold(body: Text('Movies home')),
        ),
        GoRoute(
          path: '/watch/streams/:type/:id',
          builder: (_, s) => Scaffold(body: Text('Streams ${s.pathParameters['type']} ${s.pathParameters['id']} ${s.uri.queryParameters['video']}')),
        ),
        GoRoute(
          path: '/watch/go/:type/:id',
          builder: (_, s) => Scaffold(body: Text('Go ${s.pathParameters['type']} ${s.pathParameters['id']} ${s.uri.queryParameters['video']}')),
        ),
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
    await t.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp.router(
          theme: buildTheme(accentFrom(null)),
          routerConfig: router,
          builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null,
        ),
      ),
    );
    await t.pump();
    unawaited(router.push('/watch/play', extra: a));
    await _settle(t);
    return router;
  }

  testWidgets('opens at the resume point in one open, with a quiet start, and never shows the link', (t) async {
    await boot(t, args());
    final d = decks.single;
    expect(d.opens, [('https://cdn.example.test/e1-a', const Duration(minutes: 5))]);
    expect(d.seeks, isEmpty, reason: 'one open, no seek after');
    expect(find.text('Starting'), findsOneWidget);
    expect(find.text('Northbound'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    d.play(const Duration(minutes: 5), _len);
    await _settle(t);
    expect(find.text('Starting'), findsNothing);
    for (final words in ['Northbound', 'S1 · E1 · The Long Haul', '1080p · Test Streams', '5:00 / 50:00']) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(find.textContaining('Ends at'), findsOneWidget);
    expect(find.textContaining('cdn.example.test'), findsNothing);
  });

  testWidgets('on a PC the controls hide after the setting, 2.3 s at first, and a mouse move brings them back', (t) async {
    await boot(t, args());
    decks.single.play(const Duration(minutes: 5), _len);
    await _settle(t);
    expect(_controls(t), 1);
    await t.pump(const Duration(milliseconds: 2600));
    await _settle(t);
    expect(_controls(t), 0);

    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: const Offset(900, 500));
    addTearDown(g.removePointer);
    await g.moveTo(const Offset(920, 520));
    await _settle(t);
    expect(_controls(t), 1);
  });

  testWidgets('PC keys: pause, seek, volume, mute and full screen; Esc closes a panel, then full screen, then the player', (t) async {
    await boot(t, args());
    final d = decks.single..play(const Duration(minutes: 10), _len);
    await _settle(t);

    await _key(t, K.space);
    expect(d.toggles, 1);
    await _key(t, K.keyK);
    expect(d.toggles, 2);

    await _key(t, K.arrowRight);
    expect(d.seeks.last, const Duration(minutes: 10, seconds: 10));
    await _key(t, K.arrowLeft, shift: true);
    expect(d.seeks.last, const Duration(minutes: 10, seconds: 9));

    await _key(t, K.arrowDown);
    expect(d.volume, 95);
    await _key(t, K.keyM);
    expect(d.volume, 0);
    await _key(t, K.keyM);
    expect(d.volume, 95);

    // The mouse on its way to Sources brings the controls back up.
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: const Offset(900, 500));
    addTearDown(g.removePointer);
    await g.moveTo(const Offset(920, 520));
    await _settle(t);
    await t.tap(find.byTooltip('Sources'));
    await _settle(t);
    expect(find.text('Sources'), findsOneWidget, reason: 'the panel is open');
    await _key(t, K.keyF);
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
    await _key(t, K.escape);
    expect(find.text('Sources'), findsNothing, reason: 'Esc closed the panel first');
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
    await _key(t, K.escape);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget, reason: 'then left full screen');
    expect(find.text('Start'), findsNothing);
    await _key(t, K.escape);
    expect(find.text('Start'), findsOneWidget, reason: 'then closed the player');
    expect(d.gone, isTrue);
  });

  testWidgets('keeps the place every 10 s while playing, on pause and on close', (t) async {
    await boot(t, args());
    final d = decks.single..play(const Duration(minutes: 2), _len);
    await _settle(t);
    expect(store.watchProgress('series', 'tt9100001', videoId: 'tt9100001:1:1'), isNull);
    await t.pump(const Duration(seconds: 10));
    expect(store.watchProgress('series', 'tt9100001', videoId: 'tt9100001:1:1')!.posMs, const Duration(minutes: 2).inMilliseconds);

    d.at(const Duration(minutes: 3));
    await _key(t, K.space);
    expect(store.watchProgress('series', 'tt9100001', videoId: 'tt9100001:1:1')!.posMs, const Duration(minutes: 3).inMilliseconds, reason: 'saved on pause');

    d.at(const Duration(minutes: 4));
    await _key(t, K.escape);
    final w = store.watchProgress('series', 'tt9100001', videoId: 'tt9100001:1:1')!;
    expect(w.posMs, const Duration(minutes: 4).inMilliseconds, reason: 'saved on close');
    expect(w.lenMs, _len.inMilliseconds);
    expect(w.label, 'S1 · E1');
    expect(w.pick?.bingeGroup, 'duck|1080p|FLUX');
  });

  testWidgets('Sources switches stream and keeps the place', (t) async {
    await boot(t, args());
    final d = decks.single..play(const Duration(minutes: 12), _len);
    await _settle(t);
    await t.tap(find.byTooltip('Sources'));
    await _settle(t);
    expect(find.text('Playing'), findsOneWidget);
    await t.tap(find.text('Northbound.S01E01.720p.WEB'));
    await _settle(t);
    expect(d.opens.last, ('https://cdn.example.test/e1-b', const Duration(minutes: 12)));
    expect(find.text('Sources'), findsNothing, reason: 'the panel closed');
    d.play(const Duration(minutes: 12), _len);
    await _settle(t);
    expect(find.text('720p · Test Streams'), findsOneWidget);
  });

  testWidgets('a stream that fails hands over to the next ranked one once, then says so plainly', (t) async {
    await boot(t, args());
    final d = decks.single;
    d.fail();
    await _settle(t);
    expect(d.opens.last, ('https://cdn.example.test/e1-b', const Duration(minutes: 5)), reason: 'the next stream, from the resume point');
    expect(find.text(watchTryingNext), findsOneWidget);
    expect(find.text(watchStreamFailedTitle), findsNothing);

    d.fail();
    await _settle(t);
    expect(d.opens, hasLength(2), reason: 'only once');
    expect(find.text(watchStreamFailedTitle), findsOneWidget);
    expect(find.text(watchStreamFailedText), findsOneWidget);
    await t.tap(find.text('Try another stream'));
    await _settle(t);
    expect(find.text('Sources'), findsOneWidget);
  });

  testWidgets('Up next finds the stream at 80%, shows 30 s before the end, and plays the same source', (t) async {
    await boot(t, args());
    final d = decks.single..play(const Duration(minutes: 30), _len);
    await t.pump(const Duration(seconds: 2));
    expect(asked.where((a) => a.contains('/stream/')), isEmpty, reason: 'nothing asked before 80%');

    d.at(_pct(0.81));
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(asked.where((a) => a.contains('/stream/series/tt9100001:1:2')), hasLength(1));
    expect(find.text('UP NEXT'), findsNothing);

    d.at(_pct(0.995));
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('UP NEXT'), findsOneWidget);
    expect(find.text('S1 · E2 · White Miles'), findsOneWidget);
    expect(find.textContaining('Same source, starts in'), findsOneWidget);

    await d.setVolume(40);
    await t.tap(find.text('Play'));
    await _settle(t);
    expect(decks, hasLength(2));
    expect(decks.last.opens.single, ('https://cdn.example.test/e2-a', null), reason: 'same binge group, from the start');
    expect(decks.last.volume, 40, reason: 'the next episode keeps the volume that was set');
    expect(d.gone, isTrue);
    expect(store.watchProgress('series', 'tt9100001', videoId: 'tt9100001:1:1')!.done, isTrue);
    decks.last.play(Duration.zero, _len);
    await _settle(t);
    expect(find.text('S1 · E2 · White Miles'), findsOneWidget);
  });

  testWidgets('Cancel keeps Up next away', (t) async {
    await boot(t, args());
    final d = decks.single..play(_pct(0.995), _len);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    await t.tap(find.text('Cancel'));
    await _settle(t);
    expect(find.text('UP NEXT'), findsNothing);
    await t.pump(const Duration(seconds: 2));
    expect(find.text('UP NEXT'), findsNothing);
    d.end();
    await _settle(t);
    expect(decks, hasLength(1), reason: 'the end does not play on after Cancel');
  });

  for (final how in ['Cancel', 'Back']) {
    testWidgets('$how while Up next waits for the next streams stops it', (t) async {
      hold = Completer();
      await boot(t, args());
      final d = decks.single..play(_pct(0.995), _len);
      await t.pump(const Duration(seconds: 1));
      await _settle(t);
      expect(find.text('UP NEXT'), findsOneWidget);
      d.end();
      await _settle(t);
      expect(decks, hasLength(1), reason: 'still waiting for the streams');
      if (how == 'Cancel') {
        await t.tap(find.text('Cancel'));
      } else {
        await simulateKeyDownEvent(K.escape);
        await simulateKeyUpEvent(K.escape);
      }
      // The streams arrive while the player is still on its way out.
      await t.pump(const Duration(milliseconds: 16));
      hold!.complete();
      await _settle(t);
      await t.pump(const Duration(seconds: 2));
      expect(decks, hasLength(1), reason: 'the next episode never starts');
      expect(find.text('Streams series tt9100001 tt9100001:1:2'), findsNothing);
      if (how == 'Back') expect(find.text('Start'), findsOneWidget);
    });
  }

  testWidgets('full screen carries over to the next episode, and closing the player leaves it', (t) async {
    var full = false;
    final sets = <bool>[];
    const channel = MethodChannel('window_manager');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'isFullScreen') return full;
      if (c.method == 'setFullScreen') sets.add(full = (c.arguments as Map)['isFullScreen'] as bool);
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await boot(t, args());
    final d = decks.single..play(_pct(0.995), _len);
    await _settle(t);
    await _key(t, K.keyF);
    expect(sets, [true]);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    await t.tap(find.text('Play'));
    await _settle(t);
    await t.pump(const Duration(milliseconds: 600));
    expect(d.gone, isTrue);
    expect(decks, hasLength(2));
    expect(sets, [true], reason: 'the old player does not drop full screen on the way out');
    expect(full, isTrue);
    decks.last.play(Duration.zero, _len);
    await _settle(t);
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
    await t.tap(find.byTooltip('Back (Esc)'));
    await _settle(t);
    expect(find.text('Start'), findsOneWidget);
    expect(sets.last, isFalse, reason: 'closing the player leaves full screen');
  });

  testWidgets('with no ready stream for the next episode, its streams page opens at the end', (t) async {
    nextStreams = {'streams': <Object>[]};
    await boot(t, args());
    final d = decks.single..play(_pct(0.995), _len);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('Pick a stream when it ends'), findsOneWidget);
    d.end();
    await _settle(t);
    expect(find.text('Streams series tt9100001 tt9100001:1:2'), findsOneWidget);
  });

  testWidgets('Episodes lists the seasons, and picking one plays its best stream', (t) async {
    await boot(t, args());
    decks.single.play(const Duration(minutes: 5), _len);
    await _settle(t);
    await t.tap(find.byTooltip('Episodes'));
    await _settle(t);
    expect(find.text('Season 2'), findsOneWidget);
    expect(find.text('E1 · The Long Haul'), findsOneWidget);
    await t.tap(find.text('E2 · White Miles'));
    await _settle(t);
    expect(find.text('Go series tt9100001 tt9100001:1:2'), findsOneWidget);
  });

  testWidgets('Episodes marks what was watched, and how far into one started', (t) async {
    await boot(t, args());
    final meta = args().meta;
    store
      ..saveWatchProgress(meta: meta, videoId: 'tt9100001:1:2', posMs: _len.inMilliseconds, lenMs: _len.inMilliseconds)
      ..saveWatchProgress(meta: meta, videoId: 'tt9100001:1:1', posMs: _len.inMilliseconds ~/ 2, lenMs: _len.inMilliseconds);
    decks.single.play(const Duration(minutes: 5), _len);
    await _settle(t);
    await t.tap(find.byTooltip('Episodes'));
    await _settle(t);
    expect(find.byKey(const ValueKey('watch panel watched tt9100001:1:2')), findsOneWidget);
    expect(find.byKey(const ValueKey('watch panel bar tt9100001:1:1')), findsOneWidget);
    expect(find.byKey(const ValueKey('watch panel watched tt9100001:1:1')), findsNothing);
  });

  testWidgets('moving on in the end credits marks the episode watched', (t) async {
    await boot(t, args());
    final d = decks.single..chapters = const [WatchChapter('Part one', Duration.zero), WatchChapter('End Credits', Duration(minutes: 40))];
    d.play(const Duration(minutes: 41), _len);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    await t.tap(find.byTooltip('Next episode (Shift+N)'));
    await _settle(t);
    expect(store.watchedVideos('series', 'tt9100001'), contains('tt9100001:1:1'));
  });

  testWidgets('a film has no next or episodes keys', (t) async {
    final film = parseMeta(fakeMovieMeta)!;
    final s = _ep1();
    await boot(t, WatchPlayArgs(meta: film, videoId: film.id, stream: s.first, streams: s));
    decks.single.play(const Duration(minutes: 5), _len);
    await _settle(t);
    expect(find.byTooltip('Episodes'), findsNothing);
    expect(find.byTooltip('Next episode (Shift+N)'), findsNothing);
    expect(find.byTooltip('Sources'), findsOneWidget);
  });

  testWidgets('Subtitles and Audio list the stream\'s own tracks', (t) async {
    await boot(t, args());
    final d = decks.single..play(const Duration(minutes: 5), _len);
    d
      ..subtitles = const [WTrack('2', 'English · eng', lang: 'eng'), WTrack('3', 'French · fre', lang: 'fre')]
      ..audio = const [WTrack('1', 'English · 5.1')]
      ..audioId = '1';
    await _settle(t);
    await _key(t, K.keyC);
    expect(find.text('Off'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('subtitle lang French')));
    await _settle(t);
    expect(d.pickedSubtitle, 'none yet', reason: 'a language only shows its choices');
    await t.tap(find.byKey(const ValueKey('subtitle pick 3')));
    await _settle(t);
    expect(d.pickedSubtitle, '3');
    expect(find.text('Off'), findsNothing, reason: 'the panel closed');

    await t.tap(find.byTooltip('Audio'));
    await _settle(t);
    expect(find.text('English · 5.1'), findsOneWidget);
  });

  testWidgets('on a remote: Left and Right seek while hidden, faster when held; Up shows the controls; Back hides them, then leaves', (t) async {
    await boot(t, args(), tv: true);
    final d = decks.single..play(const Duration(minutes: 10), _len);
    await _settle(t);
    expect(_controls(t), 0, reason: 'a TV starts with the picture alone');

    await _key(t, K.arrowLeft);
    expect(d.seeks.last, const Duration(minutes: 9, seconds: 50));

    await simulateKeyDownEvent(K.arrowRight);
    for (var i = 0; i < 8; i++) {
      await simulateKeyRepeatEvent(K.arrowRight);
    }
    await simulateKeyUpEvent(K.arrowRight);
    await _settle(t);
    final n = d.seeks.length;
    expect(d.seeks[n - 1] - d.seeks[n - 2], const Duration(seconds: 20), reason: 'held, it speeds up');
    expect(_controls(t), 0);

    await _key(t, K.arrowUp);
    expect(_controls(t), 1);
    await _key(t, K.goBack);
    expect(_controls(t), 0);
    expect(find.text('Start'), findsNothing);
    await _key(t, K.goBack);
    expect(find.text('Start'), findsOneWidget);
  });

  group('what is playing', () {
    WatchStream one(String desc) => parseStreams(
      {
        'streams': [
          {'name': 'Duck', 'description': desc, 'url': 'https://cdn.example.test/x'},
        ],
      },
      addonId: 1,
      addonName: 'Duck',
    ).single;

    test('reads the picture and sound from the description, and the track when it says more', () {
      expect(playingLine(one('Northbound.S01E01.2160p.WEB.HDR.DDP5.1-FLUX')), '4K · HDR · DD+ 5.1');
      expect(playingLine(one('Film.2025.2160p.BluRay.DV.TrueHD.7.1.Atmos')), '4K · Dolby Vision · TrueHD 7.1 Atmos');
      expect(playingLine(one('Film.1080p.WEB.x264'), audioCodec: 'eac3', audioChannels: 6, audioLang: 'eng'), '1080p · DD+ 5.1 · English');
      expect(playingLine(one('Film.S01E05.1080p.WEB 2.0 GB')), '1080p', reason: 'no sound layout read from E05.1080p or a size');
    });
  });

  test('chapter names offer a skip, but a chapter called The End never does', () {
    const len = Duration(minutes: 50);
    const cs = [
      WatchChapter('Recap', Duration.zero),
      WatchChapter('Opening Credits', Duration(minutes: 1)),
      WatchChapter('Episode', Duration(minutes: 2)),
      WatchChapter('The End', Duration(minutes: 45)),
      WatchChapter('Credits', Duration(minutes: 47)),
    ];
    expect(skipAt(cs, const Duration(seconds: 5), len), const SkipSpot(SkipKind.recap, Duration.zero, Duration(minutes: 1)));
    expect(skipAt(cs, const Duration(seconds: 70), len)!.label, 'Skip intro');
    expect(skipAt(cs, const Duration(minutes: 10), len), isNull);
    expect(skipAt(cs, const Duration(minutes: 46), len), isNull);
    expect(skipAt(cs, const Duration(minutes: 48), len), const SkipSpot(SkipKind.credits, Duration(minutes: 47), len));
  });

  testWidgets('turns on the preferred audio and subtitle languages when the stream starts', (t) async {
    await boot(t, args(), prefs: {audioLanguagePref: 'fr', subtitleAutoPref: '1', subtitleLanguagePref: 'es'});
    final d = decks.single
      ..audio = const [WTrack('1', 'English', lang: 'eng'), WTrack('2', 'French', lang: 'fre')]
      ..audioId = '1'
      ..subtitles = const [WTrack('3', 'English', lang: 'eng'), WTrack('4', 'Spanish', lang: 'spa')];
    d.play(const Duration(minutes: 5), _len);
    await _settle(t);
    expect(d.pickedAudio, '2');
    expect(d.pickedSubtitle, '4');
  });

  testWidgets('a track picked in the player is remembered for the whole show', (t) async {
    await boot(t, args(), prefs: {showSubtitlesPref('tt9100001'): 'eng'});
    final d = decks.single
      ..audio = const [WTrack('1', 'English', lang: 'eng'), WTrack('2', 'French', lang: 'fre')]
      ..audioId = '1'
      ..subtitles = const [WTrack('3', 'English', lang: 'eng')];
    d.play(const Duration(minutes: 5), _len);
    await _settle(t);
    expect(d.pickedSubtitle, '3', reason: "the show's own choice, though subtitles are otherwise off");

    await t.tap(find.byTooltip('Audio'));
    await _settle(t);
    await t.tap(find.text('French'));
    await _settle(t);
    expect(d.pickedAudio, '2');
    expect(store.watchPref(showAudioPref('tt9100001')), 'fre');

    await _key(t, K.keyC);
    await t.tap(find.text('Off'));
    await _settle(t);
    expect(d.pickedSubtitle, isNull);
    expect(store.watchPref(showSubtitlesPref('tt9100001')), 'off');
  });

  testWidgets('addon subtitles are asked as the stream opens, listed by language under its own, best match first, and load when picked', (t) async {
    subs = [
      ...subs,
      {'id': 'fr-1', 'url': 'https://dl.example.test/fr-1', 'lang': 'fre', 'label': 'Northbound.S01E01.720p.WEB'},
    ];
    await boot(t, args(), withSubs: true, prefs: {subtitleLanguagePref: 'en'});
    expect(asked.where((a) => a.endsWith('/subtitles/series/tt9100001:1:1/filename=Northbound.S01E01.1080p.WEB.FLUX.mkv.json')), hasLength(1));
    final d = decks.single..subtitles = const [WTrack('3', 'French', lang: 'fre')];
    d.play(const Duration(minutes: 5), _len);
    await _settle(t);
    expect(d.added, isEmpty, reason: 'subtitles are not set to come on');

    await _key(t, K.keyC);
    double y(Finder f) => t.getTopLeft(f).dy;
    Finder lang(String name) => find.byKey(ValueKey('subtitle lang $name'));
    Finder pick(String key) => find.byKey(ValueKey('subtitle pick $key'));
    // Your language first, then A to Z, each with how many it has.
    expect(y(lang('English')), lessThan(y(lang('French'))));
    expect(y(lang('French')), lessThan(y(lang('Spanish'))));
    expect(find.descendant(of: lang('English'), matching: find.text('Your language')), findsOneWidget);
    expect(find.descendant(of: lang('English'), matching: find.text('2')), findsOneWidget);
    expect(find.descendant(of: lang('French'), matching: find.text('2')), findsOneWidget, reason: "the stream's own and an addon's");
    expect(find.descendant(of: lang('Spanish'), matching: find.text('1')), findsOneWidget);

    // It opens on your language, with only its choices.
    expect(find.text('From addons'), findsOneWidget);
    expect(find.text('In the video'), findsNothing, reason: 'the stream has no English of its own');
    expect(pick('3'), findsNothing);
    expect(y(pick('addon:2:en-2')), lessThan(y(pick('addon:2:en-1'))), reason: 'the closest to the release first');
    expect(find.descendant(of: pick('addon:2:en-2'), matching: find.text('Test Subs · matches this file')), findsOneWidget);
    expect(find.descendant(of: pick('addon:2:en-1'), matching: find.text('Test Subs')), findsOneWidget);

    await t.tap(lang('French'));
    await _settle(t);
    expect(y(find.text('In the video')), lessThan(y(find.text('From addons'))), reason: "the stream's own come first");
    expect(y(pick('3')), lessThan(y(pick('addon:2:fr-1'))));
    expect(pick('addon:2:en-2'), findsNothing);

    await t.tap(lang('English'));
    await _settle(t);
    await t.tap(find.text('Northbound.S01E01.1080p.WEB.FLUX'));
    await _settle(t);
    expect(d.added.single, ('addon:2:en-2', 'https://dl.example.test/en-2', 'eng'));
    expect(store.watchPref(showSubtitlesPref('tt9100001')), 'eng');
    expect(find.textContaining('dl.example.test'), findsNothing);
  });

  testWidgets("with subtitles set to come on and none of the stream's own in the language, the best addon one loads", (t) async {
    await boot(t, args(), withSubs: true, prefs: {subtitleAutoPref: '1', subtitleLanguagePref: 'en'});
    final d = decks.single..subtitles = const [WTrack('3', 'French', lang: 'fre')];
    d.play(const Duration(minutes: 5), _len);
    await _settle(t);
    expect(d.added.single.$1, 'addon:2:en-2');
    expect(d.pickedSubtitle, 'none yet', reason: "the stream's French track stays off");
  });

  group('the Subtitles panel', () {
    Finder lang(String name) => find.byKey(ValueKey('subtitle lang $name'));
    Finder pick(String key) => find.byKey(ValueKey('subtitle pick $key'));
    Finder under(String key, String words) => find.descendant(of: pick(key), matching: find.text(words));
    double y(WidgetTester t, Finder f) => t.getTopLeft(f).dy;

    // Three English tracks, the second on, and one in each of seven more languages.
    const many = [
      WTrack('1', 'English SDH · eng', lang: 'eng', title: 'English SDH'),
      WTrack('2', 'Forced · eng', lang: 'eng', title: 'Forced'),
      WTrack('3', 'eng', lang: 'eng', codec: 'hdmv_pgs_subtitle'),
      WTrack('4', 'Full · fre', lang: 'fre', title: 'Full'),
      WTrack('5', 'ger', lang: 'ger'),
      WTrack('6', 'ita', lang: 'ita'),
      WTrack('7', 'spa', lang: 'spa'),
      WTrack('8', 'por', lang: 'por'),
      WTrack('9', 'dut', lang: 'dut'),
      WTrack('10', 'Commentary · swe', lang: 'swe', title: 'Commentary'),
      WTrack('11', 'Track 11'),
    ];

    testWidgets('lists your language, then the one on, then A to Z, and words what each track is', (t) async {
      await boot(t, args(), prefs: {subtitleLanguagePref: 'fr'});
      final d = decks.single
        ..subtitles = many
        ..subtitleId = '2';
      d.play(const Duration(minutes: 5), _len);
      await _settle(t);
      await _key(t, K.keyC);

      final order = ['French', 'English', 'Dutch', 'German', 'Italian', 'Portuguese', 'Spanish', 'Swedish', 'Unknown language'];
      for (var i = 1; i < order.length; i++) {
        expect(y(t, lang(order[i - 1])), lessThan(y(t, lang(order[i]))), reason: '${order[i - 1]} before ${order[i]}');
      }
      expect(find.descendant(of: lang('French'), matching: find.text('Your language')), findsOneWidget);
      expect(find.descendant(of: lang('English'), matching: find.text('3')), findsOneWidget);

      // It opens on the language of the one on, and that one has the check.
      expect(under('1', 'For the hard of hearing'), findsOneWidget);
      expect(under('2', 'Only foreign speech'), findsOneWidget);
      expect(under('3', 'Pictures, PGS'), findsOneWidget);
      expect(find.descendant(of: pick('2'), matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
      expect(find.descendant(of: pick('1'), matching: find.byIcon(Icons.check_rounded)), findsNothing);
      expect(pick('4'), findsNothing, reason: 'only the chosen language');

      await t.tap(lang('French'));
      await _settle(t);
      expect(under('4', 'Full'), findsOneWidget);
      await t.tap(lang('Swedish'));
      await _settle(t);
      expect(under('10', 'Commentary'), findsOneWidget);
      await t.tap(lang('Unknown language'));
      await _settle(t);
      expect(find.descendant(of: pick('11'), matching: find.text('Track 11')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('subtitle off')));
      await _settle(t);
      expect(d.pickedSubtitle, isNull, reason: 'Off turns them off');
    });

    testWidgets('with more than six languages a box finds one by name', (t) async {
      await boot(t, args(), prefs: {subtitleLanguagePref: 'en'});
      final d = decks.single..subtitles = many;
      d.play(const Duration(minutes: 5), _len);
      await _settle(t);
      await _key(t, K.keyC);
      expect(find.text('Find a language'), findsOneWidget);

      await t.enterText(find.byKey(const ValueKey('subtitle find')), 'germ');
      await _settle(t);
      expect(lang('German'), findsOneWidget);
      expect(lang('English'), findsNothing);
      expect(lang('Dutch'), findsNothing);
      expect(find.byKey(const ValueKey('subtitle off')), findsOneWidget, reason: 'Off always stays');
      await t.tap(lang('German'));
      await _settle(t);
      await t.tap(pick('5'));
      await _settle(t);
      expect(d.pickedSubtitle, '5');
    });

    testWidgets('a few languages get no box', (t) async {
      await boot(t, args());
      final d = decks.single..subtitles = const [WTrack('1', 'eng', lang: 'eng'), WTrack('2', 'fre', lang: 'fre')];
      d.play(const Duration(minutes: 5), _len);
      await _settle(t);
      await _key(t, K.keyC);
      expect(find.text('Find a language'), findsNothing);
    });

    testWidgets('on a remote it lands on the one on, Left and Right go across, and the choices follow the language', (t) async {
      await boot(t, args(), tv: true, prefs: {subtitleLanguagePref: 'en'});
      final d = decks.single
        ..subtitles = const [WTrack('1', 'English SDH · eng', lang: 'eng', title: 'English SDH'), WTrack('2', 'Forced · eng', lang: 'eng', title: 'Forced'), WTrack('4', 'fre', lang: 'fre')]
        ..subtitleId = '2';
      d.play(const Duration(minutes: 5), _len);
      await _settle(t);
      await _key(t, K.closedCaptionToggle);
      String? focused() {
        String? k;
        FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
          final key = e.widget.key;
          if (key is ValueKey<String> && key.value.startsWith('subtitle ')) {
            k = key.value;
            return false;
          }
          return true;
        });
        return k;
      }

      expect(find.text('Find a language'), findsNothing);
      expect(focused(), 'subtitle pick 2');
      await _key(t, K.arrowLeft);
      expect(focused(), 'subtitle lang English');
      await _key(t, K.arrowDown);
      expect(focused(), 'subtitle lang French');
      expect(pick('4'), findsOneWidget, reason: 'the choices follow the language');
      expect(pick('2'), findsNothing);
      await _key(t, K.arrowRight);
      expect(focused(), 'subtitle pick 4');
      await _key(t, K.enter);
      expect(d.pickedSubtitle, '4');
    });
  });

  testWidgets('a chapter named Intro shows Skip intro, and Enter skips to its end', (t) async {
    await boot(t, args());
    final d = decks.single..chapters = const [WatchChapter('Intro', Duration.zero), WatchChapter('Part one', Duration(seconds: 90))];
    d.play(const Duration(seconds: 3), _len);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('Skip intro'), findsOneWidget);
    await _key(t, K.enter);
    expect(d.seeks.last, const Duration(seconds: 90));
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('Skip intro'), findsNothing);
  });

  testWidgets('on a remote, OK skips the recap', (t) async {
    await boot(t, args(), tv: true);
    final d = decks.single..chapters = const [WatchChapter('Previously on', Duration.zero), WatchChapter('Part one', Duration(seconds: 60))];
    d.play(const Duration(seconds: 2), _len);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('Skip recap'), findsOneWidget);
    await _key(t, K.select);
    expect(d.seeks.last, const Duration(seconds: 60));
  });

  testWidgets('with no chapters, Skip intro comes from the skip-times list, and Enter skips to its end', (t) async {
    final skipAsks = <Uri>[];
    skipTimesOn = true;
    skipTimesHttp = MockClient((r) async {
      skipAsks.add(r.url);
      return _json({
        'imdb_id': 'tt9100001',
        'season': 1,
        'episode': 1,
        'intro': {'start_sec': 20, 'end_sec': 75},
        'recap': null,
        'outro': null,
        'no_recap': true,
      });
    });
    addTearDown(() {
      skipTimesOn = false;
      skipTimesHttp = null;
      clearSkipTimes();
    });
    await boot(t, args());
    expect(skipAsks.single.host, 'api.introdb.app');
    expect(skipAsks.single.queryParameters, {'imdb_id': 'tt9100001', 'season': '1', 'episode': '1'}, reason: 'the episode and nothing else');
    final d = decks.single..play(const Duration(seconds: 22), _len);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('Skip intro'), findsOneWidget);
    await _key(t, K.enter);
    expect(d.seeks.last, const Duration(seconds: 75));
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('Skip intro'), findsNothing);
  });

  testWidgets('jumping 50 s forward early in an episode is learned as the show\'s intro', (t) async {
    final router = await boot(t, args());
    final d = decks.single..play(const Duration(seconds: 30), _len);
    await _settle(t);
    for (var i = 0; i < 5; i++) {
      await _key(t, K.arrowRight);
    }
    expect(d.seeks.last, const Duration(seconds: 80));
    router.pop();
    await _settle(t);
    expect(store.learnedIntro(show.id), const SkipSpot(SkipKind.intro, Duration(seconds: 30), Duration(seconds: 80)));
  });

  testWidgets('a learned intro shows Skip intro on a later episode with no chapters, and Enter skips it', (t) async {
    final router = await boot(t, args(), prefs: {learnedIntroPref(show.id): '{"from":30000,"to":80000}'});
    final d = decks.single..play(const Duration(seconds: 29), _len);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('Skip intro'), findsOneWidget, reason: 'from two seconds before the learned start');
    await _key(t, K.enter);
    expect(d.seeks.last, const Duration(seconds: 80));
    router.pop();
    await _settle(t);
    expect(store.learnedIntro(show.id), const SkipSpot(SkipKind.intro, Duration(seconds: 30), Duration(seconds: 80)), reason: 'pressing Skip is not learning');
  });

  testWidgets('after three episodes with no key or click, it asks before the next, and Continue goes on', (t) async {
    watchQuietEpisodes = 2;
    await boot(t, args());
    final d = decks.single..play(_pct(0.995), _len);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    d.end();
    await _settle(t);
    expect(find.text('Still watching?'), findsOneWidget);
    expect(decks, hasLength(1), reason: 'the next episode waits');
    await t.tap(find.text('Continue'));
    await _settle(t);
    expect(decks, hasLength(2));
    expect(decks.last.opens.single.$1, 'https://cdn.example.test/e2-a');
    expect(watchQuietEpisodes, 0);
  });

  testWidgets('Stop on Still watching leaves the player', (t) async {
    watchQuietEpisodes = 2;
    await boot(t, args());
    final d = decks.single..play(_pct(0.995), _len);
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    d.end();
    await _settle(t);
    await t.tap(find.text('Stop'));
    await _settle(t);
    expect(find.text('Start'), findsOneWidget);
    expect(decks, hasLength(1));
  });

  testWidgets('a key press during an episode starts the count again', (t) async {
    watchQuietEpisodes = 2;
    await boot(t, args());
    final d = decks.single..play(_pct(0.995), _len);
    await t.pump(const Duration(seconds: 1));
    await _key(t, K.arrowUp);
    d.end();
    await _settle(t);
    expect(find.text('Still watching?'), findsNothing);
    expect(decks, hasLength(2));
    expect(watchQuietEpisodes, 0);
  });

  testWidgets("paused 5 s with the controls away, it shows what you're watching; a mouse move puts it away", (t) async {
    await boot(t, args());
    final d = decks.single..play(const Duration(minutes: 5), _len);
    await _settle(t);
    await d.togglePlay();
    await t.pump(const Duration(seconds: 3));
    expect(find.text("You're watching"), findsNothing);
    await t.pump(const Duration(seconds: 3));
    await _settle(t);
    expect(find.text("You're watching"), findsOneWidget);
    expect(find.text('2026'), findsOneWidget);
    expect(find.text('Two brothers drive a failing freight line across the far north.'), findsOneWidget);
    expect(_controls(t), 0);

    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: const Offset(900, 500));
    addTearDown(g.removePointer);
    await g.moveTo(const Offset(920, 520));
    await _settle(t);
    expect(find.text("You're watching"), findsNothing);
    expect(_controls(t), 1);
  });

  testWidgets('More holds speed, picture shape, subtitle delay, sound delay, night mode and stats', (t) async {
    await boot(t, args());
    final d = decks.single..play(const Duration(minutes: 5), _len);
    await _settle(t);
    await t.tap(find.byTooltip('More (O)'));
    await _settle(t);
    await t.tap(find.text('1.5×'));
    await _settle(t);
    expect(d.speed, 1.5);
    await t.tap(find.text('Crop'));
    await _settle(t);
    expect(d.fit, BoxFit.cover);
    await t.tap(find.byTooltip('Subtitles later'));
    await _settle(t);
    await t.tap(find.byTooltip('Subtitles later'));
    await _settle(t);
    expect(d.subDelay, const Duration(milliseconds: 200));
    expect(find.text('+0.2 s'), findsOneWidget);
    await t.tap(find.byTooltip('Sound earlier'));
    await _settle(t);
    expect(d.audioDelay, const Duration(milliseconds: -50));
    expect(find.text('-0.05 s'), findsOneWidget);
    await t.tap(find.text('Night mode'));
    await _settle(t);
    expect(d.night, isTrue);
    await t.tap(find.text('Show stream stats'));
    await _settle(t);
    await _key(t, K.escape);
    expect(find.text('Night mode'), findsNothing, reason: 'Esc closed the panel');
    expect(find.text('1920 x 1080'), findsOneWidget, reason: 'the stats stay up');
    expect(find.text('hevc'), findsOneWidget);
  });

  testWidgets("what's playing shows by the title, from the stream and its sound track", (t) async {
    await boot(t, args());
    final d = decks.single
      ..audio = const [WTrack('1', 'English', lang: 'eng', codec: 'eac3', channels: 6)]
      ..audioId = '1';
    d.play(const Duration(minutes: 5), _len);
    await _settle(t);
    expect(find.text('1080p · DD+ 5.1 · English · Test Streams'), findsOneWidget);
  });

  WatchPlayArgs ep2() {
    final s = parseStreams(_ep2, addonId: 1, addonName: 'Test Streams');
    final flux = s.firstWhere((x) => x.url == 'https://cdn.example.test/e2-a');
    return WatchPlayArgs(meta: show, videoId: 'tt9100001:1:2', stream: flux, label: 'S1 · E2', episodeTitle: 'White Miles', streams: s);
  }

  testWidgets('the first episode has no Previous key, and the second does', (t) async {
    await boot(t, args());
    decks.single.play(const Duration(minutes: 5), _len);
    await _settle(t);
    expect(find.byTooltip('Previous episode (Shift+P)'), findsNothing);
    expect(find.byTooltip('Next episode (Shift+N)'), findsOneWidget);
  });

  testWidgets('Shift+P plays the episode before on the same source, from its start, and keeps the place', (t) async {
    prevStreams = {
      'streams': [
        {
          'name': '[TB⚡] Duck\n720p',
          'description': 'Northbound.S01E01.720p.WEB\n⚙️ OTHER',
          'url': 'https://cdn.example.test/e1-b',
          'behaviorHints': {'bingeGroup': 'duck|720p|OTHER'},
        },
        {
          'name': '[TB⚡] Duck\n1080p',
          'description': 'Northbound.S01E01.1080p.WEB\n⚙️ FLUX',
          'url': 'https://cdn.example.test/e1-a',
          'behaviorHints': {'bingeGroup': 'duck|1080p|FLUX'},
        },
      ],
    };
    await boot(t, ep2());
    final d = decks.single..play(const Duration(minutes: 12), _len);
    await _settle(t);
    expect(find.byTooltip('Previous episode (Shift+P)'), findsOneWidget);
    await _key(t, K.keyP, shift: true);
    await _settle(t);
    expect(decks, hasLength(2));
    expect(decks.last.opens.single, ('https://cdn.example.test/e1-a', null), reason: 'same binge group, from the start');
    expect(d.gone, isTrue);
    expect(store.watchProgress('series', 'tt9100001', videoId: 'tt9100001:1:2')!.posMs, const Duration(minutes: 12).inMilliseconds);
  });

  testWidgets('Previous with no ready stream opens that episode\'s streams page', (t) async {
    await boot(t, ep2());
    decks.single.play(const Duration(minutes: 3), _len);
    await _settle(t);
    await t.tap(find.byTooltip('Previous episode (Shift+P)'));
    await _settle(t);
    expect(find.text('Streams series tt9100001 tt9100001:1:1'), findsOneWidget);
  });

  testWidgets('a stall mid-play shows a turning circle after a moment, never while paused', (t) async {
    await boot(t, args());
    final d = decks.single..play(const Duration(minutes: 5), _len);
    await _settle(t);
    d
      ..buffering = true
      ..notifyListeners();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'a quick wait does not flicker it');
    await t.pump(stallShowAfter);
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget, reason: 'round the big Play key while the controls are up');

    // The controls go away; the circle stays, on its own in the middle.
    await t.pump(const Duration(seconds: 4));
    await _settle(t);
    expect(_controls(t), 0);
    await t.pump(stallShowAfter);
    await t.pump();
    expect(find.descendant(of: find.byType(WatchControls), matching: find.byType(CircularProgressIndicator)), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    d
      ..playing = false
      ..notifyListeners();
    await t.pump(stallShowAfter);
    await _settle(t);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    d
      ..playing = true
      ..buffering = false
      ..notifyListeners();
    await t.pump(stallShowAfter);
    await _settle(t);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('the mouse over the timeline shows the time there, and its chapter', (t) async {
    await boot(t, args());
    final d = decks.single
      ..chapters = const [WatchChapter('Opening', Duration.zero), WatchChapter('The road', Duration(minutes: 20))]
      ..play(const Duration(minutes: 5), _len);
    await _settle(t);
    expect(find.byType(SeekTip), findsNothing);
    final bar = t.getRect(find.byType(WatchSeekBar));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: bar.centerLeft + const Offset(1, 0));
    await mouse.moveTo(bar.center);
    await _settle(t);
    expect(find.text('25:00'), findsOneWidget);
    expect(find.descendant(of: find.byType(SeekTip), matching: find.text('The road')), findsOneWidget);
    expect(d.seeks, isEmpty, reason: 'hovering only shows, it never seeks');

    await mouse.moveTo(bar.centerLeft + Offset(bar.width * 0.1, 0));
    await _settle(t);
    expect(find.text('5:00'), findsWidgets);
    expect(find.descendant(of: find.byType(SeekTip), matching: find.text('Opening')), findsOneWidget);

    await mouse.moveTo(const Offset(900, 300));
    await _settle(t);
    expect(find.byType(SeekTip), findsNothing);
  });
}
