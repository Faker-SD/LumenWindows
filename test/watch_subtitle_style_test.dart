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
import 'package:media_kit_video/media_kit_video.dart' show SubtitleViewConfiguration;
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/play_data.dart' show StreamStats;
import 'package:vesper/core/data/player_prefs.dart';
import 'package:vesper/core/data/subtitle_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/settings_playback.dart';
import 'package:vesper/screens/watch/watch_play_args.dart';
import 'package:vesper/screens/watch/watch_player.dart';
import 'package:vesper/screens/watch/watch_player_deck.dart';
import 'package:vesper/screens/watch/watch_routes.dart' show watchPlayRoute;
import 'package:vesper/screens/watch/watch_subtitle_style.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/subtitle_look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

// The Subtitles panel's Style tab, over a stand-in for the engine. Each change
// must reach the picture at once, and the panel must never pause or seek.

class _Deck extends WatchDeck {
  int toggles = 0;
  int opens = 0;
  final seeks = <Duration>[];
  final looks = <SubtitleViewConfiguration>[];
  SubtitleViewConfiguration get look => looks.last;

  @override
  Future<void> open(WatchStream s, String title, {Duration? from}) async => opens++;
  @override
  Future<void> togglePlay() async {
    toggles++;
    playing = !playing;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration to) async => seeks.add(to);
  @override
  Future<void> setVolume(double v) async => volume = v;
  @override
  Future<void> setAudio(String id) async => audioId = id;
  @override
  Future<void> setSubtitle(String? id) async => subtitleId = id;
  @override
  Future<void> addSubtitle(String key, String url, {String? language}) async => subtitleId = key;
  @override
  Future<void> setSpeed(double v) async {}
  @override
  Future<void> setSubtitleDelay(Duration d) async {}
  @override
  Future<void> setAudioDelay(Duration d) async {}
  @override
  Future<void> setNight(bool on) async {}
  @override
  Future<StreamStats> stats() async => const StreamStats();
  @override
  Widget view(SubtitleViewConfiguration subtitles, {BoxFit fit = BoxFit.contain}) {
    looks.add(subtitles);
    return const ColoredBox(color: Colors.black);
  }

  void play() {
    started = true;
    playing = true;
    time.value = const WatchTime(position: Duration(minutes: 5), duration: Duration(minutes: 90));
    notifyListeners();
  }
}

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _key(WidgetTester t, LogicalKeyboardKey k) async {
  await simulateKeyDownEvent(k);
  await simulateKeyUpEvent(k);
  await t.pump();
}

void main() {
  late Store store;
  late Directory dir;
  late _Deck deck;

  setUp(() {
    makeWatchDeck = (_) => deck = _Deck();
    clearStreamCache();
    addonHttp = MockClient((r) async => _json(r.url.path.endsWith('/manifest.json') ? fakeStreamManifest : {'streams': []}));
  });
  tearDown(() {
    makeWatchDeck = EngineDeck.new;
    addonHttp = null;
    subtitleLive
      ..position = null
      ..styling = false;
  });

  final movie = parseMeta(fakeMovieMeta)!;
  final stream = parseStreams({
    'streams': [
      {'name': 'Duck\n1080p', 'description': 'Glass.Orchard.2025.1080p.WEB', 'url': 'https://cdn.example.test/m'},
    ],
  }, addonId: 1, addonName: 'Test Streams').single;

  Future<void> boot(WidgetTester t, {bool tv = false, Map<String, String> prefs = const {}}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vss');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://streams.example.test/k/manifest.json');
      for (final e in prefs.entries) {
        s.setPref(e.key, e.value);
      }
      return s;
    }))!;
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/start',
      routes: [
        GoRoute(path: '/start', builder: (_, _) => const Scaffold(body: Text('Start'))),
        GoRoute(path: '/watch', builder: (_, _) => const Scaffold(body: Text('Movies home'))),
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
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router, builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null)));
    await t.pump();
    unawaited(router.push('/watch/play', extra: WatchPlayArgs(meta: movie, videoId: movie.id, stream: stream, streams: [stream])));
    await _settle(t);
    deck
      ..subtitles = const [WTrack('2', 'English')]
      ..play();
    await _settle(t);
  }

  Future<void> openStyle(WidgetTester t, {bool tv = false}) async {
    await _key(t, tv ? LogicalKeyboardKey.closedCaptionToggle : LogicalKeyboardKey.keyC);
    await _settle(t);
    await t.tap(find.text('Style'));
    await _settle(t);
  }

  // Playback is untouched: no pause, no seek, no second open.
  void stillPlaying() {
    expect(deck.toggles, 0, reason: 'the panel never pauses');
    expect(deck.seeks, isEmpty);
    expect(deck.opens, 1);
    expect(deck.playing, isTrue);
  }

  testWidgets('the Subtitles panel has Tracks first, then Style, and the tracks list is where it was', (t) async {
    await boot(t);
    await _key(t, LogicalKeyboardKey.keyC);
    await _settle(t);
    expect(find.text('Tracks'), findsOneWidget);
    expect(find.text('Style'), findsOneWidget);
    expect(find.byKey(const ValueKey('subtitle pick 2')), findsOneWidget, reason: 'Tracks shows first');
    expect(find.text('Text color'), findsNothing);

    await t.tap(find.text('Style'));
    await _settle(t);
    for (final words in ['Text color', 'Outline color', 'Outline thickness', 'Background box', 'Size', 'Position', 'Reset to default']) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(find.byKey(const ValueKey('subtitle pick 2')), findsNothing);

    await t.tap(find.text('Tracks'));
    await _settle(t);
    expect(find.byKey(const ValueKey('subtitle pick 2')), findsOneWidget);
    stillPlaying();
  });

  testWidgets('each Style choice saves and changes the picture at once, with no pause', (t) async {
    await boot(t);
    await openStyle(t);

    await t.tap(find.byKey(const ValueKey('subtitle-color-Pink')));
    await t.pump();
    expect(store.pref(subtitleColorPref), 'Pink');
    expect(deck.look.style.color, subtitleColors['Pink'], reason: 'on the very next frame');

    await t.tap(find.byKey(const ValueKey('subtitle-outline-Navy')));
    await t.pump();
    expect(store.pref(subtitleOutlinePref), 'Navy');
    expect(deck.look.style.shadows!.first.color, subtitleOutlines['Navy']);

    await t.tap(find.text('Thick'));
    await t.pump();
    expect(store.pref(subtitleEdgePref), 'thick');
    expect(deck.look.style.shadows!.first.offset.distance, closeTo(3, 0.01));
    await t.tap(find.text('None'));
    await t.pump();
    expect(deck.look.style.shadows, isNull);

    await t.tap(find.text('50%'));
    await t.pump();
    expect(store.pref(subtitleBoxPref), '50');
    expect(deck.look.style.backgroundColor, subtitleBox.withValues(alpha: 0.5));
    // The first Off is Anime's own font, above.
    await t.tap(find.text('Off').last);
    await t.pump();
    expect(deck.look.style.backgroundColor, isNull);

    await t.tap(find.text('XL'));
    await t.pump();
    expect(store.pref(subtitleSizePref), '48');
    expect(deck.look.style.fontSize, 48);

    await t.tap(find.text('Reset to default'));
    await t.pump();
    final st = store.subtitleStyle;
    expect((st.color, st.outline, st.edge, st.box, st.size), ('White', 'Black', SubtitleEdge.medium, 0, defaultSubtitleSize));
    expect(deck.look.style.color, subtitleColors['White']);
    expect(find.text('Text color'), findsOneWidget, reason: 'the panel stays open');
    stillPlaying();
  });

  testWidgets('subtitles start in Easy to read, and a font picked shows on the picture at once', (t) async {
    await boot(t);
    expect(deck.look.style.fontFamily, 'VesperSubEasy', reason: 'the default font');
    await openStyle(t);
    expect(find.text('Font'), findsOneWidget);
    for (final f in SubtitleFont.values) {
      expect(find.byKey(ValueKey('subtitle-font-${f.name}')), findsOneWidget, reason: f.label);
    }
    await t.tap(find.byKey(const ValueKey('subtitle-font-clean')));
    await t.pump();
    expect(store.pref(subtitleFontPref), 'clean');
    expect((deck.look.style.fontFamily, deck.look.style.fontWeight), ('VesperSubClean', FontWeight.w600));
    expect(find.textContaining('This is anime'), findsNothing, reason: 'a film that is not anime');

    await t.tap(find.text('Reset to default'));
    await t.pump();
    expect(store.pref(subtitleFontPref), isNull);
    expect(deck.look.style.fontFamily, 'VesperSubEasy');
    stillPlaying();
  });

  testWidgets('dragging the position moves the subtitles live and saves once, at the end', (t) async {
    await boot(t);
    await openStyle(t);
    String? last;
    var writes = 0;
    store.addListener(() {
      final v = store.pref(subtitlePositionPref);
      if (v != last) writes++;
      last = v;
    });
    expect(deck.look.padding.bottom, 24);

    final bar = find.byKey(const ValueKey('subtitle-position'));
    final r = t.getRect(bar);
    final g = await t.startGesture(Offset(r.left + 11, r.center.dy));
    await t.pump();
    final pads = <double>[];
    for (var i = 1; i <= 5; i++) {
      await g.moveBy(Offset(r.width * 0.1, 0));
      await t.pump();
      pads.add(deck.look.padding.bottom);
    }
    expect(store.pref(subtitlePositionPref), isNull, reason: 'nothing saved mid-drag');
    expect(writes, 0);
    for (var i = 1; i < pads.length; i++) {
      expect(pads[i], greaterThan(pads[i - 1]), reason: 'every step moves them up on the picture');
    }
    stillPlaying();

    await g.up();
    await t.pump();
    final saved = int.parse(store.pref(subtitlePositionPref)!);
    expect(saved, lessThan(100));
    expect(writes, 1, reason: 'saved once');
    expect(deck.look.padding.bottom, 24 + (100 - saved) * 8.0);
    expect(subtitleLive.position, isNull);
    stillPlaying();
  });

  testWidgets('a sample line shows on the picture while styling with subtitles off', (t) async {
    await boot(t);
    await openStyle(t);
    expect(find.text(subtitleSample), findsOneWidget, reason: 'no subtitles are on');
    await t.tap(find.text('Tracks'));
    await _settle(t);
    expect(find.text(subtitleSample), findsNothing);

    await t.tap(find.byKey(const ValueKey('subtitle pick 2')));
    await _settle(t);
    await openStyle(t);
    expect(find.text(subtitleSample), findsNothing, reason: 'the real ones show instead');
    await _key(t, LogicalKeyboardKey.escape);
    await _settle(t);
    expect(find.text(subtitleSample), findsNothing);
    stillPlaying();
  });

  testWidgets('on a remote, Left and Right step the position in small steps and save once the presses stop', (t) async {
    await boot(t, tv: true, prefs: {subtitlePositionPref: '90'});
    await openStyle(t, tv: true);
    final slider = find.byType(SubtitlePositionSlider);
    // Below the fonts, so the list may not have built it yet.
    await t.scrollUntilVisible(slider, 200, scrollable: find.descendant(of: find.byType(SubtitleStylePane), matching: find.byType(Scrollable)).first);
    Focus.of(t.element(find.byKey(const ValueKey('subtitle-position')))).requestFocus();
    await t.pump();

    final at = deck.look.padding.bottom;
    await _key(t, LogicalKeyboardKey.arrowRight);
    await _key(t, LogicalKeyboardKey.arrowRight);
    expect(deck.look.padding.bottom, at + 2 * subtitlePositionStep * 8, reason: 'Right moves them up, live');
    expect(store.pref(subtitlePositionPref), '90', reason: 'not saved while pressing');
    await _key(t, LogicalKeyboardKey.arrowLeft);
    expect(find.text('88%'), findsOneWidget);

    await t.pump(subtitleStepSave + const Duration(milliseconds: 50));
    expect(store.pref(subtitlePositionPref), '88');
    expect(subtitleLive.position, isNull);
    stillPlaying();
  });

  testWidgets('Settings, Playback shows the new choices, and they reach the same look', (t) async {
    final d = Directory.systemTemp.createTempSync('vss');
    final s = (await t.runAsync(() async => quietStore(p.join(d.path, 'v.db'), d.path)))!;
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => s.dispose());
      d.deleteSync(recursive: true);
    });
    t.view.physicalSize = const Size(1600, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    s.setPref(subtitleBackPref, 'shaded');
    await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: SingleChildScrollView(child: PlaybackSection())))));
    await t.pump();
    for (final words in ['Subtitle outline color', 'Subtitle outline thickness', 'Subtitle background box', 'Pink', 'Orange', 'Navy', 'Dark grey']) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(find.text('75%'), findsOneWidget, reason: 'an old shaded box reads as the darkest');
    await t.tap(find.text('Orange'));
    await t.tap(find.text('Navy'));
    await t.pump();
    expect((s.subtitleStyle.color, s.subtitleStyle.outline), ('Orange', 'Navy'));
    expect(subtitleLook(s).style.color, subtitleColors['Orange']);
  });

  test('old saved looks still read, and new settings win over them', () async {
    final d = Directory.systemTemp.createTempSync('vss');
    final s = quietStore(p.join(d.path, 'v.db'), d.path);
    addTearDown(() {
      s.dispose();
      d.deleteSync(recursive: true);
    });
    expect((s.subtitleStyle.edge, s.subtitleStyle.box), (SubtitleEdge.medium, 0), reason: 'the outline it always had');
    s.setPref(subtitleBackPref, 'outline');
    expect((s.subtitleStyle.edge, s.subtitleStyle.box), (SubtitleEdge.medium, 0));
    s.setPref(subtitleBackPref, 'shaded');
    expect((s.subtitleStyle.edge, s.subtitleStyle.box), (SubtitleEdge.none, 75));
    s.setPref(subtitleBackPref, 'solid');
    expect((s.subtitleStyle.edge, s.subtitleStyle.box), (SubtitleEdge.none, 75));
    s.setPref(subtitleBoxPref, '25');
    s.setPref(subtitleEdgePref, 'thin');
    expect((s.subtitleStyle.edge, s.subtitleStyle.box), (SubtitleEdge.thin, 25));
    s.setPref(subtitleColorPref, 'Cyan');
    s.setPref(subtitlePositionPref, '20');
    expect((s.subtitleStyle.color, s.subtitleStyle.position), ('Cyan', subtitlePositionLeast), reason: 'kept on the picture');
    expect(subtitleSizeName(56), 'XL');
    expect(subtitleSizeName(24), 'S');
    s.resetPlayback();
    expect(s.pref(subtitleBoxPref), isNull, reason: 'the Playback page Reset clears the new settings too');
  });
}
