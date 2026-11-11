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
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_rows.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/data/watch_look_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/watch/watch_search_arrange.dart';
import 'package:vesper/screens/watch/watch_search.dart';
import 'package:vesper/screens/watch/watch_shell.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

// Posters are left out, so no picture is fetched.
Map<String, Object?> _bare(Map<String, Object?> m) => {...m}..remove('logo');
Map<String, Object?> _noArt(Map<String, Object?> list) => {
  'metas': [
    for (final m in list['metas']! as List) {...(m as Map<String, Object?>)}..remove('poster')..remove('background')..remove('logo'),
  ],
};

final _other = {
  'id': 'test.vesper.other',
  'version': '0.3.0',
  'name': 'Other Lists',
  'description': 'More made-up titles.',
  'types': ['movie'],
  'resources': ['catalog'],
  'catalogs': [
    {
      'type': 'movie',
      'id': 'picks',
      'name': 'Picks',
      'extra': [
        {'name': 'search'},
      ],
    },
  ],
};

const _harbour = {
  'metas': [
    {'id': 'tt9200001', 'type': 'movie', 'name': 'Quiet Harbour', 'releaseInfo': '2023'},
  ],
};

void main() {
  late Store store;
  late Directory dir;
  final asked = <String>[];

  setUp(() {
    asked.clear();
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      asked.add('${r.url.host}$path');
      if (path.endsWith('/manifest.json')) return _json(r.url.host.startsWith('b.') ? _other : _bare(fakeManifest));
      if (path.contains('/catalog/movie/top/search=')) return _json(_noArt(fakeMovies));
      if (path.contains('/catalog/series/top/search=')) return _json(fakeShows);
      if (path.contains('/catalog/movie/picks/search=')) return _json(_harbour);
      if (path.endsWith('/catalog/movie/top.json')) return _json(_noArt(fakeMovies));
      if (path.endsWith('/catalog/series/top.json')) return _json(fakeShows);
      if (path.endsWith('/meta/series/tt9100001.json')) return _json(fakeShowMeta);
      return http.Response('missing', 404);
    });
  });
  tearDown(() => addonHttp = null);

  // [home] keeps Home's rows as if Home had been opened; [watched] adds Northbound,
  // finished, with its details kept.
  Future<GoRouter> boot(WidgetTester t, {bool tv = false, List<String> addons = const [], List<String>? recent, bool home = false, bool watched = false, Size size = const Size(1600, 900)}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwsr');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      for (final a in addons) {
        await s.addAddon(a);
      }
      if (home) await s.loadHomeRows((_) {});
      if (watched) {
        await s.loadMeta('series', 'tt9100001');
        s.markWatched(const MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound'), [('tt9100001:1:1', 'S1 · E1')]);
      }
      return s;
    }))!;
    if (recent != null) store.setWatchPref(watchRecentPref, jsonEncode(recent));
    asked.clear();
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/watch/search',
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const Text('Vesper home')),
        ShellRoute(
          builder: (_, s, child) => WatchShell(path: s.uri.path, child: child),
          routes: [
            GoRoute(path: '/watch', builder: (_, _) => const Text('watch home')),
            GoRoute(path: '/watch/search', builder: (_, _) => const WatchSearch()),
            GoRoute(path: '/watch/addons', builder: (_, _) => const Text('addons page')),
            GoRoute(path: '/watch/all/:addon/:type/:catalog', builder: (_, s) => Text('all ${s.pathParameters['catalog']}')),
            GoRoute(path: '/watch/title/:type/:id', builder: (_, s) => Text('title ${s.pathParameters['type']} ${s.pathParameters['id']}')),
          ],
        ),
      ],
    );
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
      tvMode = null;
    });
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router, builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null)));
    await t.pump(const Duration(milliseconds: 400));
    return router;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('search waits for a pause, then shows rows per addon', (t) async {
    await boot(t, addons: ['https://a.example.test/manifest.json', 'https://b.example.test/manifest.json']);
    await t.enterText(find.byType(TextField), 'orchard');
    await t.pump(const Duration(milliseconds: 200));
    expect(asked, isEmpty, reason: 'nothing is asked while typing goes on, and the picks ask nothing either');
    await t.pump(const Duration(milliseconds: 150));
    await settle(t);
    expect(asked.where((a) => a.contains('search=orchard')), hasLength(3), reason: 'every catalog that can search, from both addons');
    expect(find.text('Movies'), findsWidgets, reason: 'the second addon row may start below the fold');
    expect(find.text('Series'), findsOneWidget);
    expect(find.text('Test Meta'), findsNWidgets(2), reason: 'each row names its addon');
    expect(find.text('The Glass Orchard'), findsOneWidget);
    expect(find.text('Northbound'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Quiet Harbour'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Movies'), findsNWidgets(2));
    expect(find.text('Other Lists'), findsOneWidget);
  });

  testWidgets('Customize puts one addon first, and switches a list off', (t) async {
    await boot(t, addons: ['https://a.example.test/manifest.json', 'https://b.example.test/manifest.json']);
    await t.tap(find.text('Customize'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(WatchSearchPanel), findsOneWidget);
    final more = find.byTooltip(RegExp('^Move ')).last;
    await t.tap(more);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.text('Move to the top').last);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final s = t.element(find.byType(WatchSearchPanel)).storeOnce;
    expect(watchSearchOrder(s).first, contains('Other Lists'));
    await t.tap(find.byKey(const ValueKey('toggle Popular · Movies')).first);
    await t.pump(const Duration(milliseconds: 300));
    expect(watchSearchHidden(s), hasLength(1));
    await t.tap(find.text('Show all'));
    await t.pump(const Duration(milliseconds: 300));
    expect(watchSearchHidden(s), isEmpty);
  });

  testWidgets('results use the profile\'s poster size', (t) async {
    await boot(t, addons: ['https://a.example.test/manifest.json']);
    store.setWatchLook(store.watchLook.copyWith(posters: WPosterSize.large));
    await t.enterText(find.byType(TextField), 'orchard');
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
    final poster = find.ancestor(of: find.text('The Glass Orchard'), matching: find.byType(SizedBox)).first;
    expect(t.getSize(poster).width, store.watchLook.posterWidth(tv: false));
  });

  testWidgets('a poster opens its title page', (t) async {
    final router = await boot(t, addons: ['https://a.example.test/manifest.json']);
    await t.enterText(find.byType(TextField), 'orchard');
    await t.pump(const Duration(milliseconds: 350));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('watch poster tt9000001')));
    await settle(t);
    expect(router.state.uri.path, '/watch/title/movie/tt9000001');
    expect(jsonDecode(store.watchPref(watchRecentPref)!), ['orchard'], reason: 'opening a result keeps the words');
  });

  testWidgets('recent searches show while the field is empty', (t) async {
    await boot(t, addons: ['https://a.example.test/manifest.json'], recent: ['ember', 'orchard']);
    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('ember'), findsOneWidget);
    expect(find.text('orchard'), findsOneWidget);

    await t.tap(find.text('orchard'));
    await settle(t);
    expect(find.text('Recent searches'), findsNothing);
    expect(find.text('The Glass Orchard'), findsOneWidget);
    expect(jsonDecode(store.watchPref(watchRecentPref)!), ['orchard', 'ember'], reason: 'the newest comes first, once');

    await t.enterText(find.byType(TextField), 'paper saints');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await settle(t);
    final kept = (jsonDecode(store.watchPref(watchRecentPref)!) as List).cast<String>();
    expect(kept.first, 'paper saints');

    await t.enterText(find.byType(TextField), '');
    await settle(t);
    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('paper saints'), findsOneWidget);
  });

  testWidgets('only the last 8 searches are kept', (t) async {
    await boot(t, addons: ['https://a.example.test/manifest.json'], recent: [for (var i = 1; i <= 8; i++) 'old $i']);
    await t.enterText(find.byType(TextField), 'new');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await settle(t);
    final kept = (jsonDecode(store.watchPref(watchRecentPref)!) as List).cast<String>();
    expect(kept, hasLength(8));
    expect(kept.first, 'new');
    expect(kept, isNot(contains('old 8')));
  });

  testWidgets('with no addon that can search, it says where to add one', (t) async {
    final router = await boot(t);
    expect(find.text('None of your addons can search yet.'), findsOneWidget);
    await t.tap(find.text('Add an addon'));
    await settle(t);
    expect(router.state.uri.path, '/watch/addons');
  });

  testWidgets('nothing found says so', (t) async {
    await boot(t, addons: ['https://b.example.test/manifest.json']);
    addonHttp = MockClient((r) async => _json({'metas': []}));
    await t.enterText(find.byType(TextField), 'zzz');
    await t.pump(const Duration(milliseconds: 350));
    await settle(t);
    expect(find.text('Nothing found for "zzz".'), findsOneWidget);
  });

  testWidgets('the field sits in the middle at the top, and its clear key empties it', (t) async {
    await boot(t, addons: ['https://a.example.test/manifest.json'], recent: ['ember']);
    final box = find.byKey(const ValueKey('watch search box'));
    final page = t.getRect(find.byType(WatchSearch));
    final at = t.getRect(box);
    expect(at.width, lessThanOrEqualTo(720));
    expect(at.height, 56);
    expect(at.center.dx, closeTo(page.center.dx, 1), reason: 'centred across the page');
    expect(at.top - page.top, lessThan(140), reason: 'at the top');
    expect(find.byTooltip('Clear'), findsNothing, reason: 'nothing to clear yet');

    await t.enterText(find.byType(TextField), 'orchard');
    await t.pump(const Duration(milliseconds: 350));
    await settle(t);
    expect(find.text('The Glass Orchard'), findsOneWidget);
    await t.tap(find.byTooltip('Clear'));
    await settle(t);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(find.text('The Glass Orchard'), findsNothing);
    expect(find.text('Recent searches'), findsOneWidget);
  });

  testWidgets('before typing: recent searches, picks for you, because you watched, then trending, with no genre chips', (t) async {
    await boot(t, addons: ['https://a.example.test/manifest.json'], recent: ['ember'], home: true, watched: true, size: const Size(1600, 2600));
    await settle(t);
    expect(asked, isEmpty, reason: 'picks come from what is kept');
    final heads = ['Recent searches', 'Top picks for you', 'Because you watched Northbound', 'Trending now'];
    for (final h in heads) {
      expect(find.text(h), findsOneWidget, reason: h);
    }
    final tops = [for (final h in heads) t.getTopLeft(find.text(h)).dy];
    expect(tops, [...tops]..sort(), reason: 'in that order');
    expect(find.text('Popular picks'), findsNothing);

    // The show you finished is never picked again.
    final picks = find.byKey(const ValueKey('watch shelf top'));
    expect(find.descendant(of: picks, matching: find.byKey(const ValueKey('watch poster tt9100001'))), findsNothing);
    expect(find.descendant(of: picks, matching: find.byKey(const ValueKey('watch poster tt9000001'))), findsOneWidget);

    // The Genre menu at the top took the place of the chips at the bottom.
    expect(find.text('Browse by genre'), findsNothing);
    expect(find.text('Comedy'), findsNothing);
    expect(find.byKey(const ValueKey('watch filter genre')), findsOneWidget);
  });

  testWidgets('with no history the picks are just popular, and say nothing personal', (t) async {
    await boot(t, addons: ['https://a.example.test/manifest.json'], home: true, size: const Size(1600, 2600));
    await settle(t);
    expect(find.text('Top picks for you'), findsNothing);
    expect(find.textContaining('Because you'), findsNothing);
    expect(find.text('Popular picks'), findsOneWidget);
    expect(find.text('Trending now'), findsOneWidget);
  });

  testWidgets('typing puts the results where the picks were', (t) async {
    await boot(t, addons: ['https://a.example.test/manifest.json'], home: true, watched: true, size: const Size(1600, 2600));
    await settle(t);
    await t.enterText(find.byType(TextField), 'orchard');
    await t.pump(const Duration(milliseconds: 350));
    await settle(t);
    expect(find.text('Top picks for you'), findsNothing);
    expect(find.text('Trending now'), findsNothing);
    expect(find.text('Movies'), findsOneWidget);
  });

  testWidgets('on a TV, Down from the field goes into the picks', (t) async {
    await boot(t, tv: true, addons: ['https://a.example.test/manifest.json'], home: true, watched: true);
    await settle(t);
    final field = FocusManager.instance.primaryFocus;
    expect(field?.debugLabel, 'tv field');
    await simulateKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await simulateKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await settle(t);
    final now = FocusManager.instance.primaryFocus;
    expect(now, isNot(field));
    expect(now, isNot(isA<FocusScopeNode>()));
    expect(t.testTextInput.isVisible, isFalse);
    expect(now!.context!.findAncestorWidgetOfExactType<WatchSearch>(), isNotNull, reason: 'still on the page, in its rows');
  });

  testWidgets('on a TV the field is passed over until OK, and Down leaves it for results', (t) async {
    await boot(t, tv: true, addons: ['https://a.example.test/manifest.json']);
    await settle(t);
    final field = FocusManager.instance.primaryFocus;
    expect(field?.debugLabel, 'tv field', reason: 'the field is where the page starts');
    expect(t.testTextInput.isVisible, isFalse, reason: 'landing on it does not open the keyboard');
    await simulateKeyDownEvent(LogicalKeyboardKey.select);
    await simulateKeyUpEvent(LogicalKeyboardKey.select);
    await settle(t);
    expect(t.testTextInput.isVisible, isTrue);
    t.testTextInput.enterText('orchard');
    await t.pump(const Duration(milliseconds: 350));
    await settle(t);
    expect(find.text('The Glass Orchard'), findsOneWidget);
    await simulateKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await simulateKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await settle(t);
    expect(t.testTextInput.isVisible, isFalse);
    expect(FocusManager.instance.primaryFocus, isNot(field));
    expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()));
  });
}
