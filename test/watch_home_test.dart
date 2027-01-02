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
import 'package:vesper/core/addons/watch_collections.dart';
import 'package:vesper/core/addons/watch_rows.dart';
import 'package:vesper/core/brain/sagas.dart';
import 'package:vesper/core/data/saga_data.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/look_data.dart';
import 'package:vesper/core/data/watch_look_data.dart';
import 'package:vesper/core/data/watch_library_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/watch/watch_hero.dart';
import 'package:vesper/screens/watch/watch_home_rows.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/screens/watch/watch_top_keys.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/net_image.dart' show NetImage;
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

const _hero = ValueKey('watch hero');

void main() {
  late Store store;
  late Directory dir;
  // What the fake addon answers, by the end of the asked path.
  late Map<String, Object> replies;
  late Set<String> dead;
  final asked = <String>[];

  Future<GoRouter> boot(WidgetTester t, {bool tv = false, bool addon = true, void Function()? before}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    replies = {'manifest.json': fakeManifest, 'catalog/movie/top.json': fakeMovies, 'catalog/series/top.json': fakeShows};
    dead = {};
    asked.clear();
    before?.call();
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      asked.add(path);
      for (final d in dead) {
        if (path.endsWith(d)) throw const SocketException('down');
      }
      for (final e in replies.entries) {
        if (path.endsWith('/${e.key}')) return _json(e.value);
      }
      return _json({'metas': <Object>[]});
    });
    dir = Directory.systemTemp.createTempSync('vwh');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      if (addon) await s.addAddon('https://a.example.test/k/manifest.json');
      return s;
    }))!;
    // the sagas' row aside: these look at the addons' own
    store.sagasShown = false;
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/watch',
      routes: [
        ShellRoute(
          builder: (_, s, child) => Shell(path: s.uri.path, child: child),
          routes: [GoRoute(path: '/home', pageBuilder: (_, s) => shellPage(s, const Text('Lumen home')))],
        ),
        watchRoutes,
      ],
    );
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
      addonHttp = null;
      tvMode = null;
    });
    // Tall enough for the banner and both rows on a PC.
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

  Finder inHero(String text) => find.descendant(of: find.byKey(_hero), matching: find.text(text));

  testWidgets('empty home offers to add an addon', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    final router = await boot(t, addon: false);
    expect(find.text('Add an addon to fill Movies & Shows. Paste its link on the Addons page.'), findsOneWidget);
    await t.tap(find.text('Add an addon'));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/watch/addons');
  });

  testWidgets("switching profile shows that profile's own Home", (t) async {
    await boot(t);
    expect(find.text('Popular movies'), findsOneWidget);
    store.switchProfile(store.createProfile('Sam')!);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Popular movies'), findsNothing);
    expect(find.text('Add an addon'), findsOneWidget, reason: 'Sam has no addons yet');
  });

  testWidgets('the sagas have a row of their own, one opens its page', (t) async {
    final router = await boot(t);
    WatchSagas.i.show(readSagas(jsonDecode(File('assets/sagas/sagas.json').readAsStringSync())));
    store.sagasShown = true;
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await t.ensureVisible(find.byKey(const ValueKey('saga star-wars')));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const ValueKey('saga star-wars')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/watch/saga/star-wars');
    expect(find.text('0 of 23 watched'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Library, Calendar and Sagas sit at the top beside Customize, and a right-click moves one to the left menu', (t) async {
    final router = await boot(t);
    for (final w in [1600.0, 820.0]) {
      t.view.physicalSize = Size(w, 900);
      await t.pump(const Duration(milliseconds: 400));
      expect(t.takeException(), isNull);
    }
    t.view.physicalSize = const Size(1600, 1300);
    await t.pump(const Duration(milliseconds: 400));
    final keys = find.byType(WatchTopKeys);
    final y = t.getCenter(find.text('Customize')).dy;
    for (final name in ['Library', 'Calendar', 'Sagas']) {
      expect(find.text(name), findsOneWidget, reason: name);
      expect(find.descendant(of: keys, matching: find.text(name)), findsOneWidget);
      expect(t.getCenter(find.text(name)).dy, closeTo(y, 1));
    }
    await t.tapAt(t.getCenter(find.text('Calendar')), buttons: kSecondaryButton);
    await t.pumpAndSettle(const Duration(milliseconds: 50), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3)).catchError((_) => 0);
    await t.tap(find.text('Put Calendar in the left menu'));
    await t.pump(const Duration(milliseconds: 400));
    expect(store.railMine, {'/watch/calendar'});
    expect(find.descendant(of: keys, matching: find.text('Calendar')), findsNothing);
    await t.tap(find.text('Library'));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/watch/library');
  });

  testWidgets('the look settings shape Home', (t) async {
    await boot(t);
    expect(find.byKey(_hero), findsOneWidget);
    final medium = t.getSize(find.bySemanticsLabel('Ember Line')).width;
    store.setWatchLook(store.watchLook.copyWith(banner: WBanner.off, posters: WPosterSize.large, names: true));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(_hero), findsNothing, reason: 'the banner is off');
    expect(find.text('Ember Line'), findsOneWidget, reason: 'names show under posters');
    final named = find.ancestor(of: find.text('Ember Line'), matching: find.byType(SizedBox)).first;
    expect(t.getSize(named).width, greaterThan(medium), reason: 'large posters');
  });

  testWidgets('an addon with streams but no lists says what is missing', (t) async {
    await boot(t, addon: false);
    replies['manifest.json'] = fakeStreamManifest;
    await t.runAsync(() => store.addAddon('https://s.example.test/k/manifest.json'));
    store.changed();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Test Streams gives streams'), findsOneWidget);
    expect(find.textContaining('lists of movies and series'), findsOneWidget);
    expect(find.text('Add an addon'), findsOneWidget);
  });

  testWidgets('a new profile opens Home with the starter addons in place', (t) async {
    watchStartersOn = true;
    addTearDown(() => watchStartersOn = false);
    await boot(t, addon: false);
    await t.pump(const Duration(milliseconds: 400));
    expect(store.watchAddons(), hasLength(2), reason: 'both starters, from the fake addon here');
    expect(find.text('Popular movies'), findsOneWidget);
  });

  testWidgets('rows from a fake addon show posters', (t) async {
    final router = await boot(t);
    expect(find.text('Popular movies'), findsOneWidget);
    expect(find.text('Popular series'), findsOneWidget);
    expect(find.text('New movies'), findsNothing, reason: 'that catalog needs a genre first');
    expect(find.bySemanticsLabel('Ember Line'), findsOneWidget);
    expect(find.bySemanticsLabel('Northbound'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Ember Line'));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/watch/title/movie/tt9000002');
  });

  testWidgets('with no TMDB key one card offers the starting collections, and sending it away is kept', (t) async {
    await boot(t);
    expect(find.text('Discover, Netflix, genres and decades'), findsOneWidget);
    expect(find.text('Platform Streaming'), findsNothing);
    await t.tap(find.byTooltip("Don't show this again"));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Discover, Netflix, genres and decades'), findsNothing);
    expect(store.watchPref('watch.start_note_off'), '1');
    expect(store.collectionsStarting, isTrue, reason: 'they still come with a key');
  });

  testWidgets('a collection shows its folders as cards, and a card opens its titles from every list', (t) async {
    final router = await boot(t);
    expect(find.text('Discover'), findsNothing, reason: 'the starting collections read Lumen Catalog, which is not here');
    store.setWatchCollections(const [
      WatchCollection(
        id: 'mine',
        title: 'My picks',
        folders: [
          CollectionFolder(
            id: 'both',
            title: 'Films and shows',
            color: '#203040',
            sources: [CollectionSource(addon: 'test.vesper.meta', type: 'movie', catalog: 'top'), CollectionSource(addon: 'test.vesper.meta', type: 'series', catalog: 'top')],
          ),
          CollectionFolder(id: 'gone', title: 'From an addon not here', sources: [CollectionSource(addon: 'not.here', type: 'movie', catalog: 'x')]),
        ],
      ),
    ]);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('My picks'), findsOneWidget);
    expect(find.bySemanticsLabel('Films and shows'), findsOneWidget);
    expect(find.bySemanticsLabel('From an addon not here'), findsNothing);
    await t.tap(find.bySemanticsLabel('Films and shows'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(router.state.uri.path, '/watch/collection/mine/both');
    expect(find.bySemanticsLabel('Ember Line'), findsOneWidget, reason: 'a film from the movie list');
    expect(find.bySemanticsLabel('Northbound'), findsOneWidget, reason: 'a show from the series list');
  });

  testWidgets('a failing row says why, and the others still fill', (t) async {
    await boot(t, before: () => dead.add('catalog/series/top.json'));
    expect(find.text(addonFailure(AddonProblem.unreachable)), findsOneWidget);
    expect(find.text('Popular series'), findsOneWidget, reason: 'the row keeps its name');
    expect(find.bySemanticsLabel('Northbound'), findsNothing);
    expect(find.bySemanticsLabel('Ember Line'), findsOneWidget);
  });

  testWidgets('the hero shows the first title, and Play opens it', (t) async {
    final router = await boot(t);
    expect(inHero('THE GLASS ORCHARD'), findsOneWidget);
    expect(inHero('IMDb'), findsOneWidget);
    expect(inHero('7.9'), findsOneWidget);
    expect(inHero('The last family on a fruit farm under a glass dome.'), findsOneWidget);
    expect(inHero('More info'), findsOneWidget);
    await t.tap(inHero('Play'));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/watch/title/movie/tt9000001');
  });

  testWidgets("the hero shows a title's own logo from its details when the list gave none, found while the one before shows", (t) async {
    const logo = 'https://image.tmdb.org/t/p/w500/ember-logo.png';
    await boot(t, before: () => replies['meta/movie/tt9000002.json'] = {'meta': {'id': 'tt9000002', 'type': 'movie', 'name': 'Ember Line', 'logo': logo}});
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    expect(asked.where((a) => a.endsWith('meta/movie/tt9000002.json')), hasLength(1), reason: 'Ember Line, next, is looked up while The Glass Orchard shows');
    expect(asked.where((a) => a.endsWith('meta/movie/tt9000001.json')), hasLength(1), reason: 'the one showing is asked for its running time and age rating, once');

    await t.pump(const Duration(seconds: 8));
    await settle();
    bool shows(String url) => find.descendant(of: find.byKey(_hero), matching: find.byWidgetPredicate((w) => w is NetImage && w.url == url)).evaluate().isNotEmpty;
    expect(shows(logo.replaceFirst('/w500/', '/original/')), isTrue, reason: 'its logo, at the size the title page uses, in place of the name in letters');
    expect(asked.where((a) => a.endsWith('meta/movie/tt9000002.json')), hasLength(1), reason: 'asked once');
  });

  testWidgets('the hero moves on every 8 s', (t) async {
    await boot(t);
    expect(inHero('THE GLASS ORCHARD'), findsOneWidget);
    await t.pump(const Duration(seconds: 8));
    await t.pump(const Duration(milliseconds: 500));
    expect(inHero('EMBER LINE'), findsOneWidget);
  });

  testWidgets('hovering a poster for a moment opens the card, leaving closes it', (t) async {
    final router = await boot(t);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1590, 1290));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(t.getCenter(find.bySemanticsLabel('Paper Saints')));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('watch hover card')), findsNothing, reason: 'not before the pointer rests');
    await t.pump(watchHoverDefault);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('watch hover card')), findsOneWidget);
    await mouse.moveTo(const Offset(1590, 1290));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('watch hover card')), findsNothing);

    // Open it again and follow it to the page.
    await mouse.moveTo(t.getCenter(find.bySemanticsLabel('Paper Saints')));
    await t.pump(watchHoverDefault);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const ValueKey('watch hover card')));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/watch/title/movie/tt9000004');
  });

  testWidgets('a row loads more at the end through skip', (t) async {
    await boot(
      t,
      before: () => replies['catalog/movie/top/skip=3.json'] = {
        'metas': [
          {'id': 'tt9000009', 'type': 'movie', 'name': 'Quiet Hours'},
          {'id': 'tt9000002', 'type': 'movie', 'name': 'Ember Line'},
        ],
      },
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(find.bySemanticsLabel('Quiet Hours'), findsOneWidget);
    expect(find.bySemanticsLabel('Ember Line'), findsOneWidget, reason: 'a title on two pages shows once');
    final pages = [
      for (final a in asked)
        if (a.contains('catalog/movie/top/')) a.split('/').last,
    ];
    expect(pages, ['skip=3.json', 'skip=5.json'], reason: 'still short after one page, and an empty page ends the row');
  });

  testWidgets('on TV the first poster takes focus and the banner follows it', (t) async {
    await boot(t, tv: true);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'watch first poster');
    expect(inHero('THE GLASS ORCHARD'), findsOneWidget);
    expect(inHero('Play'), findsNothing, reason: 'the TV banner has no keys');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(milliseconds: 100));
    expect(inHero('THE GLASS ORCHARD'), findsOneWidget, reason: 'it waits for focus to settle');
    await t.pump(const Duration(milliseconds: 450));
    await t.pump(const Duration(milliseconds: 500));
    expect(inHero('EMBER LINE'), findsOneWidget);
  });

  testWidgets('on TV a row shows names and years under posters and still fits the rows area', (t) async {
    await boot(t, tv: true);
    expect(store.watchLook.names, isTrue, reason: 'on by default');
    final row = find.byType(WatchRowView).first;
    expect(find.descendant(of: row, matching: find.text('Ember Line')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('2025')), findsWidgets);
    // Rows sit in the bottom 52% of the TV canvas, above 24 of padding.
    expect(t.getSize(row).height, lessThanOrEqualTo(tvCanvasHeight * 0.52 - 24));
  });

  for (final tv in [false, true]) {
    testWidgets('a full home fits the smallest and widest windows${tv ? ' on TV' : ''}', (t) async {
      await boot(t, tv: tv);
      for (final size in const [Size(667, 470), Size(800, 600), Size(3440, 1000)]) {
        t.view.physicalSize = size;
        await t.pump(const Duration(milliseconds: 400));
        expect(t.takeException(), isNull, reason: '$size');
      }
      if (tv) return;
      // The hover card on the small window, kept inside it.
      t.view.physicalSize = const Size(667, 470);
      await t.pump();
      await t.drag(find.byType(ListView).first, const Offset(0, -400));
      await t.pump(const Duration(milliseconds: 400));
      // the card about the starting collections is above the row
      await t.ensureVisible(find.bySemanticsLabel('The Glass Orchard'));
      await t.pump(const Duration(milliseconds: 400));
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(t.getCenter(find.bySemanticsLabel('The Glass Orchard')));
      await t.pump(watchHoverDefault);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('watch hover card')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  test('picture sizes swap only on TMDB-style links', () {
    expect(watchArt('https://image.example.test/t/p/w500/a.jpg'), 'https://image.example.test/t/p/w342/a.jpg');
    expect(watchArt('https://image.example.test/t/p/original/a.jpg', wide: true), 'https://image.example.test/t/p/w1280/a.jpg');
    expect(watchArt('https://image.example.test/original/a.jpg'), 'https://image.example.test/original/a.jpg');
    expect(watchArt('https://other.example.test/w500/a.jpg'), 'https://other.example.test/w500/a.jpg');
    expect(watchArt(null), isNull);
  });

  testWidgets('a loading row keeps the room its names will take', (t) async {
    await boot(t);
    store.setWatchLook(store.watchLook.copyWith(names: true));
    final catalog = AddonManifest.parse(fakeManifest)!.catalogs.first;
    final row = WatchRow(addonId: 1, addonName: 'Test Meta', catalog: catalog, loading: true);
    Future<double> height(List<MetaPreview> items) async {
      await t.pumpWidget(
        StoreScope(
          store: store,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: WatchRowView(key: ValueKey(items.length), row: row, items: items, side: 24, onOpen: (_) {}),
              ),
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      return t.getSize(find.byType(WatchRowView)).height;
    }

    final loading = await height(const []);
    final loaded = await height(parseMetas(fakeMovies));
    expect(loading, loaded, reason: 'nothing jumps when the posters arrive');
  });

  testWidgets("a row's name opens See all for that list, with no arrow beside it", (t) async {
    final router = await boot(t);
    expect(find.byTooltip('See all Popular movies'), findsNothing, reason: 'no round arrow by the name (the owner, 2026-11-11)');
    await t.tap(find.text('Popular movies'));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, matches(RegExp(r'^/watch/all/\d+/movie/top$')));
  });

  double rowTop(WidgetTester t, String title) => t.getTopLeft(find.text(title)).dy;

  testWidgets('right-click a row header to move it or hide it, kept for the profile', (t) async {
    await boot(t);
    expect(rowTop(t, 'Popular movies'), lessThan(rowTop(t, 'Popular series')));
    await t.tap(find.text('Popular movies'), buttons: kSecondaryButton);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Move up'), findsOneWidget);
    await t.tap(find.text('Move down'));
    await t.pump(const Duration(milliseconds: 400));
    expect(rowTop(t, 'Popular series'), lessThan(rowTop(t, 'Popular movies')));
    expect(store.homeRowChoices().first.title, 'Popular series');

    await t.tap(find.text('Popular series'), buttons: kSecondaryButton);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Hide row'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Popular series'), findsNothing);
    expect(store.homeRowChoices().first.hidden, isTrue);
  });

  testWidgets('right-click a poster to save it to Library or remove it', (t) async {
    await boot(t);
    await t.tap(find.bySemanticsLabel('Ember Line'), buttons: kSecondaryButton);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Save to Library'));
    await t.pump(const Duration(milliseconds: 400));
    expect(store.inLibrary('movie', 'tt9000002'), isTrue);
    expect(store.watchLibrary().single.name, 'Ember Line');
    await t.tap(find.bySemanticsLabel('Ember Line'), buttons: kSecondaryButton);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Remove from Library'));
    await t.pump(const Duration(milliseconds: 400));
    expect(store.inLibrary('movie', 'tt9000002'), isFalse);
  });

  testWidgets('on TV the menu key opens the poster menu', (t) async {
    await boot(t, tv: true);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'watch first poster');
    await t.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Save to Library'), findsOneWidget);
    // The round arrow by the row's name, and its row menu, are gone (the
    // owner, 2026-11-11); rows are hidden and moved in Customize.
  });
}
