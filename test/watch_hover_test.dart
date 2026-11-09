// The hover card on Movies & Shows Home and its muted preview, and the TV
// banner's preview. Fake addons and a stand-in player only: nothing plays and
// nothing reaches the network.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_preview.dart';
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/addons/watch_subtitles.dart' show showAudioPref;
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/player_prefs.dart' show audioLanguagePref, deviceLanguage;
import 'package:vesper/core/data/watch_library_data.dart';
import 'package:vesper/core/data/watch_look_data.dart';
import 'package:vesper/core/knobs.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/watch/watch_preview.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fake_preview.dart';
import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json; charset=utf-8'});

const _ready = 'https://cdn.example.test/ready/token';
const _card = ValueKey('watch hover card');

// A ready debrid stream, one the service would still fetch, and a torrent.
const _mixed = {
  'streams': [
    {'name': 'Test 2160p', 'description': 'Glass.Orchard.2025.2160p\n💾 31 GB', 'url': 'https://cdn.example.test/fetch-first/token'},
    {'name': 'Test 1080p', 'description': 'Glass.Orchard.2025.1080p', 'infoHash': 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678'},
    {'name': '[TB⚡] Test 1080p', 'description': 'Glass.Orchard.2025.1080p\n💾 3.1 GB', 'url': _ready},
  ],
};

// An addon that takes seconds to answer, as one gathering many others can.
const _slowHost = 'slow.example.test';
const _slowWait = Duration(seconds: 3);
const _slowReady = 'https://cdn.example.test/slow-ready/token';
final _slowManifest = {...fakeStreamManifest}
  ..['id'] = 'test.vesper.slow'
  ..['name'] = 'Slow Streams';

void main() {
  late Store store;
  late Directory dir;
  late FakePreviewDeck deck;
  late Object streams;
  late List<String> asked;
  // The language The Glass Orchard's details say it was made in.
  String? madeIn;

  setUp(() {
    madeIn = null;
    clearStreamCache();
    watchPreviews.reset();
    deck = FakePreviewDeck();
    makePreviewDeck = () => deck;
    streams = _mixed;
    asked = [];
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) {
        return _json(switch (r.url.host) {
          's.example.test' => fakeStreamManifest,
          _slowHost => _slowManifest,
          _ => fakeManifest,
        });
      }
      if (path.contains('/stream/')) {
        asked.add(Uri.decodeComponent(path.split('/stream/').last));
        if (r.url.host == _slowHost) {
          await Future<void>.delayed(_slowWait);
          return _json({
            'streams': [
              {'name': '[TB⚡] Slow 1080p', 'description': 'Glass.Orchard.2025.1080p\n💾 9 GB', 'url': _slowReady},
            ],
          });
        }
        // The same made-up files for every title, named for the one asked.
        const names = {'tt9000002': 'Ember.Line', 'tt9100001': 'Northbound', 'tt9100002': 'Low.Tide'};
        final name = names.entries.where((e) => path.contains(e.key)).firstOrNull?.value;
        final body = jsonEncode(streams);
        return http.Response(name == null ? body : body.replaceAll('Glass.Orchard', name), 200, headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/catalog/movie/top.json')) return _json(fakeMovies);
      if (path.endsWith('/catalog/series/top.json')) return _json(fakeShows);
      if (path.endsWith('/meta/movie/tt9000001.json')) {
        return _json({
          'meta': {
            ...fakeMovieMeta['meta']!,
            'imdbRating': '7.9',
            'app_extras': {'certification': 'PG-13'},
            'logo': 'https://image.example.test/t/p/w500/orchard-logo.png',
            'language': ?madeIn,
          },
        });
      }
      if (path.endsWith('/meta/series/tt9100001.json')) return _json(fakeShowMeta);
      return _json({'metas': <Object>[]});
    });
  });
  tearDown(() {
    addonHttp = null;
    watchPreviews.reset();
    playerOnTop = false;
  });

  Future<GoRouter> boot(WidgetTester t, {bool tv = false, bool slow = false}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwhv');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://a.example.test/k/manifest.json');
      await s.addAddon('https://s.example.test/k/manifest.json');
      if (slow) await s.addAddon('https://$_slowHost/k/manifest.json');
      return s;
    }))!;
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/watch',
      routes: [
        ShellRoute(
          builder: (_, s, child) => Shell(path: s.uri.path, child: child),
          routes: [GoRoute(path: '/home', pageBuilder: (_, s) => shellPage(s, const Text('Vesper home')))],
        ),
        watchRoutes,
      ],
    );
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
      tvMode = null;
    });
    t.view.physicalSize = Size(1600, tv ? 900 : 1300);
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
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    return router;
  }

  Finder inCard(Finder f) => find.descendant(of: find.byKey(_card), matching: f);

  Future<TestGesture> rest(WidgetTester t, String title, {TestGesture? reuse}) async {
    final mouse = reuse ?? await t.createGesture(kind: PointerDeviceKind.mouse);
    if (reuse == null) {
      await mouse.addPointer(location: const Offset(1590, 1290));
      addTearDown(mouse.removePointer);
    }
    await mouse.moveTo(t.getCenter(find.bySemanticsLabel(title)));
    await t.pump(watchHoverDefault + const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 300));
    return mouse;
  }

  // The preview is asked for, the addons answer, and a stream opens.
  Future<void> preview(WidgetTester t) async {
    await t.pump(previewAfter);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('resting on a poster opens the card with its score, year, genres, story and keys', (t) async {
    await boot(t);
    await rest(t, 'The Glass Orchard');
    expect(find.byKey(_card), findsOneWidget);
    expect(inCard(find.text('IMDb')), findsOneWidget, reason: 'the small gold tag');
    expect(inCard(find.text('7.9')), findsOneWidget);
    expect(inCard(find.text('2025')), findsOneWidget);
    expect(inCard(find.text('Drama')), findsOneWidget);
    expect(inCard(find.text('The last family on a fruit farm under a glass dome.')), findsOneWidget);
    expect(inCard(find.text('Play')), findsOneWidget);
    expect(inCard(find.byTooltip('Save to Library')), findsOneWidget);
    expect(find.byTooltip('More info'), findsNothing, reason: 'the whole card opens the page, so no arrow');
    // The full details fill in the age rating and the running time.
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(inCard(find.text('PG-13')), findsOneWidget);
    expect(inCard(find.text('124 min')), findsOneWidget);

    await t.tap(inCard(find.byTooltip('Save to Library')));
    await t.pump(const Duration(milliseconds: 100));
    expect(store.watchLibrary().map((m) => m.id), ['tt9000001']);
    expect(inCard(find.byTooltip('Remove from Library')), findsOneWidget);
  });

  testWidgets('the first card waits a second and a half while its preview already starts, and leaving first stops it', (t) async {
    expect(watchHoverDefault, const Duration(milliseconds: 1500));
    for (final old in [150, 500]) {
      expect(WatchLook.fromJson({'hover': old}).hoverAfter, watchHoverDefault, reason: 'an old default moves to the new one');
    }
    expect(WatchLook.fromJson({'hover': 1000}).hoverAfter, const Duration(seconds: 1));
    await boot(t);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1590, 1290));
    addTearDown(mouse.removePointer);

    await mouse.moveTo(t.getCenter(find.bySemanticsLabel('The Glass Orchard')));
    await t.pump(const Duration(milliseconds: 160));
    expect(find.byKey(_card), findsNothing, reason: '0.15 s is no longer enough');
    expect(deck.opens, isEmpty, reason: 'nothing plays from a pointer passing by');
    for (var i = 0; i < 7; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(_card), findsNothing);
    expect(deck.opens, [(_ready, previewFilmAt)], reason: 'the preview starts while the card waits');

    // Leaving before the card stops the preview, and no card comes.
    final stops = deck.stops;
    await mouse.moveTo(const Offset(1590, 1290));
    await t.pump(const Duration(milliseconds: 10));
    expect(deck.stops, greaterThan(stops));
    await t.pump(const Duration(milliseconds: 1600));
    expect(find.byKey(_card), findsNothing);
  });

  testWidgets('the card opens after a second and a half on the preview already started, the streams are asked the moment the pointer lands, and a sweep opens nothing', (t) async {
    await boot(t);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1590, 1290));
    addTearDown(mouse.removePointer);

    // Passing over one poster on the way to another opens nothing.
    await mouse.moveTo(t.getCenter(find.bySemanticsLabel('Ember Line')));
    await t.pump(const Duration(milliseconds: 80));
    expect(find.byKey(_card), findsNothing);

    await mouse.moveTo(t.getCenter(find.bySemanticsLabel('The Glass Orchard')));
    await t.pump(const Duration(milliseconds: 10));
    expect(asked, contains('movie/tt9000001.json'), reason: 'asked as the pointer lands, before the card');
    expect(find.byKey(_card), findsNothing);
    for (var i = 0; i < 14; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(_card), findsNothing);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(_card), findsOneWidget, reason: 'open a second and a half after the pointer rests');

    // The card takes over the preview its poster started: opened once, asked once.
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(deck.opens, [(_ready, previewFilmAt)]);
    expect(asked.where((a) => a == 'movie/tt9000001.json'), hasLength(1), reason: 'the warm-up and the card share one ask');
  });

  testWidgets('a series asks for its details and the episode it would play the moment the pointer lands', (t) async {
    await boot(t);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1590, 1290));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(t.getCenter(find.bySemanticsLabel('Northbound')));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(_card), findsNothing);
    expect(asked, ['series/tt9100001:1:1.json']);
    await t.pump(const Duration(milliseconds: 100));
    await preview(t);
    expect(deck.opens, [(_ready, previewEpisodeAt)]);
    expect(asked, hasLength(1));
  });

  testWidgets('the preview starts with the first ready stream, not waiting on a slow addon', (t) async {
    await boot(t, slow: true);
    await rest(t, 'The Glass Orchard');
    expect(asked, hasLength(2), reason: 'both addons were asked');
    expect(deck.opens, [(_ready, previewFilmAt)], reason: 'played well before the slow addon answered');
    await t.pump(_slowWait);
    await t.pump(const Duration(milliseconds: 100));
    expect(deck.opens, hasLength(1), reason: 'its late answer changes nothing');
  });

  testWidgets('the preview plays in the language the full player would choose', (t) async {
    await boot(t);
    final mouse = await rest(t, 'The Glass Orchard');
    await preview(t);
    expect(deck.languages.single?.code, deviceLanguage()?.code, reason: 'automatic: the device language');

    await mouse.moveTo(const Offset(1590, 1290));
    await t.pump(const Duration(milliseconds: 300));
    store.setPref(audioLanguagePref, 'fr');
    await rest(t, 'Ember Line', reuse: mouse);
    await preview(t);
    expect(deck.languages.last?.code, 'fr', reason: 'the Playback page');

    // A show's own choice, kept by the full player, comes first.
    await mouse.moveTo(const Offset(1590, 1290));
    await t.pump(const Duration(milliseconds: 300));
    store.setWatchPref(showAudioPref('tt9100001'), 'spa');
    await rest(t, 'Northbound', reuse: mouse);
    await preview(t);
    expect(deck.languages.last?.code, 'es');
  });

  testWidgets("the preview plays in the language the title was made in, over the person's own", (t) async {
    madeIn = 'German';
    await boot(t);
    store.setPref(audioLanguagePref, 'en');
    await rest(t, 'The Glass Orchard');
    await preview(t);
    expect(deck.languages.single?.code, 'de', reason: 'Dark plays in German');
  });

  test('a preview starts part way in, by share, so a short episode or a long film both skip the intro and stop well before the credits', () {
    expect(previewOf(const MetaPreview(id: 'tt1', type: 'movie', name: 'F'))?.at, previewFilmAt);
    expect(previewOf(const MetaPreview(id: 'tt2', type: 'series', name: 'S'), videoId: 'tt2:1:1')?.at, previewEpisodeAt);
    // A 24 minute anime episode: past a 4 minute cold open and opening song,
    // and its 30 seconds end long before the last 2 minutes of credits.
    const ep = Duration(minutes: 24);
    expect(ep * previewEpisodeAt, greaterThan(const Duration(minutes: 4)));
    expect(ep * previewEpisodeAt + previewLength, lessThan(ep - const Duration(minutes: 2)));
    // A 90 minute film starts well past its opening titles.
    expect(const Duration(minutes: 90) * previewFilmAt, greaterThan(const Duration(minutes: 20)));
  });

  test("a title's own language: from its details, a name or a code, and Japanese for an anime", () {
    Meta made(String? language, {String id = 'tt1', List<String> genres = const []}) => Meta(id: id, type: 'series', name: 'X', language: language, genres: genres);
    expect(titleLanguage(made('German'))?.code, 'de');
    expect(titleLanguage(made('ja'))?.code, 'ja');
    expect(titleLanguage(made('Korean, English'))?.code, 'ko');
    expect(titleLanguage(made(null, genres: ['Anime']))?.code, 'ja');
    expect(titleLanguage(const MetaPreview(id: 'kitsu:1', type: 'series', name: 'Y'))?.code, 'ja', reason: 'an anime addon\'s own id');
    expect(titleLanguage(made(null)), isNull, reason: 'unknown leaves the person\'s own choice');
  });

  testWidgets('a mouse drag on the card moves the row under it and never opens the title', (t) async {
    final router = await boot(t);
    // A narrow window, so the row has more posters than fit.
    t.view.physicalSize = const Size(560, 1300);
    await t.pump(const Duration(milliseconds: 300));
    final row = t.state<ScrollableState>(find.ancestor(of: find.bySemanticsLabel('The Glass Orchard'), matching: find.byType(Scrollable)).first).position;
    await rest(t, 'The Glass Orchard');
    expect(row.maxScrollExtent, greaterThan(0), reason: 'the row has more to show');
    final g = await t.startGesture(t.getCenter(find.byKey(_card)), kind: PointerDeviceKind.mouse);
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(-30, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(row.pixels, greaterThan(100), reason: 'the row follows the mouse');
    await g.up();
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byKey(_card), findsNothing, reason: 'the card closed with the drag');
    expect(router.state.uri.path, isNot(startsWith('/watch/title')), reason: 'a drag never opens anything');
  });

  testWidgets('Play on the card goes the way Play goes everywhere', (t) async {
    final router = await boot(t);
    await rest(t, 'The Glass Orchard');
    await t.tap(inCard(find.text('Play')));
    await t.pump(const Duration(milliseconds: 100));
    expect(router.state.uri.toString(), startsWith('/watch/go/'));
    expect(router.state.uri.path, '/watch/go/movie/tt9000001');
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(_card), findsNothing, reason: 'the card closes as the player page opens');
  });

  testWidgets('the preview plays only the ready debrid stream, muted, part way in, clear of the intro and credits, and the sound key unmutes', (t) async {
    await boot(t);
    final mouse = await rest(t, 'The Glass Orchard');
    await preview(t);
    expect(asked, ['movie/tt9000001.json']);
    expect(deck.opens, [(_ready, previewFilmAt)], reason: 'never the one still to fetch, never the torrent');
    expect(deck.sound, isFalse, reason: 'muted at first');
    expect(find.byKey(const ValueKey('watch preview picture')), findsOneWidget);
    expect(inCard(find.byTooltip('Sound on')), findsNothing, reason: 'no sound key before the picture moves');

    deck.show();
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 600));
    expect(inCard(find.text('HD')), findsOneWidget, reason: 'the ready stream said 1080p');
    await t.tap(inCard(find.byTooltip('Sound on')));
    await t.pump(const Duration(milliseconds: 100));
    expect(deck.sound, isTrue);
    expect(inCard(find.byTooltip('Mute')), findsOneWidget);
    await t.tap(inCard(find.byTooltip('Mute')));
    await t.pump(const Duration(milliseconds: 100));
    expect(deck.sound, isFalse);
    await t.tap(inCard(find.byTooltip('Sound on')));
    await t.pump(const Duration(milliseconds: 100));

    // Leaving the card stops the preview at once.
    final stops = deck.stops;
    await mouse.moveTo(const Offset(1590, 1290));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(_card), findsNothing);
    expect(deck.stops, greaterThan(stops));
    expect(watchPreviews.owner, 0);

    // The sound stays on for the rest of the session.
    await rest(t, 'Ember Line', reuse: mouse);
    await preview(t);
    expect(deck.opens, hasLength(2));
    expect(deck.sound, isTrue);
  });

  testWidgets('with no ready stream the card keeps its picture and plays nothing', (t) async {
    streams = {
      'streams': [
        {'name': 'Test 2160p', 'description': 'Glass.Orchard.2025.2160p', 'url': 'https://cdn.example.test/fetch-first/token'},
        {'name': '[TB⚡] Test 1080p', 'description': 'Glass.Orchard.2025.1080p', 'infoHash': 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678'},
        {'name': '[RD download] Test 720p', 'description': 'Glass.Orchard.2025.720p', 'url': 'https://cdn.example.test/later/token'},
      ],
    };
    await boot(t);
    await rest(t, 'The Glass Orchard');
    await preview(t);
    await t.pump(previewWaitMost);
    expect(asked, isNotEmpty);
    expect(deck.opens, isEmpty);
    expect(find.byKey(const ValueKey('watch preview picture')), findsNothing);
    expect(inCard(find.byTooltip('Sound on')), findsNothing);
    expect(find.byKey(_card), findsOneWidget, reason: 'nothing said about a missing preview');
  });

  testWidgets("a series previews the episode Play starts, a little after its intro, and Play says which", (t) async {
    final router = await boot(t);
    await rest(t, 'Northbound');
    await preview(t);
    expect(inCard(find.text('Play S1 E1')), findsOneWidget);
    expect(inCard(find.text('2 Seasons')), findsOneWidget);
    expect(asked, ['series/tt9100001:1:1.json']);
    expect(deck.opens, [(_ready, previewEpisodeAt)]);
    await t.tap(inCard(find.text('Play S1 E1')));
    await t.pump(const Duration(milliseconds: 100));
    expect(router.state.uri.toString(), startsWith('/watch/go/series/tt9100001'));
    expect(router.state.uri.queryParameters['video'], 'tt9100001:1:1');
  });

  testWidgets('the full player opening stops the preview', (t) async {
    await boot(t);
    await rest(t, 'The Glass Orchard');
    await preview(t);
    deck.show();
    await t.pump(const Duration(milliseconds: 100));
    final stops = deck.stops;
    playerOnTop = true;
    await t.pump(const Duration(milliseconds: 600));
    expect(deck.stops, greaterThan(stops));
    expect(watchPreviews.owner, 0);
  });

  testWidgets('a preview fades back to the picture after its 30 s', (t) async {
    await boot(t);
    await rest(t, 'The Glass Orchard');
    await preview(t);
    deck.show();
    await t.pump(const Duration(milliseconds: 100));
    expect(watchPreviews.showing(watchPreviews.owner), isTrue);
    final stops = deck.stops;
    await t.pump(previewLength);
    await t.pump(const Duration(milliseconds: 700));
    expect(deck.stops, greaterThan(stops), reason: 'the stream goes once the picture is back');
    expect(find.byKey(_card), findsOneWidget);
  });

  testWidgets('on a TV the banner shows the fuller facts and plays the preview once focus rests', (t) async {
    await boot(t, tv: true);
    expect(find.text('Play'), findsNothing, reason: 'no hover card and no keys on a TV banner');
    await t.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.descendant(of: find.byKey(const ValueKey('watch hero')), matching: find.text('IMDb')), findsOneWidget);
    expect(deck.opens, [(_ready, previewFilmAt)]);
    expect(deck.sound, isFalse);
  });
  test('a preview takes only a ready web link that needs nothing more', () {
    List<StreamGroup> one(Map<String, Object> s) => [
      StreamGroup(
        addonId: 1,
        addonName: 'Test',
        streams: parseStreams(
          {
            'streams': [s],
          },
          addonId: 1,
          addonName: 'Test',
        ),
      ),
    ];
    const prefs = StreamPrefs();
    expect(previewStream(one({'name': '[TB⚡] 1080p', 'url': _ready}), prefs)?.url, _ready);
    expect(previewStream(one({'name': '1080p', 'url': _ready}), prefs), isNull, reason: 'not ready');
    expect(previewStream(one({'name': '[TB⚡] 1080p', 'infoHash': 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678'}), prefs), isNull, reason: 'a torrent');
    expect(previewStream(one({'name': '[TB⚡] 1080p', 'url': 'magnet:?xt=urn:btih:a1b2'}), prefs), isNull, reason: 'not a web link');
    expect(
      previewStream(
        one({
          'name': '[TB⚡] 1080p',
          'url': _ready,
          'behaviorHints': {
            'proxyHeaders': {
              'request': {'Referer': 'https://x.example.test'},
            },
          },
        }),
        prefs,
      ),
      isNull,
      reason: 'needs headers of its own',
    );
  });

  testWidgets('the preview player is made when a page opens, and a PC keeps it after the page closes', (t) async {
    var made = 0;
    makePreviewDeck = () {
      made++;
      return deck;
    };
    watchPreviews.hold();
    expect((made, watchPreviews.deck), (1, deck), reason: 'ready before any hover');
    expect(watchPreviews.playing(1), isFalse, reason: 'nothing found yet, so no picture is shown');
    watchPreviews.letGo();
    await t.pump();
    expect(watchPreviews.deck, deck, reason: 'kept for the next visit');
    watchPreviews.hold();
    expect(made, 1, reason: 'made once');
    watchPreviews.letGo();
    await t.pump();
  });

  test('a preview plays only a file named for the title, never another show of the same word', () {
    WatchStream s(String desc, {String? file}) => parseStreams(
      {
        'streams': [
          {
            'name': '[TB⚡] 720p',
            'description': desc,
            'url': 'https://cdn.example.test/${desc.hashCode}/token',
            if (file != null) 'behaviorHints': {'filename': file},
          },
        ],
      },
      addonId: 1,
      addonName: 'Test',
    ).single;
    List<StreamGroup> of(List<WatchStream> all) => [StreamGroup(addonId: 1, addonName: 'Test', streams: all)];
    const prefs = StreamPrefs();
    final other = s('Lantern.Hollow.Nocturne.S01E01.720p\n💾 300 MB');
    final right = s('Nocturne.2025.S01E01.1080p\n💾 2 GB');
    final sample = s('Nocturne.2025.S01E01.720p.sample\n💾 20 MB');
    expect(releaseNames(other, 'Nocturne'), ReleaseName.mentions);
    expect(releaseNames(right, 'Nocturne'), ReleaseName.starts);
    expect(previewStream(of([other, right, sample]), prefs, title: 'Nocturne'), right, reason: 'not the smaller file of another show, nor a sample');
    expect(previewStream(of([other]), prefs, title: 'Nocturne'), isNull, reason: 'no preview rather than the wrong show');
    expect(previewStream(of([s('Paper.Kites.2019.720p')]), prefs, title: 'Nocturne'), isNull);
    expect(releaseNames(s('[SubsPlease] Nocturne - 01 (720p)'), 'Nocturne'), ReleaseName.starts, reason: 'a group tag is not the name');
    expect(releaseNames(s('The.Glass.Orchard.2025.720p'), 'The Glass Orchard'), ReleaseName.starts);
    expect(releaseNames(s('Glass.Orchard.2025.720p'), 'The Glass Orchard'), ReleaseName.starts, reason: 'with or without "The"');
    expect(releaseNames(s('Some note', file: 'Nocturne.S01E01.mkv'), 'Nocturne'), ReleaseName.starts, reason: 'the file name counts first');
    expect(releaseNames(s(''), 'Nocturne'), ReleaseName.unsaid);
    expect(previewStream(of([s('')]), prefs, title: 'Nocturne'), isNotNull, reason: 'a file with no name to judge by still previews');
  });

  test('a preview takes a ready 720p first, then the lighter 1080p, and 4K only when nothing else is ready', () {
    WatchStream s(String name, String desc, String url) => parseStreams(
      {
        'streams': [
          {'name': name, 'description': desc, 'url': url},
        ],
      },
      addonId: 1,
      addonName: 'Test',
    ).single;
    List<StreamGroup> of(List<WatchStream> all) => [StreamGroup(addonId: 1, addonName: 'Test', streams: all)];
    final uhd = s('[TB⚡] 2160p', 'Orchard.2160p.REMUX\n💾 61 GB', 'https://cdn.example.test/uhd/token');
    final remux = s('[TB⚡] 1080p', 'Orchard.1080p.REMUX\n💾 32 GB', 'https://cdn.example.test/remux/token');
    final light = s('[TB⚡] 1080p', 'Orchard.1080p.x265\n💾 4 GB', 'https://cdn.example.test/light/token');
    final sd = s('[TB⚡] 720p', 'Orchard.720p\n💾 1 GB', 'https://cdn.example.test/sd/token');
    const prefs = StreamPrefs();
    expect(bestStream([uhd, remux, light], prefs: prefs), uhd, reason: 'Play still starts the sharpest');
    expect(previewStream(of([uhd, remux, light]), prefs), light, reason: 'no 720p: the lighter 1080p, not 4K');
    expect(previewStream(of([uhd, remux, light, sd]), prefs), sd, reason: 'a small card starts sooner from 720p');
    expect(previewStream(of([uhd, sd]), prefs), sd, reason: 'anything at 720p or under before 4K');
    expect(previewStream(of([uhd]), prefs), uhd, reason: 'a title with only 4K ready still previews');
    expect(previewStream(of([uhd, light]), const StreamPrefs(maxQuality: 720)), isNull, reason: 'the person\'s own cap still holds');
  });
}
