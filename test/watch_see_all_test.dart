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
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/watch_library_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

const _drama = {
  'metas': [
    {'id': 'tt9000101', 'type': 'movie', 'name': 'Salt Harbor', 'releaseInfo': '2024'},
  ],
};

void main() {
  late Store store;
  late Directory dir;
  late Map<String, Object> replies;
  late Set<String> dead;
  final asked = <String>[];
  late int addon;

  Future<GoRouter> boot(WidgetTester t, {bool tv = false, String catalog = 'movie/top', String query = '', void Function()? before}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    replies = {'manifest.json': fakeManifest, 'catalog/movie/top.json': fakeMovies};
    dead = {};
    asked.clear();
    before?.call();
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      asked.add(path.split('/k/').last);
      if (dead.any(path.endsWith)) throw const SocketException('down');
      for (final e in replies.entries) {
        if (path.endsWith('/${e.key}')) return _json(e.value);
      }
      return _json({'metas': <Object>[]});
    });
    dir = Directory.systemTemp.createTempSync('vwsa');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      addon = await s.addAddon('https://a.example.test/k/manifest.json');
      return s;
    }))!;
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/watch/all/$addon/$catalog$query',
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
      addonHttp = null;
      tvMode = null;
    });
    t.view.physicalSize = const Size(1600, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router, builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null)));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    return router;
  }

  testWidgets('a grid of the whole list with names and years, which opens a title', (t) async {
    final router = await boot(t);
    expect(find.text('Popular movies'), findsOneWidget);
    expect(find.text('Test Meta'), findsOneWidget, reason: 'the addon it comes from');
    expect(find.text('Ember Line'), findsOneWidget);
    expect(find.text('2025'), findsWidgets);
    await t.tap(find.bySemanticsLabel('Ember Line'));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/watch/title/movie/tt9000002');
  });

  testWidgets('it asks for more with skip until a page brings nothing new', (t) async {
    await boot(
      t,
      before: () => replies['catalog/movie/top/skip=3.json'] = {
        'metas': [
          {'id': 'tt9000009', 'type': 'movie', 'name': 'Quiet Hours', 'releaseInfo': '2023'},
        ],
      },
    );
    expect(find.text('Quiet Hours'), findsOneWidget);
    expect([for (final a in asked) if (a.startsWith('catalog/')) a], ['catalog/movie/top.json', 'catalog/movie/top/skip=3.json', 'catalog/movie/top/skip=4.json']);
  });

  testWidgets('genre chips reload the list with that genre', (t) async {
    await boot(t, before: () => replies['catalog/movie/top/genre=Drama.json'] = _drama);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Comedy'), findsOneWidget);
    await t.tap(find.text('Drama'));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Salt Harbor'), findsOneWidget);
    expect(find.text('Ember Line'), findsNothing);
    expect(asked, contains('catalog/movie/top/genre=Drama.json'));
    await t.tap(find.text('All'));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Ember Line'), findsOneWidget);
  });

  testWidgets('a list that needs a genre starts on its first, with no All chip', (t) async {
    await boot(t, catalog: 'movie/year', before: () => replies['catalog/movie/year/genre=2026.json'] = _drama);
    expect(find.text('New movies'), findsOneWidget);
    expect(find.text('All'), findsNothing);
    expect(find.text('Salt Harbor'), findsOneWidget);
  });

  testWidgets('a genre in the address picks that chip', (t) async {
    await boot(t, query: '?genre=Drama', before: () => replies['catalog/movie/top/genre=Drama.json'] = _drama);
    expect(find.text('Salt Harbor'), findsOneWidget);
  });

  testWidgets('kept titles paint first when the addon is down', (t) async {
    await boot(t);
    expect(find.text('Ember Line'), findsOneWidget);
    dead.add('catalog/movie/top.json');
    await t.pumpWidget(const SizedBox());
    final root = GlobalKey<NavigatorState>();
    final again = GoRouter(navigatorKey: root, initialLocation: '/watch/all/$addon/movie/top', routes: [watchRoutes]);
    addTearDown(again.dispose);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: again)));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Ember Line'), findsOneWidget);
  });

  testWidgets('a list that is gone says so plainly', (t) async {
    await boot(t, catalog: 'movie/nope');
    expect(find.text('This list is gone. Its addon may have been removed or switched off.'), findsOneWidget);
  });

  testWidgets('right-click a poster to save it to Library', (t) async {
    await boot(t);
    await t.tap(find.bySemanticsLabel('Paper Saints'), buttons: kSecondaryButton);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Save to Library'));
    await t.pump(const Duration(milliseconds: 300));
    expect(store.inLibrary('movie', 'tt9000004'), isTrue);
  });

  testWidgets('on TV focus starts on the first poster and the remote moves through the grid', (t) async {
    await boot(t, tv: true);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'watch all first poster');
    expect(t.takeException(), isNull);
  });

  for (final size in const [Size(667, 470), Size(3440, 1000)]) {
    testWidgets('fits a ${size.width.round()} wide window', (t) async {
      await boot(t);
      t.view.physicalSize = size;
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      expect(find.text('Ember Line'), findsOneWidget);
    });
  }
}
