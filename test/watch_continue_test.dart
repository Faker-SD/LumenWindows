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
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/watch_library_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/watch/watch_continue.dart' show watchContinueStylePref;
import 'package:vesper/screens/watch/watch_hero.dart' show watchSolidArt;
import 'package:vesper/screens/watch/watch_home_rows.dart' show watchPosterSize;
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/screens/watch/watch_streams_page.dart' show WatchStreamsPage;
import 'package:vesper/screens/watch/watch_title.dart' show WatchTitle;
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/net_image.dart' show NetImage;
import 'package:vesper/ui/tv.dart';
import 'package:vesper/ui/watch_look.dart' show WRound;

import 'quiet_store.dart';
import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

const _row = ValueKey('watch continue');
const _show = MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound', background: 'https://image.example.test/t/p/original/nb-bg.jpg');
const _film = MetaPreview(id: 'tt9000001', type: 'movie', name: 'The Glass Orchard');

const _min = 60 * 1000;
final _down = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);

void main() {
  late Store store;
  late Directory dir;

  setUp(() {
    clearStreamCache();
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) return _json(fakeManifest);
      if (path.endsWith('/catalog/movie/top.json')) return _json(fakeMovies);
      if (path.endsWith('/catalog/series/top.json')) return _json(fakeShows);
      if (path.endsWith('/meta/series/tt9100001.json')) return _json(fakeShowMeta);
      if (path.endsWith('/meta/movie/tt9000001.json')) return _json(fakeMovieMeta);
      return _json({'metas': <Object>[]});
    });
  });
  tearDown(() => addonHttp = null);

  Future<GoRouter> boot(WidgetTester t, {bool tv = false, String at = '/watch', void Function(Store s)? before, String? autoplay = 'off'}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwc');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://a.example.test/k/manifest.json');
      // These cover the streams page Play opens with autoplay off; watch_go_test covers the rest.
      if (autoplay != null) s.setWatchPref('watch.autoplay', autoplay);
      before?.call(s);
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
    await settle(t);
    return router;
  }

  void watched(Store s, MetaPreview m, String video, {required int min, int of = 52, String? label}) => s.saveWatchProgress(meta: m, videoId: video, posMs: min * _min, lenMs: of * _min, label: label);

  Finder inRow(String text) => find.descendant(of: find.byKey(_row), matching: find.text(text));

  group('Home', () {
    testWidgets('with nothing started there is no Continue watching row', (t) async {
      await boot(t);
      expect(find.text('Popular movies'), findsOneWidget);
      expect(find.text('Continue watching'), findsNothing);
    });

    testWidgets('Continue watching comes first and opens the streams for that episode', (t) async {
      final router = await boot(t, before: (s) => watched(s, _show, 'tt9100001:1:2', min: 10, label: 'S1 · E2'));
      expect(find.text('Continue watching'), findsOneWidget);
      expect(t.getTopLeft(find.text('Continue watching')).dy < t.getTopLeft(find.text('Popular movies')).dy, isTrue);
      expect(inRow('Northbound'), findsOneWidget);
      expect(inRow('S1 · E2 · 42m left'), findsOneWidget);
      expect(find.byKey(const ValueKey('watch continue bar tt9100001')), findsOneWidget, reason: 'how far it got, along the bottom');
      await t.tap(inRow('Northbound'));
      // The title's page goes under the streams, out of sight from its first frame.
      final title = find.byType(WatchTitle, skipOffstage: false);
      final titlePage = find.descendant(of: title, matching: find.byType(Offstage, skipOffstage: false)).first;
      for (var i = 0; i < 6; i++) {
        await t.pump();
        if (title.evaluate().isNotEmpty) expect(t.widget<Offstage>(titlePage).offstage, isTrue, reason: 'no flash of the title page, frame $i');
        if (i > 0) expect(find.byType(WatchStreamsPage), findsOneWidget, reason: 'the streams show straight away');
      }
      await settle(t);
      expect(title, findsOneWidget);
      expect(router.state.uri.path, '/watch/streams/series/tt9100001');
      expect(router.state.uri.queryParameters['video'], 'tt9100001:1:2');
      expect(t.widget<Offstage>(titlePage).offstage, isTrue);

      await t.tap(find.byWidgetPredicate((w) => w is WRound && w.tip == 'Back'));
      await settle(t);
      expect(router.state.uri.path, '/watch/title/series/tt9100001', reason: 'Back lands on the title page');
      expect(t.widget<Offstage>(titlePage).offstage, isFalse);
      expect(find.text('Seasons'), findsOneWidget);

      await t.tap(find.byWidgetPredicate((w) => w is WRound && w.tip == 'Back'));
      await settle(t);
      expect(router.state.uri.path, '/watch', reason: 'then Back comes home');
      expect(inRow('Northbound'), findsOneWidget);
    });

    testWidgets("a card shows the episode's own still, and never a cut-out", (t) async {
      final cutout = MetaPreview(id: _show.id, type: _show.type, name: _show.name, background: 'https://image.example.test/t/p/original/nb-art.png', poster: 'https://image.example.test/t/p/w500/nb-poster.jpg');
      const film = MetaPreview(id: 'tt9000001', type: 'movie', name: 'The Glass Orchard', background: 'https://image.example.test/t/p/original/go-art.PNG', poster: 'https://image.example.test/t/p/w500/go.jpg');
      await boot(
        t,
        before: (s) {
          watched(s, cutout, 'tt9100001:1:1', min: 10, label: 'S1 · E1');
          watched(s, film, 'tt9000001', min: 20, of: 120);
        },
      );
      String? picture(String name) {
        final card = find.ancestor(of: inRow(name), matching: find.byType(SizedBox)).first;
        final art = find.descendant(of: card, matching: find.byType(NetImage));
        return art.evaluate().isEmpty ? null : t.widget<NetImage>(art.first).url;
      }

      expect(picture('Northbound'), 'https://image.example.test/e1.jpg', reason: "the episode's still comes first");
      expect(picture('The Glass Orchard'), 'https://image.example.test/t/p/w342/go.jpg', reason: 'past a cut-out, the poster');
      expect(watchSolidArt('https://image.example.test/t/p/original/nb-art.png'), isNull, reason: 'a PNG is taken for a cut-out');
      expect(watchSolidArt('https://image.example.test/t/p/original/nb-bg.jpg'), isNotNull);
    });

    testWidgets('Look can turn the cards into posters like the rows below', (t) async {
      final show = MetaPreview(id: _show.id, type: _show.type, name: _show.name, background: _show.background, poster: 'https://image.example.test/t/p/w500/nb-poster.jpg');
      await boot(
        t,
        before: (s) {
          s.setWatchPref(watchContinueStylePref, 'poster');
          watched(s, show, 'tt9100001:1:1', min: 10, label: 'S1 · E1');
        },
      );
      final card = find.ancestor(of: inRow('Northbound'), matching: find.byType(SizedBox)).first;
      final size = watchPosterSize(t.element(card));
      expect(
        t.getSize(find.descendant(of: card, matching: find.byType(AnimatedContainer)).first),
        size,
        reason: 'the same size as a poster below',
      );
      final art = find.descendant(of: card, matching: find.byType(NetImage));
      expect(t.widget<NetImage>(art.first).url, contains('nb-poster.jpg'), reason: 'the poster, not the episode still');
      expect(inRow('S1 · E1 · 42m left'), findsOneWidget);
    });

    testWidgets('a finished title is not in the row', (t) async {
      await boot(t, before: (s) => watched(s, _film, 'tt9000001', min: 120, of: 124));
      expect(find.text('Continue watching'), findsNothing);
    });

    testWidgets('right-click removes a title from Continue watching', (t) async {
      await boot(
        t,
        before: (s) {
          watched(s, _film, 'tt9000001', min: 30, of: 124);
          watched(s, _show, 'tt9100001:1:2', min: 10, label: 'S1 · E2');
        },
      );
      expect(inRow('The Glass Orchard'), findsOneWidget);
      await t.tap(inRow('The Glass Orchard'), buttons: kSecondaryButton);
      await settle(t);
      await t.tap(find.text('Remove from Continue watching'));
      await settle(t);
      expect(inRow('The Glass Orchard'), findsNothing);
      expect(inRow('Northbound'), findsOneWidget);
      expect([for (final w in store.continueWatching()) w.id], ['tt9100001']);
    });

    testWidgets('a finished episode stays in the row as the next one, which opens its streams', (t) async {
      final router = await boot(t, before: (s) => watched(s, _show, 'tt9100001:1:1', min: 51, label: 'S1 · E1'));
      expect(inRow('Northbound'), findsOneWidget);
      expect(inRow('S1 · E2 next'), findsOneWidget);
      expect(find.byKey(const ValueKey('watch continue bar tt9100001')), findsNothing, reason: 'not started, so no bar');
      expect(inRow('New episode'), findsNothing);
      await t.tap(inRow('Northbound'));
      await settle(t);
      expect(router.state.uri.path, '/watch/streams/series/tt9100001');
      expect(router.state.uri.queryParameters['video'], 'tt9100001:1:2');
    });

    testWidgets('an episode out since the last one was watched is marked new', (t) async {
      await boot(
        t,
        before: (s) {
          watched(s, _show, 'tt9100001:1:1', min: 51, label: 'S1 · E1');
          s.db.execute('UPDATE me.watch_progress SET at = ?', [DateTime.utc(2026, 3, 5).millisecondsSinceEpoch]);
        },
      );
      expect(inRow('New episode'), findsOneWidget);
    });

    testWidgets('a show whose last episode is finished leaves the row', (t) async {
      await boot(t, before: (s) => watched(s, _show, 'tt9100001:2:1', min: 51, label: 'S2 · E1'));
      expect(find.text('Continue watching'), findsNothing);
    });

    testWidgets('a card can be marked watched from its menu, and the show moves on', (t) async {
      await boot(t, before: (s) => watched(s, _show, 'tt9100001:1:1', min: 10, label: 'S1 · E1'));
      await t.tap(inRow('Northbound'), buttons: kSecondaryButton);
      await settle(t);
      await t.tap(find.text('Mark watched'));
      await settle(t);
      expect(store.watchedVideos('series', 'tt9100001'), {'tt9100001:1:1'});
      expect(inRow('S1 · E2 next'), findsOneWidget);
    });

    testWidgets('on a TV focus starts on the first Continue watching card', (t) async {
      await boot(t, tv: true, before: (s) => watched(s, _show, 'tt9100001:1:2', min: 10, label: 'S1 · E2'));
      await settle(t);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'watch continue first');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(t);
      expect(find.text('S1 · E2 · White Miles'), findsOneWidget, reason: 'OK opens its streams page');
      expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('watch play'), reason: 'the title page under it leaves focus alone');

      Future<void> back() async {
        await simulateKeyDownEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
        await simulateKeyUpEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
        await settle(t);
      }

      await back();
      expect(find.text('Seasons'), findsOneWidget, reason: 'Back lands on the title page');
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'watch play', reason: 'and the remote starts on Play');
      await back();
      expect(find.text('Continue watching'), findsOneWidget, reason: 'then Back comes home');
    });
  });

  group('Title page', () {
    testWidgets('a film with no progress says Play and opens its streams', (t) async {
      final router = await boot(t, at: '/watch/title/movie/tt9000001');
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Streams arrive in the next update'), findsNothing);
      await t.tap(find.text('Play'));
      await settle(t);
      expect(router.state.uri.path, '/watch/streams/movie/tt9000001');
    });

    testWidgets('a film with progress says Resume', (t) async {
      await boot(t, at: '/watch/title/movie/tt9000001', before: (s) => watched(s, _film, 'tt9000001', min: 30, of: 124));
      expect(find.text('Resume'), findsOneWidget);
    });

    testWidgets('a series with no progress plays S1E1', (t) async {
      final router = await boot(t, at: '/watch/title/series/tt9100001');
      expect(find.text('Play'), findsOneWidget);
      await t.tap(find.text('Play'));
      await settle(t);
      expect(router.state.uri.path, '/watch/streams/series/tt9100001');
      expect(router.state.uri.queryParameters['video'], 'tt9100001:1:1');
    });

    testWidgets('a series part way through says Resume S1E2', (t) async {
      final router = await boot(t, at: '/watch/title/series/tt9100001', before: (s) => watched(s, _show, 'tt9100001:1:2', min: 10));
      expect(find.text('Resume S1E2'), findsOneWidget);
      await t.tap(find.text('Resume S1E2'));
      await settle(t);
      expect(router.state.uri.queryParameters['video'], 'tt9100001:1:2');
    });

    testWidgets('a finished episode moves Play on to the next one', (t) async {
      final router = await boot(t, at: '/watch/title/series/tt9100001', before: (s) => watched(s, _show, 'tt9100001:1:1', min: 51));
      expect(find.text('Play S1E2', skipOffstage: false), findsOneWidget);
      await t.tap(find.text('Play S1E2'));
      await settle(t);
      expect(router.state.uri.queryParameters['video'], 'tt9100001:1:2');
    });

    testWidgets('an episode with progress shows a bar, and tapping an episode opens its streams', (t) async {
      final router = await boot(t, at: '/watch/title/series/tt9100001', before: (s) => watched(s, _show, 'tt9100001:1:2', min: 10));
      await t.scrollUntilVisible(find.text('Cast'), 200, scrollable: _down);
      expect(find.byKey(const ValueKey('watch episode bar tt9100001:1:2')), findsOneWidget);
      expect(find.byKey(const ValueKey('watch episode bar tt9100001:1:1')), findsNothing);
      await t.tap(find.text('The Long Haul'));
      await settle(t);
      expect(router.state.uri.path, '/watch/streams/series/tt9100001');
      expect(router.state.uri.queryParameters['video'], 'tt9100001:1:1');
      expect(router.canPop(), isTrue);
    });

    testWidgets('Save to Library is a round key that saves and unsaves', (t) async {
      await boot(t, at: '/watch/title/movie/tt9000001');
      await t.tap(find.byTooltip('Save to Library'));
      await settle(t);
      expect(store.inLibrary('movie', 'tt9000001'), isTrue);
      expect(store.watchLibrary().single.releaseInfo, '2025');
      await t.tap(find.byTooltip('Remove from Library'));
      await settle(t);
      expect(store.inLibrary('movie', 'tt9000001'), isFalse);
    });

    testWidgets('a film is marked watched and unwatched by its round key', (t) async {
      await boot(t, at: '/watch/title/movie/tt9000001', before: (s) => watched(s, _film, 'tt9000001', min: 30, of: 124));
      expect(find.text('Resume'), findsOneWidget);
      expect(find.byTooltip('Shuffle'), findsNothing, reason: 'only a series shuffles');
      await t.tap(find.byTooltip('Mark watched'));
      await settle(t);
      expect(store.watchedVideos('movie', 'tt9000001'), {'tt9000001'});
      expect(find.text('Play'), findsOneWidget);
      await t.tap(find.byTooltip('Mark unwatched'));
      await settle(t);
      expect(store.watchedVideos('movie', 'tt9000001'), isEmpty);
    });

    testWidgets('Shuffle opens the streams of one of the episodes', (t) async {
      final router = await boot(t, at: '/watch/title/series/tt9100001');
      await t.tap(find.byTooltip('Shuffle'));
      await settle(t);
      expect(router.state.uri.path, '/watch/streams/series/tt9100001');
      expect(['tt9100001:1:1', 'tt9100001:1:2', 'tt9100001:2:1'], contains(router.state.uri.queryParameters['video']), reason: 'never a special');
    });

    testWidgets('an episode menu marks it, up to it, or its season, and Play moves on', (t) async {
      await boot(t, at: '/watch/title/series/tt9100001');
      await t.scrollUntilVisible(find.text('Cast'), 200, scrollable: _down);
      await t.tap(find.text('White Miles'), buttons: kSecondaryButton);
      await settle(t);
      expect(find.text('Mark watched'), findsOneWidget);
      expect(find.text('Mark season watched'), findsOneWidget);
      await t.tap(find.text('Mark watched up to here'));
      await settle(t);
      expect(store.watchedVideos('series', 'tt9100001'), {'tt9100001:1:1', 'tt9100001:1:2'});
      expect(find.byKey(const ValueKey('watch episode watched tt9100001:1:1')), findsOneWidget);
      expect(find.byKey(const ValueKey('watch episode watched tt9100001:1:2')), findsOneWidget);
      // Season 2 is not out yet in the made-up details, so Play is never offered it.
      expect(find.text('Play S2E1', skipOffstage: false), findsNothing);

      await t.tap(find.text('The Long Haul'), buttons: kSecondaryButton);
      await settle(t);
      expect(find.text('Mark season unwatched'), findsOneWidget, reason: 'the whole season is watched');
      await t.tap(find.text('Mark unwatched'));
      await settle(t);
      expect(find.byKey(const ValueKey('watch episode watched tt9100001:1:1')), findsNothing);
      expect(find.text('Play S1E1', skipOffstage: false), findsOneWidget, reason: 'the one left that is out');

      await t.tap(find.text('The Long Haul'), buttons: kSecondaryButton);
      await settle(t);
      await t.tap(find.text('Mark season watched'));
      await settle(t);
      expect(store.watchedVideos('series', 'tt9100001'), {'tt9100001:1:1', 'tt9100001:1:2'});
    });

    testWidgets('a series round key marks the season in view', (t) async {
      await boot(t, at: '/watch/title/series/tt9100001');
      await t.tap(find.byTooltip('Watched'));
      await settle(t);
      await t.tap(find.text('Mark season 1 watched'));
      await settle(t);
      expect(store.watchedVideos('series', 'tt9100001'), {'tt9100001:1:1', 'tt9100001:1:2'});
      await t.tap(find.byTooltip('Watched'));
      await settle(t);
      await t.tap(find.text('Mark season 1 unwatched'));
      await settle(t);
      expect(store.watchedVideos('series', 'tt9100001'), isEmpty);
    });

    testWidgets('on a TV the menu key opens an episode menu', (t) async {
      await boot(t, tv: true, at: '/watch/title/series/tt9100001');
      final ep = find.byWidgetPredicate((w) => w is Focus && w.focusNode?.debugLabel == 'watch episode tt9100001:1:1', skipOffstage: false);
      expect(ep, findsWidgets);
      FocusManager.instance.primaryFocus?.unfocus();
      (t.widget(ep.first) as Focus).focusNode!.requestFocus();
      await settle(t);
      await t.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await settle(t);
      expect(find.text('Mark watched up to here'), findsOneWidget);
    });
  });
}

/// Lets the page fetch, paint and fade in.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
