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
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/vesper_catalog_meta.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/highlights.dart' show openInBrowser;
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/screens/watch/watch_title_more.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/net_image.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

/// A show with one long season, so its row runs past the window.
final _longShow = {
  'meta': {
    'id': 'tt9100031',
    'type': 'series',
    'name': 'Far Shore',
    'videos': [
      for (var e = 1; e <= 12; e++) {'id': 'tt9100031:1:$e', 'title': 'Stop $e', 'season': 1, 'episode': e},
    ],
  },
};

/// A film as Vesper Catalog sends it: more wide pictures, and trailers with their kinds.
const _catalogFilm = {
  'meta': {
    'id': 'tt9000041',
    'type': 'movie',
    'name': 'Salt Bridge',
    'background': 'https://image.tmdb.org/t/p/original/main.jpg',
    'trailerStreams': [
      {'ytId': 'aaaaaaaaaa1', 'title': 'Official Trailer', 'kind': 'Trailer'},
      {'ytId': 'aaaaaaaaaa2', 'title': 'Final Look', 'kind': 'Teaser'},
      {'ytId': 'aaaaaaaaaa3', 'title': 'Official Trailer', 'kind': 'Trailer'},
    ],
    'app_extras': {
      'backdrops': ['https://image.tmdb.org/t/p/w780/one.jpg', 'https://image.tmdb.org/t/p/original/two.jpg', 'https://image.tmdb.org/t/p/original/main.jpg'],
    },
  },
};

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

final _down = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);

/// The sideways row holding [text].
ScrollPosition _rowOf(WidgetTester t, String text) =>
    t.state<ScrollableState>(find.ancestor(of: find.text(text), matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right)).first).position;

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late Store store;
  late Directory dir;
  var slow = Duration.zero;

  setUp(() {
    slow = Duration.zero;
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) return _json(fakeManifest);
      if (slow > Duration.zero) await Future<void>.delayed(slow);
      if (path.endsWith('/meta/series/tt9100031.json')) return _json(_longShow);
      if (path.endsWith('/meta/series/tt9100001.json')) return _json(fakeShowMeta);
      if (path.endsWith('/meta/movie/tt9000041.json')) return _json(_catalogFilm);
      if (path.endsWith('/meta/movie/tt9000001.json')) return _json(fakeMovieMeta);
      return _json({'meta': null});
    });
  });
  tearDown(() => addonHttp = null);

  Future<GoRouter> boot(WidgetTester t, String at) async {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwr');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://meta.example.test/k/manifest.json');
      return s;
    }))!;
    final router = GoRouter(initialLocation: at, routes: [watchRoutes]);
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
    });
    t.view.physicalSize = const Size(1600, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router)));
    await _settle(t);
    return router;
  }

  testWidgets('a mouse drags the episodes, and a drag never opens one, while a click does', (t) async {
    final router = await boot(t, '/watch/title/series/tt9100031');
    await t.scrollUntilVisible(find.text('Stop 1'), 200, scrollable: _down);
    await t.pump();
    final row = _rowOf(t, 'Stop 1');
    expect(row.maxScrollExtent, greaterThan(0), reason: 'twelve episodes run past the window');
    final g = await t.startGesture(t.getCenter(find.text('Stop 2')), kind: PointerDeviceKind.mouse);
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(-40, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await _settle(t);
    expect(row.pixels, closeTo(320, 1), reason: 'the row follows the mouse');
    expect(router.state.uri.path, '/watch/title/series/tt9100031', reason: 'letting go over a card opens nothing');

    await t.tap(find.text('Stop 4'), kind: PointerDeviceKind.mouse);
    await _settle(t);
    expect(router.state.uri.toString(), '/watch/go/series/tt9100031?video=tt9100031%3A1%3A4', reason: 'a click plays it');
  });

  testWidgets('the season tiles drag with a mouse too', (t) async {
    await boot(t, '/watch/title/series/tt9100001');
    await t.scrollUntilVisible(find.text('Season 1'), 200, scrollable: _down);
    expect(find.ancestor(of: find.text('Season 1'), matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right)), findsOneWidget);
    expect(find.ancestor(of: find.text('The Long Haul'), matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right)), findsOneWidget);
  });

  testWidgets('while a series loads, its seasons and episodes hold their places', (t) async {
    slow = const Duration(seconds: 2);
    await boot(t, '/watch/title/series/tt9100001');
    const waiting = ValueKey('watch episodes waiting');
    expect(find.byKey(waiting), findsOneWidget);
    final before = t.getTopLeft(find.text('Seasons'));
    await t.pump(const Duration(seconds: 2));
    await _settle(t);
    expect(find.byKey(waiting), findsNothing);
    expect(find.text('The Long Haul', skipOffstage: false), findsOneWidget);
    expect(t.getTopLeft(find.text('Seasons')).dx, before.dx, reason: 'the heading stays where it was');
  });

  testWidgets('a film loading shows no seasons', (t) async {
    slow = const Duration(seconds: 2);
    await boot(t, '/watch/title/movie/tt9000001');
    expect(find.byKey(const ValueKey('watch episodes waiting')), findsNothing);
    await t.pump(const Duration(seconds: 2));
    await _settle(t);
  });

  testWidgets('each trailer card has its own picture, its kind and a name of its own', (t) async {
    final opened = <String>[];
    watchOpenLink = (url) async => opened.add(url);
    addTearDown(() => watchOpenLink = openInBrowser);
    await boot(t, '/watch/title/movie/tt9000041');
    await t.scrollUntilVisible(find.text('Final Look'), 200, scrollable: _down);
    await t.pump();
    String? artOf(String name) {
      final card = find.ancestor(of: find.text(name), matching: find.byWidgetPredicate((w) => w is SizedBox && w.width == 260)).first;
      return t.widget<NetImage>(find.descendant(of: card, matching: find.byType(NetImage))).url;
    }

    // Two pictures besides the main one, at w780, going round for the third trailer.
    expect(artOf('Official Trailer 1'), 'https://image.tmdb.org/t/p/w780/one.jpg');
    expect(artOf('Final Look'), 'https://image.tmdb.org/t/p/w780/two.jpg');
    expect(artOf('Official Trailer 2'), 'https://image.tmdb.org/t/p/w780/one.jpg');
    expect(find.text('TEASER'), findsOneWidget, reason: 'a teaser says so');
    expect(find.text('TRAILER'), findsNWidgets(2));
    await t.tap(find.text('Final Look'));
    await t.pump();
    expect(opened, ['https://www.youtube.com/watch?v=aaaaaaaaaa2']);
  });

  group('trailer pictures', () {
    test('Vesper Catalog sends the other backdrops, textless first, at w780, never the main one', () {
      final d = {
        'title': 'Salt Bridge',
        'backdrop_path': '/main.jpg',
        'images': {
          'backdrops': [
            {'file_path': '/en-low.jpg', 'iso_639_1': 'en', 'vote_average': 3.0},
            {'file_path': '/main.jpg', 'iso_639_1': null, 'vote_average': 9.0},
            {'file_path': '/plain-low.jpg', 'iso_639_1': null, 'vote_average': 4.0},
            {'file_path': '/plain-high.jpg', 'iso_639_1': null, 'vote_average': 6.0},
            {'file_path': '/en-high.jpg', 'iso_639_1': 'en', 'vote_average': 7.0},
            {'file_path': 'https://elsewhere.test/x.jpg', 'iso_639_1': null},
          ],
        },
        'videos': {
          'results': [
            {'site': 'YouTube', 'key': 'tEaSeR00009', 'type': 'Teaser', 'official': true, 'name': 'First Look'},
            {'site': 'YouTube', 'key': 'tRaIlEr0009', 'type': 'Trailer', 'official': true, 'name': 'Official Trailer'},
          ],
        },
      };
      final meta = movieMeta('tt9000041', d, 'US');
      expect((meta['app_extras'] as Map)['backdrops'], [for (final n in ['plain-high', 'plain-low', 'en-high', 'en-low']) 'https://image.tmdb.org/t/p/w780/$n.jpg']);
      final m = parseMeta({'meta': meta})!;
      expect(m.pictures, hasLength(4));
      expect(m.trailerClips.map((c) => '${c.name}/${c.kind}'), ['Official Trailer/Trailer', 'First Look/Teaser']);
    });

    test('other addons keep the title picture on every card', () {
      final m = parseMeta(fakeRichMovieMeta)!;
      expect(m.pictures, isEmpty);
      expect(trailerArt(m, 2), ['https://image.example.test/t/p/w1280/ember-bg.jpg', 'https://image.example.test/t/p/w1280/ember-bg.jpg']);
    });

    test('repeated names get numbers, and a missing one takes its kind', () {
      const clips = [MetaTrailer('a', name: 'Trailer', kind: 'Trailer'), MetaTrailer('b', kind: 'Teaser'), MetaTrailer('c', name: 'Trailer'), MetaTrailer('d')];
      expect(trailerNames(clips), ['Trailer 1', 'Teaser', 'Trailer 2', 'Trailer 3']);
    });
  });
}
