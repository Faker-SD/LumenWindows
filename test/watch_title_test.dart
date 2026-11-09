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
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/watch_download_data.dart';
import 'package:vesper/core/downloads/downloader.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/highlights.dart' show openInBrowser;
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/screens/watch/watch_title_more.dart';
import 'package:vesper/ui/art.dart' show Strip0;
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/net_image.dart';
import 'package:vesper/ui/tv.dart';
import 'package:vesper/ui/watch_look.dart' show W0;

import 'quiet_store.dart';
import 'watch_fixtures.dart';

/// A show with a TMDB logo, backdrop and season posters, one place per season number.
const _artShow = {
  'meta': {
    'id': 'tt9100009',
    'type': 'series',
    'name': 'Harbor Lights',
    'logo': 'https://image.example.test/t/p/w500/harbor-logo.png',
    'background': 'https://image.example.test/t/p/w1280/harbor-bg.jpg',
    'poster': 'https://image.example.test/t/p/w342/harbor.jpg',
    'app_extras': {
      'seasonPosters': [null, 'https://image.example.test/t/p/w342/harbor-s1.jpg', 'https://image.example.test/t/p/original/harbor-s2.jpg'],
    },
    'videos': [
      {'id': 'tt9100009:1:1', 'title': 'Low Water', 'season': 1, 'episode': 1},
      {'id': 'tt9100009:2:1', 'title': 'High Water', 'season': 2, 'episode': 1},
    ],
  },
};

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

const _show = '/watch/title/series/tt9100001';
const _movie = '/watch/title/movie/tt9000001';
const _rich = '/watch/title/movie/tt9000002';
final _down = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);

void main() {
  late Store store;
  late Directory dir;
  // The fake addon: down throws, slow waits first.
  var down = false;
  var slow = Duration.zero;

  setUp(() {
    down = false;
    slow = Duration.zero;
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) return _json(fakeManifest);
      if (slow > Duration.zero) await Future<void>.delayed(slow);
      if (down) throw const SocketException('down');
      if (path.endsWith('/meta/series/tt9100001.json')) return _json(fakeShowMeta);
      if (path.endsWith('/meta/movie/tt9000001.json')) return _json(fakeMovieMeta);
      if (path.endsWith('/meta/movie/tt9000002.json')) return _json(fakeRichMovieMeta);
      if (path.endsWith('/meta/series/tt9100009.json')) return _json(_artShow);
      return _json({'meta': null});
    });
  });
  tearDown(() => addonHttp = null);

  Future<GoRouter> boot(WidgetTester t, {bool tv = false, String at = _show, bool addon = true, Size window = const Size(1600, 900), double ratio = 1}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwt');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      if (addon) await s.addAddon('https://meta.example.test/k/manifest.json');
      // Play opens the streams page here; watch_go_test covers going straight to a stream.
      s.setWatchPref('watch.autoplay', 'off');
      return s;
    }))!;
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: at,
      routes: [
        ShellRoute(
          builder: (_, s, child) => Shell(path: s.uri.path, child: child),
          routes: [GoRoute(path: '/home', pageBuilder: (_, s) => shellPage(s, const Text('Vesper home')))],
        ),
        watchRoutes,
        watchGoRoute,
      ],
    );
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
      tvMode = null;
    });
    t.view.physicalSize = window * ratio;
    t.view.devicePixelRatio = ratio;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router, builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null)));
    await settle(t);
    return router;
  }

  testWidgets('a movie page shows its details', (t) async {
    await boot(t, at: _movie);
    for (final words in ['The Glass Orchard', 'Drama', 'Director: Wren Okafor', 'The last family on a fruit farm under a glass dome.']) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(find.text('2025'), findsWidgets);
    expect(find.text('2h 4m'), findsWidgets);
    expect(find.text('Season 1'), findsNothing, reason: 'a film has no seasons');
    expect(find.byTooltip('Trailer'), findsNothing, reason: 'this film has no trailer');
    expect(find.text('Trailers'), findsNothing);
    expect(find.text('Cast'), findsNothing, reason: 'this film names no cast');
    expect(find.text('Streams arrive in the next update'), findsNothing, reason: 'the phase 1 note is gone');
    await t.scrollUntilVisible(find.text('Movie details'), 200, scrollable: _down);
    expect(find.text('Runtime'), findsOneWidget);
    for (final none in ['Status', 'Certification', 'Origin country', 'Original language', 'Awards']) {
      expect(find.text(none), findsNothing, reason: 'only rows with a value: $none');
    }
  });

  testWidgets('a rich movie page shows its rating, cast, trailers and details as Nuvio does', (t) async {
    final opened = <String>[];
    watchOpenLink = (url) async => opened.add(url);
    addTearDown(() => watchOpenLink = openInBrowser);
    await boot(t, at: _rich);
    expect(find.text('2026'), findsOneWidget);
    expect(find.text('1h 33m'), findsOneWidget);
    expect(find.byKey(const ValueKey('watch certification')), findsOneWidget, reason: 'the rating sits in a box');
    expect(find.text('Crime • Science Fiction • Thriller'), findsOneWidget);
    expect(find.text('IMDb 6.8'), findsOneWidget);

    // Cast: a photo, or the initials on a dark circle, with the part below.
    await t.scrollUntilVisible(find.text('Marla Quist'), 200, scrollable: _down);
    expect(find.text('Cast'), findsOneWidget);
    expect(find.text('Detective Hale'), findsOneWidget);
    expect(find.text('Corin Vale'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is NetImage && w.url == 'https://image.example.test/t/p/w276_and_h350_face/marla.jpg'), findsOneWidget);
    expect(find.text('CV'), findsOneWidget, reason: 'no photo, so the initials');
    expect(find.ancestor(of: find.text('Corin Vale'), matching: find.byType(Strip0)), findsOneWidget, reason: 'a mouse can drag the row');

    // Trailers use the title's own picture, never one from YouTube.
    await t.scrollUntilVisible(find.text('Official trailer'), 200, scrollable: _down);
    expect(find.text('Trailers'), findsOneWidget);
    expect(find.text('Teaser'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is NetImage && w.url == 'https://image.example.test/t/p/w1280/ember-bg.jpg'), findsNWidgets(3), reason: 'the backdrop and both trailer cards');
    expect(find.byWidgetPredicate((w) => w is NetImage && (w.url.contains('youtube') || w.url.contains('ytimg'))), findsNothing);
    await t.ensureVisible(find.text('Teaser'));
    await t.pump();
    await t.tap(find.text('Teaser'));
    await t.pump();
    expect(opened, ['https://www.youtube.com/watch?v=tEaSeR00002']);

    await t.scrollUntilVisible(find.text('Awards'), 200, scrollable: _down);
    for (final (label, value) in [
      ('Status', 'Released'),
      ('Release info', 'Jan 16, 2026'),
      ('Runtime', '1h 33m'),
      ('Certification', 'R'),
      ('Origin country', 'United States'),
      ('Original language', 'English'),
      ('Awards', '2 wins & 5 nominations'),
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
      expect(find.text(value), findsWidgets, reason: value);
    }
    expect(find.text('Movie details'), findsOneWidget);
  });

  testWidgets("a movie's Download key queues it, then says it is on its way, then that it is kept", (t) async {
    downloadFreeSpace = (_) async => null;
    final router = await boot(t, at: _movie);
    await t.tap(find.byTooltip('Download'));
    await settle(t);
    expect(find.text('Downloading The Glass Orchard.'), findsOneWidget);
    expect(store.downloadOf('movie', 'tt9000001', 'tt9000001'), isNotNull, reason: 'in Downloads; this fake addon has no streams, so it stops there and says why');
    Downloader.of(store).pause(store.downloadOf('movie', 'tt9000001', 'tt9000001')!);
    store.updateDownload(store.downloadOf('movie', 'tt9000001', 'tt9000001')!, state: DownloadState.done, path: p.join(dir.path, 'film.mkv'));
    await settle(t);
    expect(find.byTooltip('Downloaded'), findsOneWidget);
    await t.tap(find.byTooltip('Downloaded'));
    await settle(t);
    expect(router.state.uri.path, '/watch/downloads');
  });

  testWidgets('Play opens the streams page, and Back returns', (t) async {
    final router = await boot(t, at: _movie);
    await t.tap(find.text('Play'));
    await settle(t);
    expect(router.state.uri.path, '/watch/streams/movie/tt9000001');
    expect(find.text('None of your addons has a stream for this yet.'), findsOneWidget, reason: 'the fake addon gives details only');
    await t.tap(find.byTooltip('Back').last);
    await settle(t);
    expect(router.state.uri.path, _movie);
  });

  testWidgets('a series page lists seasons with specials last', (t) async {
    await boot(t);
    for (final words in ['Northbound', '2 Seasons', 'IMDb 8.4', 'Creator: Ilse Marrow']) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(find.byTooltip('Trailer'), findsOneWidget);
    // The seasons and episodes sit below the first screen.
    await t.scrollUntilVisible(find.text('Cast'), 200, scrollable: _down);
    final x = [for (final s in ['Season 1', 'Season 2', 'Specials']) t.getTopLeft(find.text(s)).dx];
    expect(x[0] < x[1] && x[1] < x[2], isTrue, reason: 'in order, specials last: $x');
    expect(find.text('The Long Haul'), findsOneWidget);
    expect(find.text('White Miles'), findsOneWidget);
    expect(find.text('EPISODE 1'), findsOneWidget);
    expect(find.text('EPISODE 2'), findsOneWidget);
    expect(find.text('A storm closes the pass.'), findsOneWidget);
    expect(find.text('52m · Mar 3, 2026'), findsOneWidget);
    expect(find.text('Thaw'), findsNothing, reason: 'season 2 waits for its tab');

    expect(find.text('Drama • Thriller'), findsOneWidget);

    // Cast sits below the episodes, as round faces: initials when there are no photos.
    await t.scrollUntilVisible(find.text('Ada Brennick'), 200, scrollable: _down);
    expect(find.text('Tomas Ilves'), findsOneWidget);
    expect(find.text('AB'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Series details'), 200, scrollable: _down);
    expect(find.text('Trailer'), findsOneWidget, reason: 'the trailer card is named by its kind');
    expect(find.text('Runtime'), findsOneWidget);
    expect(find.text('Movie details'), findsNothing);
  });

  testWidgets('picking a season changes the episodes', (t) async {
    await boot(t);
    Future<void> pick(String s) async {
      await t.ensureVisible(find.text(s, skipOffstage: false));
      await t.pump();
      await t.tap(find.text(s));
      await t.pump(const Duration(milliseconds: 400));
    }

    await pick('Season 2');
    expect(find.text('Thaw', skipOffstage: false), findsOneWidget);
    expect(find.text('The Long Haul', skipOffstage: false), findsNothing);
    await pick('Specials');
    expect(find.text('Behind the Road', skipOffstage: false), findsOneWidget);
    expect(find.text('Thaw', skipOffstage: false), findsNothing);
  });

  testWidgets('with the network down the cached page still shows', (t) async {
    final router = await boot(t);
    expect(find.text('Northbound'), findsOneWidget);
    down = true;
    router.go('/home');
    await settle(t);
    router.go(_show);
    await settle(t);
    expect(find.text('Northbound'), findsOneWidget);
    expect(find.text('The Long Haul', skipOffstage: false), findsOneWidget);

    // A title never seen before says why it is empty.
    router.go(_movie);
    await settle(t);
    expect(find.text(addonFailure(AddonProblem.unreachable)), findsOneWidget);
  });

  testWidgets('while details load the page stays quiet, with no spinner', (t) async {
    slow = const Duration(seconds: 2);
    await boot(t);
    expect(find.text('Getting the details from your addons'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(find.text('Northbound'), findsOneWidget);
    expect(find.text('Getting the details from your addons'), findsNothing);
  });

  testWidgets('with no addon for it, it says so in plain words', (t) async {
    await boot(t, addon: false, at: _movie);
    expect(find.text('None of your addons has details for this title.'), findsOneWidget);
  });

  testWidgets('the back key leaves the page', (t) async {
    final router = await boot(t);
    await t.tap(find.byIcon(Icons.arrow_back_rounded));
    await settle(t);
    expect(router.state.uri.path, '/watch');

    router.push(_movie);
    await settle(t);
    expect(find.text('The Glass Orchard'), findsOneWidget);
    await t.tap(find.byIcon(Icons.arrow_back_rounded));
    await settle(t);
    expect(router.state.uri.path, '/watch', reason: 'a pushed page pops');
  });

  TextStyle styleOf(WidgetTester t, String text) => t.widget<Text>(find.text(text)).style!;

  testWidgets('at full screen the first screen holds the details and the seasons, at Nuvio sizes', (t) async {
    await boot(t, window: const Size(1920, 1080));
    // The seasons sit at the bottom of the first screen, with no scrolling.
    final tile = t.getRect(find.text('Season 1'));
    expect(tile.bottom, lessThanOrEqualTo(1080), reason: 'the seasons show without scrolling: $tile');
    expect(find.text('Seasons'), findsOneWidget);
    expect(styleOf(t, 'Seasons').fontSize, 26);
    expect(styleOf(t, 'Seasons').fontWeight, FontWeight.w700);
    // The hero ends about two thirds down, with Play near its bottom.
    final play = t.getRect(find.ancestor(of: find.text('Play'), matching: find.byType(SizedBox)).first);
    expect(play.height, 56);
    expect(play.bottom, inInclusiveRange(1080 * .5, 1080 * .7), reason: 'Play sits at the hero bottom: $play');
    expect(styleOf(t, 'Play').fontSize, 18);
    expect(t.getSize(find.byTooltip('Save to Library')), const Size(52, 52));
    for (final (text, size) in [('2 Seasons', 18.0), ('IMDb 8.4', 18.0), ('2026-', 18.0), ('Drama • Thriller', 16.0)]) {
      expect(styleOf(t, text).fontSize, size, reason: text);
    }
    expect(styleOf(t, '2 Seasons').fontWeight, FontWeight.w700);
    const about = 'Two brothers drive a failing freight line across the far north.';
    expect(styleOf(t, about).fontSize, 18);
    expect(styleOf(t, about).height, 1.45);
    expect(t.getSize(find.text(about)).width, lessThanOrEqualTo(640));
  });

  testWidgets('a film page with little below the hero barely scrolls, and never bounces', (t) async {
    await boot(t, at: _movie, window: const Size(1920, 1080));
    expect(styleOf(t, 'The Glass Orchard').fontSize, 56, reason: 'no logo, so the name in big letters');
    final s = t.state<ScrollableState>(_down);
    expect(s.position.maxScrollExtent, lessThan(40), reason: 'the page scrolls only as far as its content');
    expect(t.widget<Scrollable>(_down).physics, isA<ClampingScrollPhysics>());
  });

  testWidgets('a smaller window scales the details down and keeps them inside', (t) async {
    await boot(t, window: const Size(1100, 700));
    final name = styleOf(t, 'Northbound').fontSize!;
    expect(name, inExclusiveRange(40, 56));
    expect(t.getRect(find.text('Play')).bottom, lessThan(700));
    expect(t.getRect(find.text('Northbound')).top, greaterThan(W0.top + 48), reason: 'clear of the back key');
  });

  testWidgets('pictures are asked for big and decoded at the size they show', (t) async {
    await boot(t, at: '/watch/title/series/tt9100009', window: const Size(1920, 1080), ratio: 1.25);
    NetImage image(String url) => t.widget<NetImage>(find.byWidgetPredicate((w) => w is NetImage && w.url == url));
    final bg = image('https://image.example.test/t/p/original/harbor-bg.jpg');
    expect(bg.cacheWidth, greaterThanOrEqualTo(2400), reason: 'the backdrop decodes at the screen size');
    final logo = image('https://image.example.test/t/p/original/harbor-logo.png');
    expect(logo.cacheWidth == null || logo.cacheWidth! >= 560 * 1.25, isTrue, reason: 'cacheWidth ${logo.cacheWidth}');
    // Each season shows its own poster, at w500.
    for (final s in [1, 2]) {
      final tile = find.byKey(ValueKey('watch season tile $s'));
      final art = t.widget<NetImage>(find.descendant(of: tile, matching: find.byType(NetImage)));
      expect(art.url, 'https://image.example.test/t/p/w500/harbor-s$s.jpg');
      expect(art.cacheWidth, greaterThanOrEqualTo((t.getSize(tile).width * 1.25).floor()));
    }
    expect(t.getRect(find.byKey(const ValueKey('watch season tile 1'))).bottom, lessThanOrEqualTo(1080), reason: 'the tiles show on the first screen');
    expect(styleOf(t, 'Season 1').fontSize, 17);
  });

  testWidgets('once the page scrolls, a soft fade sits behind the back key', (t) async {
    await boot(t, window: const Size(1920, 1080));
    const fade = ValueKey('watch top fade');
    expect(find.byKey(fade), findsNothing);
    t.state<ScrollableState>(_down).position.jumpTo(300);
    await t.pump();
    expect(find.byKey(fade), findsOneWidget);
    expect(t.getRect(find.byKey(fade)).bottom, greaterThan(t.getRect(find.byIcon(Icons.arrow_back_rounded)).bottom));
  });

  testWidgets('TV focus starts on Play and Down reaches the season tabs then the episodes', (t) async {
    await boot(t, tv: true);
    String? at() => FocusManager.instance.primaryFocus?.debugLabel;
    expect(at(), 'watch play');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    expect(at(), isNot('watch play'), reason: 'Right reaches the trailer key');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(at(), 'watch play');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 300));
    expect(at(), 'watch season 1');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(milliseconds: 300));
    expect(at(), 'watch season 2');
    expect(find.text('Thaw', skipOffstage: false), findsOneWidget, reason: 'resting on a tab picks it');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump(const Duration(milliseconds: 300));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 300));
    expect(at(), 'watch episode tt9100001:1:1');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(milliseconds: 300));
    expect(at(), 'watch episode tt9100001:1:2');
    // Down picks what is under the card; this show's two faces sit under the first.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump(const Duration(milliseconds: 300));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 300));
    expect(at(), startsWith('watch cast '), reason: 'below the episodes comes the cast');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 300));
    expect(at(), 'watch trailer 0', reason: 'then the trailers');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump(const Duration(milliseconds: 300));
    expect(at(), startsWith('watch cast '));
  });
}

/// Lets the page fetch, paint and fade in.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
