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
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/brain/shelf.dart';
import 'package:vesper/core/data/calendar_data.dart';
import 'package:vesper/core/data/shelf_data.dart';
import 'package:vesper/core/data/watch_library_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

// Movies & Shows' Library: Saved, Watching and Watched, as poster grids.

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

const _orchard = MetaPreview(id: 'tt9000001', type: 'movie', name: 'The Glass Orchard', releaseInfo: '2025');
const _ember = MetaPreview(id: 'tt9000002', type: 'movie', name: 'Ember Line', releaseInfo: '2026');
const _north = MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound', releaseInfo: '2026-');
const _min = 60 * 1000;

void main() {
  late Store store;
  late Directory dir;

  setUp(() {
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) return _json(fakeManifest);
      if (path.endsWith('/meta/series/tt9100001.json')) return _json(fakeShowMeta);
      if (path.endsWith('/meta/movie/tt9000001.json')) return _json(fakeMovieMeta);
      return _json({'metas': <Object>[]});
    });
  });
  tearDown(() => addonHttp = null);

  Future<GoRouter> boot(WidgetTester t, {bool tv = false, void Function(Store s)? before}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwlp');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://a.example.test/k/manifest.json');
      before?.call(s);
      return s;
    }))!;
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/watch/library',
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
      tvMode = null;
    });
    t.view.physicalSize = Size(1600, tv ? 900 : 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router, builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null)));
    await settle(t);
    return router;
  }

  void saveAll(Store s) {
    // Saved oldest first, so the newest is Northbound.
    for (final m in [_orchard, _ember, _north]) {
      s.saveToLibrary(m);
      s.db.execute('UPDATE me.watch_library SET added_at = added_at - ? WHERE id = ?', [1000 * (3 - [_orchard, _ember, _north].indexOf(m)), m.id]);
    }
  }

  List<String> namesInOrder(WidgetTester t, List<String> names) {
    final found = [for (final n in names) if (find.text(n).evaluate().isNotEmpty) n];
    found.sort((a, b) {
      final pa = t.getTopLeft(find.text(a));
      final pb = t.getTopLeft(find.text(b));
      return pa.dy != pb.dy ? pa.dy.compareTo(pb.dy) : pa.dx.compareTo(pb.dx);
    });
    return found;
  }

  testWidgets('with nothing in it, it says how to fill it', (t) async {
    await boot(t);
    for (final l in ['All', 'Watching', 'Plan to watch', 'On hold', 'Completed', 'Dropped']) {
      expect(find.text(l), findsOneWidget);
    }
    expect(find.text('Nothing here yet'), findsOneWidget);
    expect(find.textContaining('bookmark'), findsOneWidget);
  });

  testWidgets('what is saved is a poster grid with names and years, newest first, filtered and sorted', (t) async {
    await boot(t, before: saveAll);
    expect(find.text('2025'), findsOneWidget, reason: 'the year under the poster');
    expect(namesInOrder(t, ['The Glass Orchard', 'Ember Line', 'Northbound']), ['Northbound', 'Ember Line', 'The Glass Orchard']);

    await t.tap(find.text('Movies'));
    await settle(t);
    expect(find.text('Northbound'), findsNothing);
    expect(find.text('Ember Line'), findsOneWidget);
    await t.tap(find.text('Series'));
    await settle(t);
    expect(find.text('Ember Line'), findsNothing);
    expect(find.text('Northbound'), findsOneWidget);
    await t.tap(find.text('Movies and series'));
    await settle(t);

    await t.tap(find.text('Most recent'));
    await settle(t);
    await t.tap(find.text('Name').last);
    await settle(t);
    expect(namesInOrder(t, ['The Glass Orchard', 'Ember Line', 'Northbound']), ['Ember Line', 'Northbound', 'The Glass Orchard']);
    await t.tap(find.text('Name'));
    await settle(t);
    await t.tap(find.text('Year').last);
    await settle(t);
    expect(namesInOrder(t, ['The Glass Orchard', 'Ember Line', 'Northbound']).last, 'The Glass Orchard', reason: '2025 is the oldest');
  });

  testWidgets('a poster opens its title page', (t) async {
    final router = await boot(t, before: (s) => s.saveToLibrary(_orchard));
    await t.tap(find.text('The Glass Orchard'));
    await settle(t);
    expect(router.state.uri.path, '/watch/title/movie/tt9000001');
  });

  testWidgets('a filter with nothing in it says so', (t) async {
    await boot(t, before: (s) => s.saveToLibrary(_orchard));
    await t.tap(find.text('Series'));
    await settle(t);
    expect(find.text('No series here'), findsOneWidget);
  });

  testWidgets('Watching is Continue watching as a grid, and empty it says what to do', (t) async {
    final router = await boot(t, before: (s) => s.saveWatchProgress(meta: _north, videoId: 'tt9100001:1:2', posMs: 10 * _min, lenMs: 52 * _min, label: 'S1 · E2'));
    // it opens there, as there's something
    expect(find.text('Northbound'), findsOneWidget);
    expect(find.text('S1 · E2 · 42m left'), findsOneWidget);
    await t.tap(find.text('Northbound'));
    await settle(t);
    expect(router.state.uri.path, '/watch/title/series/tt9100001');
    store.forgetWatchProgress('series', 'tt9100001');
    router.pop();
    await settle(t);
    await t.tap(find.byKey(const ValueKey('library list watching')));
    await settle(t);
    expect(find.text('Nothing in progress'), findsOneWidget);
  });

  testWidgets('a film finished, and a show seen to its end, are Completed', (t) async {
    await boot(t, before: (s) {
      s.markWatched(_orchard, [('tt9000001', null)], before: DateTime.now().millisecondsSinceEpoch - 1000);
      s.markWatched(_north, [('tt9100001:1:9', 'S1 · E9')]);
      s.db.execute("INSERT OR REPLACE INTO me.watch_up_next (type, id, after_id, checked_at, hidden) VALUES ('series', 'tt9100001', 'tt9100001:1:9', ?, 0)", [DateTime.now().millisecondsSinceEpoch]);
    });
    await t.tap(find.byKey(const ValueKey('library list completed')));
    await settle(t);
    expect(namesInOrder(t, ['The Glass Orchard', 'Northbound']), ['Northbound', 'The Glass Orchard']);
    store.markUnwatched('movie', 'tt9000001', ['tt9000001']);
    store.markUnwatched('series', 'tt9100001', ['tt9100001:1:9']);
    await settle(t);
    expect(find.text('Nothing finished yet'), findsOneWidget);
  });

  testWidgets('moved by hand from its three dots, it stays till it is watched again', (t) async {
    await boot(t, before: (s) => s.saveWatchProgress(meta: _north, videoId: 'tt9100001:1:2', posMs: 10 * _min, lenMs: 52 * _min, label: 'S1 · E2'));
    await t.tap(find.byKey(const ValueKey('library move tt9100001')));
    await settle(t);
    await t.tap(find.text('Dropped').last);
    await settle(t);
    expect(store.shelf().single.shelf, Shelf.dropped);
    expect(store.calendarTitles(), isEmpty, reason: 'dropped: nothing of it on the calendar');
    store.db.execute('UPDATE me.watch_progress SET at = at + 60000');
    expect(store.shelf().single.shelf, Shelf.watching);
    store.putOnShelf(_orchard, Shelf.plan.name);
    expect(store.inLibrary('movie', 'tt9000001'), isTrue);
    store.bookmark(_orchard, false);
    expect(store.shelf().length, 1);
    store.putOnShelf(_orchard, ShelfMark.off);
    store.bookmark(_orchard, true);
    expect(store.shelf().length, 2);
  });

  testWidgets('on a TV focus starts on the list shown, and the remote reaches a poster and opens it', (t) async {
    final router = await boot(t, tv: true, before: (s) => s.saveToLibrary(_orchard));
    await settle(t);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'watch library tab all');
    for (var i = 0; i < 4 && !(FocusManager.instance.primaryFocus?.debugLabel ?? '').startsWith('watch library poster'); i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(t);
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'watch library poster tt9000001');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    expect(router.state.uri.path, '/watch/title/movie/tt9000001');
  });
}


/// Lets the page fetch, paint and fade in.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
