import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
import 'package:vesper/core/data/player_prefs.dart' show volumePref, rememberVolumePref;
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/playback.dart' show soundStarts;
import 'package:vesper/core/popout_open.dart';
import 'package:vesper/core/popout_wire.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/popout.dart';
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

// Movies & Shows in the pop-out's own window, the second Vesper on Windows
// (ADR 0017), with a stand-in for that window that records what it is sent.
// The real window, its pipes and staying over other apps were checked by hand
// with the built app and a public test video.

/// The pop-out window, as a test plays it.
class FakeWindow implements PopLink {
  final sent = <PopMsg>[];
  final _in = StreamController<PopMsg>();
  bool killed = false;

  /// Answers a close as the real window does, with where it got to.
  Duration closesAt = Duration.zero;
  bool answers = true;

  @override
  Stream<PopMsg> get messages => _in.stream;

  // Through the wire and back, as the real pipe would carry it.
  @override
  void send(PopMsg m) {
    sent.add(PopMsg.decode(m.encode())!);
    if (m.type == PopTo.close && answers) say(popPlace(PopFrom.closed, at: closesAt, length: _len, volume: 100));
  }

  void say(PopMsg m) {
    if (!_in.isClosed) _in.add(PopMsg.decode(m.encode())!);
  }

  @override
  void kill() {
    killed = true;
    unawaited(_in.close());
  }

  List<PopOpen> get opens => [for (final m in sent.where((m) => m.type == PopTo.open)) PopOpen.fromMsg(m)!];
  List<String> get types => [for (final m in sent) m.type];
}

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

PopMsg _at(String type, Duration at, {double volume = 100}) => popPlace(type, at: at, length: _len, playing: type == PopFrom.at, volume: volume);

void main() {
  late Store store;
  late Directory dir;
  late FakeWindow win;
  var starts = 0;
  final decks = <FakeDeck>[];

  setUp(() {
    decks.clear();
    starts = 0;
    watchQuietEpisodes = 0;
    popOutWindowChoice = true;
    win = FakeWindow();
    startPopOutWindow = () async {
      starts++;
      return win;
    };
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
    popOutWindowChoice = false;
    startPopOutWindow = PopChild.start;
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
    dir = Directory.systemTemp.createTempSync('vwpw');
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
      // The window is one for the whole app, so it is emptied between tests.
      await watchWindow.close();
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

  Future<FakeDeck> popOutAt(WidgetTester t, Duration at) async {
    final d = decks.single..play(at, _len);
    await _settle(t);
    await t.tap(find.byTooltip('Pop out (P)'));
    await _settle(t);
    return d;
  }

  testWidgets('Pop out opens the window at the same place, volume and tracks, and closes the full player', (t) async {
    var full = true;
    final sets = <bool>[];
    const channel = MethodChannel('window_manager');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'isFullScreen') return full;
      if (c.method == 'getId') return 4242;
      if (c.method == 'setFullScreen') sets.add(full = (c.arguments as Map)['isFullScreen'] as bool);
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await boot(t);
    store.setPref('popout.window', '10,20,640,360');
    final d = decks.single
      ..audio = const [WTrack('1', 'Stereo · fre', lang: 'fre'), WTrack('2', 'Surround · eng', lang: 'eng')]
      ..audioId = '2'
      ..subtitles = const [WTrack('5', 'English · eng', lang: 'eng')]
      ..subtitleId = '5';
    await d.setVolume(60);
    await popOutAt(t, const Duration(minutes: 10));

    expect(starts, 1);
    expect(win.types, [PopTo.open]);
    final o = win.opens.single;
    expect(o.url, 'https://cdn.example.test/e1-a');
    expect(o.title, 'Northbound');
    expect(o.line, 'S1 · E1');
    expect(o.from, const Duration(minutes: 10));
    expect(o.volume, 60);
    expect(o.audio?.lang, 'eng');
    expect(o.audio?.label, 'Surround · eng');
    expect(o.subtitle?.label, 'English · eng');
    expect(o.subtitlesOff, isFalse);
    expect(o.place, [10, 20, 640, 360], reason: 'where the window was last');
    expect(o.props, isNotEmpty, reason: 'the Playback page goes with it, as the window has no database');
    expect(o.main, 4242, reason: 'so the window can hand the keyboard back to the main window');

    expect(find.text('Start'), findsOneWidget, reason: 'the full player has gone');
    expect(find.byType(WatchControls), findsNothing);
    expect(d.gone, isTrue, reason: 'the window opens the stream itself, so this one stops');
    expect(sets.last, isFalse, reason: 'popping out leaves full screen');
    expect(watchWindow.active, isTrue);
    expect(popOut.active, isFalse, reason: 'nothing in the small window inside Vesper');
    expect(popOut.windowed, isTrue, reason: 'so previews start quiet');
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.posMs, const Duration(minutes: 10).inMilliseconds);
  });

  testWidgets('the window\'s place keeps Continue watching, and its move is remembered', (t) async {
    await boot(t);
    await popOutAt(t, const Duration(minutes: 10));
    win.say(_at(PopFrom.at, const Duration(minutes: 15)));
    await _settle(t);
    final w = store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!;
    expect(w.posMs, const Duration(minutes: 15).inMilliseconds);
    expect(w.label, 'S1 · E1');
    expect(w.pick?.bingeGroup, 'duck|1080p|FLUX');

    win.say(const PopMsg(PopFrom.place, {'x': 50.0, 'y': 60.0, 'w': 480.0, 'h': 270.0}));
    await _settle(t);
    expect(store.pref('popout.window'), '50,60,480,270');

    // A place of nothing, as after a failure, never overwrites a real one.
    win.say(_at(PopFrom.at, Duration.zero));
    await _settle(t);
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.posMs, const Duration(minutes: 15).inMilliseconds);
  });

  testWidgets('at the end of an episode the window is sent the next one on the same source', (t) async {
    await boot(t);
    await popOutAt(t, const Duration(minutes: 48));
    win.say(_at(PopFrom.ended, const Duration(minutes: 49, seconds: 50)));
    await _settle(t);
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.done, isTrue);
    expect(starts, 1, reason: 'the same window goes on');
    final o = win.opens.last;
    expect(win.opens, hasLength(2));
    expect(o.url, 'https://cdn.example.test/e2-a', reason: 'same binge group');
    expect(o.from, Duration.zero);
    expect(o.line, 'S1 · E2');

    win.say(_at(PopFrom.at, const Duration(minutes: 1)));
    await _settle(t);
    expect(store.watchProgress('series', 'tt9100001', videoId: 'tt9100001:1:2')!.posMs, const Duration(minutes: 1).inMilliseconds);
  });

  testWidgets('after three quiet episodes the window stops, and a press in it counts as watching', (t) async {
    await boot(t);
    await popOutAt(t, const Duration(minutes: 48));
    watchQuietEpisodes = 2;
    win.say(const PopMsg(PopFrom.touched));
    await _settle(t);
    expect(watchQuietEpisodes, 0);
    win.say(_at(PopFrom.ended, _len));
    await _settle(t);
    expect(win.types.last, PopTo.open, reason: 'pressed, so it plays on');

    watchQuietEpisodes = 2;
    win.say(_at(PopFrom.ended, _len));
    await _settle(t);
    expect(win.types.last, PopTo.close);
    expect(watchWindow.active, isFalse);
  });

  testWidgets('a film that ends in the window closes it, keeping the place', (t) async {
    final film = parseMeta(fakeMovieMeta)!;
    final s = _ep1();
    await boot(t, WatchPlayArgs(meta: film, videoId: film.id, stream: s.first, streams: s));
    win.closesAt = const Duration(minutes: 49, seconds: 50);
    await popOutAt(t, const Duration(minutes: 10));
    win.say(_at(PopFrom.ended, const Duration(minutes: 49, seconds: 50)));
    await _settle(t);
    expect(win.types, [PopTo.open, PopTo.close]);
    expect(watchWindow.active, isFalse);
    expect(store.watchProgress('movie', film.id)!.done, isTrue);
  });

  testWidgets('a stream that fails in the window tries the next one once, from the same place', (t) async {
    await boot(t);
    await popOutAt(t, const Duration(minutes: 10));
    win.say(_at(PopFrom.at, const Duration(minutes: 11)));
    win.say(const PopMsg(PopFrom.failed));
    await _settle(t);
    expect(win.opens, hasLength(2));
    expect(win.opens.last.url, 'https://cdn.example.test/e1-b');
    expect(win.opens.last.from, const Duration(minutes: 11));

    win.say(const PopMsg(PopFrom.failed));
    await _settle(t);
    expect(win.types.last, PopTo.close, reason: 'once only');
    expect(watchWindow.active, isFalse);
  });

  testWidgets('Back to full player opens the full player at the window\'s place, volume and speed', (t) async {
    final calls = <String>[];
    const channel = MethodChannel('window_manager');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c.method);
      return c.method == 'isMinimized' ? true : null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await boot(t);
    decks.single.play(const Duration(minutes: 9), _len);
    await _settle(t);
    await simulateKeyDownEvent(LogicalKeyboardKey.keyO);
    await simulateKeyUpEvent(LogicalKeyboardKey.keyO);
    await _settle(t);
    await t.tap(find.text('1.5×').first);
    await _settle(t);
    await simulateKeyDownEvent(LogicalKeyboardKey.keyO);
    await simulateKeyUpEvent(LogicalKeyboardKey.keyO);
    await _settle(t);
    await popOutAt(t, const Duration(minutes: 10));
    expect(win.opens.single.speed, 1.5);

    win.say(_at(PopFrom.expand, const Duration(minutes: 12), volume: 40));
    await _settle(t);
    expect(watchWindow.active, isFalse);
    expect(decks, hasLength(2));
    final d = decks.last..play(const Duration(minutes: 12), _len);
    await _settle(t);
    expect(find.byType(WatchControls), findsOneWidget, reason: 'the full player is back');
    expect(d.opens.single, ('https://cdn.example.test/e1-a', const Duration(minutes: 12)));
    expect(d.volume, 40);
    expect(d.speed, 1.5);
    expect(win.types, [PopTo.open], reason: 'the window closes itself');
    expect(calls, containsAllInOrder(['isMinimized', 'restore', 'show', 'focus']), reason: 'the main window comes to the front');
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.posMs, const Duration(minutes: 12).inMilliseconds);
  });

  testWidgets('live TV starting to make sound turns the window quiet, and live TV no longer closes it', (t) async {
    await boot(t);
    await popOutAt(t, const Duration(minutes: 10));
    // What a live channel does here, with the volume up.
    await popOut.close();
    soundStarts.value++;
    await _settle(t);
    expect(win.types, [PopTo.open, PopTo.mute]);
    expect(watchWindow.active, isTrue, reason: 'a live channel uses another connection');
  });

  testWidgets('the window closing on its own keeps the place and a volume worth keeping', (t) async {
    await boot(t);
    store.setPref(rememberVolumePref, '1');
    await popOutAt(t, const Duration(minutes: 10));
    win.say(_at(PopFrom.at, const Duration(minutes: 20), volume: 70));
    win.say(_at(PopFrom.closed, const Duration(minutes: 21), volume: 0));
    await _settle(t);
    expect(watchWindow.active, isFalse);
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.posMs, const Duration(minutes: 21).inMilliseconds);
    expect(store.pref(volumePref), '70.0', reason: 'muted for live TV is not the volume to keep');
  });

  testWidgets('Vesper closing closes the window, which says where it got to', (t) async {
    await boot(t);
    win.closesAt = const Duration(minutes: 13);
    await popOutAt(t, const Duration(minutes: 10));
    await watchWindow.close();
    await _settle(t);
    expect(win.types.last, PopTo.close);
    expect(watchWindow.active, isFalse);
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.posMs, const Duration(minutes: 13).inMilliseconds);
  });

  testWidgets('a window that does not answer is stopped outright', (t) async {
    await boot(t);
    await popOutAt(t, const Duration(minutes: 10));
    win.answers = false;
    final closing = watchWindow.close();
    await t.pump(const Duration(seconds: 2));
    await closing;
    expect(win.killed, isTrue);
    expect(watchWindow.active, isFalse);
  });

  testWidgets('a window that ends by itself is forgotten', (t) async {
    await boot(t);
    await popOutAt(t, const Duration(minutes: 10));
    win.kill();
    await _settle(t);
    expect(watchWindow.active, isFalse);
    expect(popOut.windowed, isFalse);
  });

  testWidgets('a new title in the full player closes the window, keeping its place', (t) async {
    final router = await boot(t);
    win.closesAt = const Duration(minutes: 11);
    await popOutAt(t, const Duration(minutes: 10));
    unawaited(router.push('/watch/play', extra: args()));
    await _settle(t);
    expect(win.types.last, PopTo.close);
    expect(watchWindow.active, isFalse);
    expect(decks, hasLength(2));
    expect(store.watchProgress('series', 'tt9100001', videoId: _ep1Id)!.posMs, const Duration(minutes: 11).inMilliseconds);
  });

  testWidgets('popping out another title replaces what the window plays', (t) async {
    final router = await boot(t);
    win.closesAt = const Duration(minutes: 11);
    await popOutAt(t, const Duration(minutes: 10));
    final first = win;
    win = FakeWindow();
    unawaited(router.push('/watch/play', extra: args()));
    await _settle(t);
    expect(first.types.last, PopTo.close);
    decks.last.play(const Duration(minutes: 30), _len);
    await _settle(t);
    await t.tap(find.byTooltip('Pop out (P)'));
    await _settle(t);
    expect(starts, 2, reason: 'one window at a time');
    expect(win.opens.single.from, const Duration(minutes: 30));
    expect(watchWindow.active, isTrue);
  });

  testWidgets('if the window cannot start, the small window inside Vesper takes over', (t) async {
    startPopOutWindow = () async => throw const ProcessException('vesper.exe', ['--popout']);
    await boot(t);
    final d = await popOutAt(t, const Duration(minutes: 10));
    expect(popOut.active, isTrue);
    expect(watchWindow.active, isFalse);
    expect(popOut.windowed, isFalse);
    expect(d.gone, isFalse, reason: 'the same playback moved over');
    expect(find.byType(WatchControls), findsNothing);
    await popOut.close();
    await _settle(t);
  });
}
