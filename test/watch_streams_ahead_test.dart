// The streams page while addons answer at different speeds, and streams
// asked ahead when the pointer rests on Play or the remote focuses it.
// Fake addons only, with delays.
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
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/screens/watch/watch_streams_ahead.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json; charset=utf-8'});

final _quickManifest = <String, Object>{...fakeStreamManifest, 'id': 'test.vesper.quick', 'name': 'Quick Streams'};

Map<String, Object> _streams(String tag) => {
  'streams': [
    {'name': '[TB⚡] $tag 1080p', 'description': 'Glass.Orchard.2025.1080p.$tag\n💾 3.1 GB', 'url': 'https://cdn.example.test/$tag/token'},
    {'name': '[TB⚡] $tag 720p', 'description': 'Glass.Orchard.2025.720p.$tag\n💾 1.1 GB', 'url': 'https://cdn.example.test/$tag/token-2'},
  ],
};

void main() {
  late Store store;
  late Directory dir;
  late Map<String, Duration> slow;
  late List<String> asked;

  setUp(() {
    slow = {};
    asked = [];
    clearStreamCache();
    addonHttp = MockClient((r) async {
      final host = r.url.host;
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) {
        return _json(switch (host) {
          'meta.example.test' => fakeManifest,
          'q.example.test' => _quickManifest,
          _ => fakeStreamManifest,
        });
      }
      if (path.contains('/stream/')) asked.add('$host ${Uri.decodeComponent(path.split('/stream/').last)}');
      if (slow[host] case final d?) await Future<void>.delayed(d);
      if (path.endsWith('/meta/movie/tt9000001.json')) return _json(fakeMovieMeta);
      if (path.contains('/stream/')) return _json(_streams(host == 'q.example.test' ? 'Quick' : 'Slow'));
      return _json({'meta': null});
    });
  });
  tearDown(() => addonHttp = null);

  Future<GoRouter> boot(WidgetTester t, {required String at, bool tv = false}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwsa');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      for (final h in ['meta', 's', 'q']) {
        await s.addAddon('https://$h.example.test/k/manifest.json');
      }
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
      ],
    );
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
      tvMode = null;
    });
    t.view.physicalSize = const Size(1600, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router, builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null)));
    await settle(t);
    return router;
  }

  testWidgets('a quick addon lists at once, a slow one says it is still loading, then lands below without moving the rest', (t) async {
    slow['s.example.test'] = const Duration(seconds: 3);
    await boot(t, at: '/watch/streams/movie/tt9000001');
    expect(find.text('Glass.Orchard.2025.1080p.Quick'), findsOneWidget, reason: 'the quick one is in while the slow one is asked');
    expect(find.text('Still loading from Test Streams'), findsOneWidget);
    expect(find.text('Glass.Orchard.2025.1080p.Slow'), findsNothing);
    final quickTop = t.getTopLeft(find.text('Glass.Orchard.2025.1080p.Quick')).dy;

    await t.pump(const Duration(seconds: 3));
    await settle(t);
    expect(find.text('Still loading from Test Streams'), findsNothing);
    expect(find.text('Glass.Orchard.2025.1080p.Slow'), findsOneWidget);
    expect(t.getTopLeft(find.text('Glass.Orchard.2025.1080p.Quick')).dy, quickTop, reason: 'what was under the pointer stays put');
    expect(t.getTopLeft(find.text('Glass.Orchard.2025.1080p.Slow')).dy, greaterThan(quickTop), reason: 'the late answer lands below, though its addon comes first in the list');
    expect(find.text('Test Streams'), findsOneWidget, reason: 'its chip is still there, in the person\'s order');
  });

  testWidgets('with every addon still asked, the list shows room for rows and who it waits on', (t) async {
    slow['s.example.test'] = const Duration(seconds: 2);
    slow['q.example.test'] = const Duration(seconds: 2);
    await boot(t, at: '/watch/streams/movie/tt9000001');
    expect(find.text('Still loading from Test Streams and Quick Streams'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(find.textContaining('Still loading'), findsNothing);
  });

  testWidgets('resting the pointer on Play asks for the streams, so the list is ready on click', (t) async {
    slow['s.example.test'] = const Duration(milliseconds: 1500);
    slow['q.example.test'] = const Duration(milliseconds: 1500);
    final router = await boot(t, at: '/watch/title/movie/tt9000001');
    expect(find.ancestor(of: find.text('Play'), matching: find.byType(StreamsAhead)), findsOneWidget);
    expect(asked, isEmpty, reason: 'nothing asked just for opening the page');

    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    // Passing over Play asks nothing.
    await mouse.moveTo(t.getCenter(find.text('Play')));
    await t.pump(streamsAheadDelay ~/ 2);
    await mouse.moveTo(Offset.zero);
    await t.pump(streamsAheadDelay);
    expect(asked, isEmpty);

    await mouse.moveTo(t.getCenter(find.text('Play')));
    await t.pump(streamsAheadDelay + const Duration(milliseconds: 20));
    expect(asked.toSet(), {'s.example.test movie/tt9000001.json', 'q.example.test movie/tt9000001.json'});
    await t.pump(const Duration(milliseconds: 1600));

    // This covers the streams page; watch_go_test covers Play going straight to a stream.
    store.setWatchPref('watch.autoplay', 'off');
    await t.tap(find.text('Play'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(router.state.uri.path, '/watch/streams/movie/tt9000001');
    expect(find.text('Glass.Orchard.2025.1080p.Slow'), findsOneWidget, reason: 'ready on the first frames');
    expect(find.text('Glass.Orchard.2025.1080p.Quick'), findsOneWidget);
    expect(find.textContaining('Still loading'), findsNothing);
    expect(asked, hasLength(2), reason: 'not asked again');
    await settle(t);
  });

  testWidgets('on a TV, the remote resting on Play asks for the streams too', (t) async {
    await boot(t, at: '/watch/title/movie/tt9000001', tv: true);
    await t.pump(streamsAheadDelay);
    await settle(t);
    expect(asked.toSet(), {'s.example.test movie/tt9000001.json', 'q.example.test movie/tt9000001.json'}, reason: 'focus starts on Play');
  });
}

/// Lets the page fetch, paint and fade in.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
