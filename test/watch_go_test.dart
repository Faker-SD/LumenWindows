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
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/watch/watch_go.dart';
import 'package:vesper/screens/watch/watch_loading.dart';
import 'package:vesper/screens/watch/watch_play_args.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/screens/watch/watch_streams_page.dart';
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

// Play goes straight to the best ready stream: the title's picture and logo
// while the streams arrive, then the player. Nothing plays here: a stand-in
// player hears what it is handed.

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

const _ready = {
  'streams': [
    {'name': 'Test 720p', 'description': 'Glass.Orchard.2025.720p.WEB', 'url': 'https://cdn.example.test/s/720-token'},
    {'name': 'Torrent 1080p', 'description': 'Glass.Orchard.2025.1080p.BluRay', 'infoHash': '0123456789abcdef0123456789abcdef01234567'},
    {
      'name': '[TB⚡] Test 1080p',
      'description': 'Glass.Orchard.2025.1080p.WEB-DL\n💾 4.2 GB',
      'url': 'https://cdn.example.test/s/1080-token',
      'behaviorHints': {'bingeGroup': 'test|1080'},
    },
  ],
};

// Nothing cached: every stream would have to download first.
const _notReady = {
  'streams': [
    {'name': 'Test 1080p', 'description': 'Glass.Orchard.2025.1080p.WEB', 'url': 'https://cdn.example.test/s/slow-token'},
  ],
};

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late Store store;
  late Directory dir;
  late Map<String, Object> streams;
  WatchPlayArgs? played;
  Completer<void>? hold;

  setUp(() {
    streams = {'tt9000001': _ready, 'tt9100001:1:2': _ready};
    played = null;
    hold = null;
    clearStreamCache();
    addonHttp = MockClient((r) async {
      final path = Uri.decodeComponent(r.url.path);
      if (path.endsWith('/manifest.json')) return _json(r.url.host.startsWith('meta') ? fakeManifest : fakeStreamManifest);
      if (path.endsWith('/meta/series/tt9100001.json')) return _json(fakeShowMeta);
      if (path.endsWith('/meta/movie/tt9000001.json')) return _json(fakeMovieMeta);
      if (path.contains('/stream/')) {
        await hold?.future;
        for (final e in streams.entries) {
          if (path.contains('/${e.key}.json')) return _json(e.value);
        }
        return _json({'streams': <Object>[]});
      }
      return _json({'meta': null});
    });
  });
  tearDown(() => addonHttp = null);

  Future<GoRouter> boot(WidgetTester t, {void Function(Store s)? before}) async {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwgo');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://meta.example.test/k/manifest.json');
      await s.addAddon('https://s.example.test/k/manifest.json');
      before?.call(s);
      return s;
    }))!;
    final router = GoRouter(
      initialLocation: '/start',
      routes: [
        GoRoute(path: '/start', builder: (_, _) => const Scaffold(body: Text('Start'))),
        watchRoutes,
        watchGoRoute,
        GoRoute(
          path: '/watch/play',
          builder: (_, s) {
            played = s.extra! as WatchPlayArgs;
            return const Text('Player open');
          },
        ),
      ],
    );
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
    await t.pump();
    return router;
  }

  testWidgets('Play goes to the best ready stream, never a torrent or one still to download', (t) async {
    final router = await boot(t);
    expect(watchPlayPath(store, 'movie', 'tt9000001'), watchGoPath('movie', 'tt9000001'), reason: 'plays straight away unless set otherwise');
    // The default is the first addon in the list's first stream (owner, 2026-11-10); this one asks for the best.
    store.setWatchPref(watchAutoplayPref, 'best');
    hold = Completer<void>();
    unawaited(router.push(watchGoPath('movie', 'tt9000001')));
    await _settle(t);
    expect(find.byType(WatchLoadingLayer), findsOneWidget);
    expect(find.text('Finding the best stream'), findsOneWidget);
    hold!.complete();
    await _settle(t);
    // A ready stream waits a moment for slower addons, then plays.
    await t.pump(goGrace);
    await _settle(t);
    expect(find.text('Player open'), findsOneWidget);
    expect(played!.stream.url, 'https://cdn.example.test/s/1080-token');
    expect(played!.from, isNull);
    expect(played!.streams, isNotEmpty, reason: 'the player can switch source');
    await t.pump(const Duration(seconds: 5)); // the race between sources is over
  });

  testWidgets('First addon, best quality takes its sharpest, not its first', (t) async {
    final router = await boot(t, before: (s) => s.setWatchPref(watchAutoplayPref, 'firstbest'));
    unawaited(router.push(watchGoPath('movie', 'tt9000001')));
    await _settle(t);
    expect(played!.stream.url, 'https://cdn.example.test/s/1080-token', reason: 'its first is the 720p');
    expect(played!.streams.first.url, 'https://cdn.example.test/s/1080-token');
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('an episode started before plays from its place', (t) async {
    final router = await boot(
      t,
      before: (s) => s.saveWatchProgress(
        meta: const MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound'),
        videoId: 'tt9100001:1:2',
        posMs: const Duration(minutes: 12).inMilliseconds,
        lenMs: const Duration(minutes: 50).inMilliseconds,
        label: 'S1 · E2',
      ),
    );
    unawaited(router.push(watchGoPath('series', 'tt9100001', videoId: 'tt9100001:1:2')));
    await _settle(t);
    await t.pump(goGrace);
    await _settle(t);
    expect(played!.videoId, 'tt9100001:1:2');
    expect(played!.from, const Duration(minutes: 12));
    expect(played!.label, 'S1 · E2');
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('with nothing ready, the streams page opens to pick, with no countdown', (t) async {
    streams = {'tt9000001': _notReady};
    final router = await boot(t, before: (s) => s.setWatchPref('watch.autoplay', 'best'));
    unawaited(router.push(watchGoPath('movie', 'tt9000001')));
    await _settle(t);
    await t.pump(goGrace);
    await _settle(t);
    expect(find.byType(WatchStreamsPage), findsOneWidget);
    expect(router.state.uri.path, '/watch/streams/movie/tt9000001');
    await t.pump(const Duration(seconds: 4));
    await _settle(t);
    expect(played, isNull, reason: 'picking by hand: no autoplay there');
  });

  testWidgets('with autoplay off, Play opens the streams page', (t) async {
    await boot(t, before: (s) => s.setWatchPref('watch.autoplay', 'off'));
    expect(watchPlayPath(store, 'movie', 'tt9000001'), '/watch/streams/movie/tt9000001');
    expect(watchPickPath('series', 'tt9100001', videoId: 'tt9100001:1:2'), '/watch/streams/series/tt9100001?video=tt9100001%3A1%3A2&pick=1');
  });

  testWidgets('Back while it looks stops it, and nothing plays', (t) async {
    final router = await boot(t);
    hold = Completer<void>();
    unawaited(router.push(watchGoPath('movie', 'tt9000001')));
    await _settle(t);
    await t.tap(find.byTooltip('Back (Esc)'));
    await _settle(t);
    hold!.complete();
    await t.pump(goGrace);
    await _settle(t);
    expect(find.text('Start'), findsOneWidget);
    expect(played, isNull);
  });
}
