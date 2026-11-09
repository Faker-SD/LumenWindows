import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/addon_client.dart';
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/vesper_catalog.dart';
import 'package:vesper/core/addons/watch_cast.dart';
import 'package:vesper/core/addons/watch_streams.dart' show clearStreamCache;
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/cast_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/watch/watch_cast.dart';
import 'package:vesper/screens/watch/watch_play_args.dart';
import 'package:vesper/screens/watch/watch_player.dart';
import 'package:vesper/screens/watch/watch_player_cards.dart';
import 'package:vesper/screens/watch/watch_player_deck.dart';
import 'package:vesper/screens/watch/watch_routes.dart' show watchPlayRoute;
import 'package:vesper/screens/highlights.dart' show openInBrowser;
import 'package:vesper/screens/watch/watch_title_more.dart' show watchOpenLink;
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';
import 'watch_fake_deck.dart';
import 'watch_fixtures.dart';

// Who is in an episode or film, from TMDB, on the player's pause screen. Every
// person and title here is made up, and no real key or network is used.

const _key = 'fakekey0123456789';

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _person(int id, String name, {String? character, String? photo, int? order}) => {'id': id, 'name': name, 'character': ?character, 'profile_path': ?photo, 'order': ?order};

// An episode's credits: five regulars, out of order, and two guests.
final _episodeCredits = {
  'id': 501,
  'cast': [
    _person(1, 'Ada Brook', character: 'Captain Rowe', photo: '/ada.jpg', order: 0),
    _person(3, 'Cy Dale', character: 'Mira', order: 2),
    _person(2, 'Bo Ash', character: 'Jonas', photo: '/bo.jpg', order: 1),
    _person(5, 'Eve Fenn', character: 'Doc', order: 4),
    _person(4, 'Dan Gale', character: '', order: 3),
  ],
  'guest_stars': [
    _person(7, 'Gus Hart', character: 'The Stranger', photo: '/gus.jpg', order: 1),
    _person(6, 'Fay Ives', character: 'Old Nan', order: 0),
    // Also a regular: shown once.
    _person(1, 'Ada Brook', character: 'Captain Rowe (voice)', order: 2),
    _person(8, '  ', character: 'Nobody'),
  ],
};

final _filmCredits = {
  'id': 900,
  'cast': [_person(11, 'Ivy Jones', character: 'Lena', photo: 'not a path', order: 1), _person(10, 'Hal Kerr', character: 'Tom', photo: '/hal.jpg', order: 0)],
};

const _genres = {
  'genres': [
    {'id': 18, 'name': 'Drama'},
  ],
};

void main() {
  group('reading TMDB credits', () {
    test('an episode leads with three regulars, then its guests, then the rest, each person once', () {
      final people = parseCast(_episodeCredits);
      expect(people.map((c) => c.name), ['Ada Brook', 'Bo Ash', 'Cy Dale', 'Fay Ives', 'Gus Hart', 'Dan Gale', 'Eve Fenn']);
      expect(people.first.character, 'Captain Rowe', reason: 'the regular, not the guest entry');
      expect(people.firstWhere((c) => c.name == 'Dan Gale').character, isNull, reason: 'an empty part is left out');
    });

    test('photos come from TMDB at a small size, and a missing or odd one is no photo', () {
      final people = parseCast(_episodeCredits);
      expect(people.first.photo, 'https://image.tmdb.org/t/p/w185/ada.jpg');
      expect(people.firstWhere((c) => c.name == 'Cy Dale').photo, isNull);
      final film = parseCast(_filmCredits);
      expect(film.map((c) => c.name), ['Hal Kerr', 'Ivy Jones']);
      expect(film.last.photo, isNull, reason: 'not an image path');
    });

    test('a reply that is not credits is no one', () {
      expect(parseCast(null), isEmpty);
      expect(parseCast('oops'), isEmpty);
      expect(parseCast({'cast': 'oops'}), isEmpty);
      expect(parseCast({'id': 1}), isEmpty);
    });

    test('at most twelve are kept', () {
      final many = {
        'cast': [for (var i = 0; i < 30; i++) _person(i, 'Person $i', order: i)],
      };
      expect(parseCast(many), hasLength(castKept));
    });
  });

  group('asking TMDB', () {
    final asked = <Uri>[];
    var findHits = <Object>[
      {'id': 77},
    ];
    setUp(() {
      asked.clear();
      findHits = [
        {'id': 77},
      ];
    });
    VesperCatalogClient client() => VesperCatalogClient(
      _key,
      client: MockClient((r) async {
        asked.add(r.url);
        if (r.url.path.endsWith('/find/tt9100001')) return _json({'tv_results': findHits, 'movie_results': []});
        if (r.url.path.endsWith('/find/tt9200002')) return _json({'movie_results': findHits, 'tv_results': []});
        if (r.url.path.endsWith('/tv/77/season/2/episode/5/credits')) return _json(_episodeCredits);
        if (r.url.path.endsWith('/movie/77/credits')) return _json(_filmCredits);
        return _json({}, 404);
      }),
    );

    test('an episode: its show is found by IMDb id, then the episode credits are asked; only ids leave', () async {
      final people = await castFor(client(), film: false, videoId: 'tt9100001:2:5');
      expect(people.map((c) => c.name).take(4), ['Ada Brook', 'Bo Ash', 'Cy Dale', 'Fay Ives']);
      expect(asked.map((u) => u.path), ['/3/find/tt9100001', '/3/tv/77/season/2/episode/5/credits']);
      for (final u in asked) {
        expect(u.queryParameters.keys.toSet().difference({'api_key', 'external_source'}), isEmpty, reason: '$u');
      }
    });

    test('a film asks the film credits', () async {
      final people = await castFor(client(), film: true, videoId: 'tt9200002');
      expect(people.map((c) => c.name), ['Hal Kerr', 'Ivy Jones']);
      expect(asked.last.path, '/3/movie/77/credits');
    });

    test('no match on TMDB, or an id that is not IMDb, is no one, with no credits asked', () async {
      findHits = [];
      expect(await castFor(client(), film: false, videoId: 'tt9100001:2:5'), isEmpty);
      expect(asked.map((u) => u.path), ['/3/find/tt9100001']);
      asked.clear();
      expect(await castFor(client(), film: false, videoId: 'kitsu:12:1'), isEmpty);
      expect(await castFor(client(), film: true, videoId: 'tmdb:55'), isEmpty);
      expect(asked, isEmpty);
    });
  });

  group('kept for the run', () {
    late Store s;
    late Directory dir;
    final asked = <String>[];
    var fail = false;

    setUp(() {
      asked.clear();
      fail = false;
      forgetWatchCast();
      forgetCatalogMemory();
      FlutterSecureStorage.setMockInitialValues({'tmdb-key': _key});
      dir = Directory.systemTemp.createTempSync('vcast');
      s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      final web = MockClient((r) async {
        final path = r.url.path;
        if (path.contains('/genre/')) return _json(_genres);
        asked.add(path);
        if (fail) return _json({}, 500);
        if (path.endsWith('/find/tt9100001')) {
          return _json({
            'tv_results': [
              {'id': 77},
            ],
          });
        }
        if (path.endsWith('/credits')) return _json(_episodeCredits);
        return _json({}, 404);
      });
      addonHttp = web;
      watchCastHttp = web;
      watchCastOn = true;
    });
    tearDown(() {
      addonHttp = null;
      watchCastHttp = null;
      watchCastOn = false;
      s.dispose();
      dir.deleteSync(recursive: true);
    });

    test('asked once, then from memory; nothing without Vesper Catalog', () async {
      expect(await s.watchCast(film: false, videoId: 'tt9100001:2:5'), isEmpty, reason: 'Vesper Catalog is not added');
      expect(asked, isEmpty);
      await s.addAddon(vesperCatalogLink);
      final first = await s.watchCast(film: false, videoId: 'tt9100001:2:5');
      expect(first.map((c) => c.name).first, 'Ada Brook');
      final calls = asked.length;
      final again = await s.watchCast(film: false, videoId: 'tt9100001:2:5');
      expect(again.length, first.length);
      expect(asked.length, calls, reason: 'kept for the run');
    });

    test('a failure says nothing, is not kept, and is asked again next time', () async {
      await s.addAddon(vesperCatalogLink);
      fail = true;
      expect(await s.watchCast(film: false, videoId: 'tt9100001:2:5'), isEmpty);
      fail = false;
      expect(await s.watchCast(film: false, videoId: 'tt9100001:2:5'), isNotEmpty);
    });

    test('off in tests unless a test turns it on', () async {
      await s.addAddon(vesperCatalogLink);
      watchCastOn = false;
      expect(await s.watchCast(film: false, videoId: 'tt9100001:2:5'), isEmpty);
      expect(asked, isEmpty);
    });
  });

  group('on screen', () {
    const people = [CastMember('Ada Brook', character: 'Captain Rowe'), CastMember('Bo Ash', character: 'Jonas'), CastMember('Fay Ives', character: 'Old Nan'), CastMember('Gus Hart')];

    Future<void> show(WidgetTester t, Widget w, {Size size = const Size(1920, 1080)}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(accentFrom(null)),
          home: Scaffold(body: w),
        ),
      );
      await t.pump(const Duration(seconds: 1));
    }

    testWidgets('the pause screen shows who is in this episode, with initials when there is no photo', (t) async {
      await show(
        t,
        const PauseScreen(
          name: 'Northbound',
          clock: '9:41 PM',
          about: 'Two brothers.',
          below: PauseCastRow(people: people, film: false),
        ),
      );
      expect(find.text('In this episode'), findsOneWidget);
      for (final words in ['Ada Brook', 'Captain Rowe', 'Bo Ash', 'Jonas', 'Fay Ives', 'Old Nan', 'Gus Hart', 'AB', 'GH']) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('a film says so, and a narrow window shows fewer people without overflowing', (t) async {
      final many = [for (var i = 0; i < 8; i++) CastMember('Person $i')];
      await show(
        t,
        PauseScreen(
          name: 'A Film',
          clock: '9:41 PM',
          below: PauseCastRow(people: many, film: true),
        ),
        size: const Size(800, 600),
      );
      expect(find.text('In this film'), findsOneWidget);
      expect(find.text('Person 0'), findsOneWidget);
      expect(find.text('Person 6'), findsNothing, reason: 'six at most');
      expect(t.takeException(), isNull);
    });

    testWidgets('the pause screen shows portrait cards, smaller in a short window, and never overflows', (t) async {
      final six = [for (var i = 0; i < 6; i++) CastMember('Person $i', character: 'Part $i')];
      const about = 'Two brothers drive north through a winter that will not end, and the town at the end of the road keeps a secret older than both of them, which the river gives back a piece at a time.';
      for (final size in const [Size(1920, 1080), Size(1280, 720), Size(1366, 768), Size(1024, 600), Size(800, 600)]) {
        await show(
          t,
          PauseScreen(name: 'Northbound', line: 'S1 · E3 · The Long Thaw', year: '2026', clock: '9:41 PM', about: about, below: PauseCastRow(people: six, film: false)),
          size: size,
        );
        expect(t.takeException(), isNull, reason: '$size');
        expect(find.text('Person 0'), findsOneWidget, reason: '$size');
        // A portrait: taller than wide, as Prime Video's.
        final face = t.getSize(find.ancestor(of: find.text('P0').first, matching: find.byType(Container)).first);
        expect(face.height, closeTo(face.width * castPhotoRatio, 0.5), reason: '$size');
        expect(face.width, size.height >= pauseCastTall ? 108 : 84, reason: '$size');
      }
    });

    testWidgets('the panel beside the controls fades with shown, and fits the window', (t) async {
      Widget side(bool shown) => Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: CastSide(people: people, film: false, shown: shown),
          ),
        ],
      );
      await show(t, side(true));
      expect(find.text('In this episode'), findsOneWidget);
      expect(find.text('Gus Hart'), findsOneWidget);
      double opacity() => t.widget<AnimatedOpacity>(find.descendant(of: find.byType(CastSide), matching: find.byType(AnimatedOpacity)).first).opacity;
      expect(opacity(), 1);
      await show(t, side(false));
      expect(opacity(), 0);
      await show(t, side(true), size: const Size(1200, 480));
      expect(find.text('In this episode'), findsNothing, reason: 'too short to sit between the bars');
    });

    testWidgets('clicking someone searches their name in the browser', (t) async {
      final opened = <String>[];
      watchOpenLink = (url) async => opened.add(url);
      addTearDown(() => watchOpenLink = openInBrowser);
      await show(t, Stack(children: [Positioned(left: 0, top: 0, bottom: 0, child: CastSide(people: people, film: false, shown: true))]));
      await t.tap(find.text('Gus Hart'));
      expect(opened, ['https://www.google.com/search?q=Gus+Hart']);
    });
  });

  group('in the player', () {
    late Store store;
    late Directory dir;
    FakeDeck? deck;

    setUp(() {
      forgetWatchCast();
      forgetCatalogMemory();
      clearStreamCache();
      makeWatchDeck = (_) => deck = FakeDeck();
      final web = MockClient((r) async {
        final path = Uri.decodeComponent(r.url.path);
        if (path.endsWith('/manifest.json')) return _json(fakeStreamManifest);
        if (path.contains('/genre/')) return _json(_genres);
        if (path.endsWith('/find/tt9100001')) {
          return _json({
            'tv_results': [
              {'id': 77},
            ],
          });
        }
        if (path.endsWith('/tv/77/season/1/episode/1/credits')) return _json(_episodeCredits);
        if (path.contains('/stream/')) return _json({'streams': []});
        return _json({}, 404);
      });
      addonHttp = web;
      watchCastHttp = web;
    });
    tearDown(() {
      makeWatchDeck = EngineDeck.new;
      addonHttp = null;
      watchCastHttp = null;
      watchCastOn = false;
    });

    testWidgets('paused, the controls show who is in it at the left, then the pause screen shows them', (t) async {
      FlutterSecureStorage.setMockInitialValues({'tmdb-key': _key});
      dir = Directory.systemTemp.createTempSync('vcastp');
      store = (await t.runAsync(() async {
        final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
        await s.addAddon('https://streams.example.test/k/manifest.json');
        await s.addAddon(vesperCatalogLink);
        return s;
      }))!;
      final router = GoRouter(
        initialLocation: '/start',
        routes: [
          GoRoute(
            path: '/start',
            builder: (_, _) => const Scaffold(body: Text('Start')),
          ),
          GoRoute(
            path: '/watch',
            builder: (_, _) => const Scaffold(body: Text('Movies home')),
          ),
          watchPlayRoute,
        ],
      );
      addTearDown(() async {
        router.dispose();
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() async => store.dispose());
        dir.deleteSync(recursive: true);
      });
      t.view.physicalSize = const Size(1920, 1080);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      watchCastOn = true;
      await t.pumpWidget(
        StoreScope(
          store: store,
          child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router),
        ),
      );
      final stream = parseStreams(
        {
          'streams': [
            {'name': 'Duck\n1080p', 'url': 'https://cdn.example.test/e1'},
          ],
        },
        addonId: 1,
        addonName: 'Test Streams',
      ).first;
      unawaited(
        router.push(
          '/watch/play',
          extra: WatchPlayArgs(meta: parseMeta(fakeShowMeta)!, videoId: 'tt9100001:1:1', stream: stream, label: 'S1 · E1', streams: [stream]),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 60));
        }
      }

      await settle();
      final d = deck!..play(const Duration(minutes: 5), const Duration(minutes: 50));
      // The keystore and TMDB's fake answers may need real time.
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await settle();
      double side() => t.widget<AnimatedOpacity>(find.descendant(of: find.byType(CastSide), matching: find.byType(AnimatedOpacity)).first).opacity;
      expect(side(), 0, reason: 'hidden while it plays');

      await d.togglePlay();
      await settle();
      expect(side(), 1, reason: 'paused with the controls up');
      expect(find.text('Captain Rowe'), findsOneWidget);
      // Drawn under the controls, so its shade never dims the keys or the title.
      final layers = t.widget<Stack>(find.ancestor(of: find.byType(CastSide), matching: find.byType(Stack)).first).children;
      expect(layers.indexWhere((w) => w is Positioned && w.child is CastSide), lessThan(layers.indexWhere((w) => w is AnimatedOpacity)));

      await t.pump(const Duration(seconds: 6));
      await settle();
      expect(find.text("You're watching"), findsOneWidget);
      expect(find.byType(PauseCastRow), findsOneWidget);
      expect(
        find.descendant(of: find.byType(PauseCastRow), matching: find.text('Fay Ives')),
        findsOneWidget,
        reason: 'a guest star',
      );
      expect(side(), 0, reason: 'the pause screen has them now');
      expect(t.takeException(), isNull);
    });
  });
}
