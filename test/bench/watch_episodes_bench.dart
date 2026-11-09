// Times how long a series page holds the UI when its details land and when a
// season is picked, for a long show: 8 seasons of 24 episodes, each with a
// picture and a description, and some of them started.
//   flutter test test/bench/watch_episodes_bench.dart
// Widget tests run in debug mode, so the numbers are far above a real build's;
// they are for comparing one version of the page with another.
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
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/ui/look.dart';

import '../quiet_store.dart';
import '../watch_fixtures.dart';

const _seasons = 8;
const _each = 24;

Map<String, Object?> _long() => {
  'meta': {
    'id': 'tt9100077',
    'type': 'series',
    'name': 'Long Road',
    'poster': 'https://image.example.test/t/p/w500/long.jpg',
    'background': 'https://image.example.test/t/p/original/long-bg.jpg',
    'runtime': '48 min',
    'cast': [for (var i = 0; i < 20; i++) 'Person $i'],
    'videos': [
      for (var s = 1; s <= _seasons; s++)
        for (var e = 1; e <= _each; e++)
          {
            'id': 'tt9100077:$s:$e',
            'title': 'Episode name $s-$e',
            'season': s,
            'episode': e,
            'thumbnail': 'https://image.example.test/t/p/w500/still-$s-$e.jpg',
            'overview': 'Something happens on the road in season $s, episode $e, and it takes two lines to say.',
            'released': '2026-03-03T00:00:00.000Z',
          },
    ],
  },
};

void main() {
  testWidgets('a long series page', (t) async {
    addonHttp = MockClient((r) async {
      final path = r.url.path;
      final body = path.endsWith('/manifest.json') ? fakeManifest : (path.endsWith('/meta/series/tt9100077.json') ? _long() : {'meta': null});
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
    });
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('vwb');
    final store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://meta.example.test/k/manifest.json');
      return s;
    }))!;
    for (var s = 1; s <= _seasons; s++) {
      for (var e = 1; e <= 6; e++) {
        store.saveWatchProgress(meta: const MetaPreview(id: 'tt9100077', type: 'series', name: 'Long Road'), videoId: 'tt9100077:$s:$e', posMs: 600000, lenMs: 2880000);
      }
    }
    final router = GoRouter(initialLocation: '/watch/title/series/tt9100077', routes: [watchRoutes]);
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router)));
    final open = Stopwatch()..start();
    var frames = 0;
    while (find.text('Season 2', skipOffstage: false).evaluate().isEmpty && frames < 50) {
      await t.pump(const Duration(milliseconds: 20));
      frames++;
    }
    open.stop();
    // Down to the episodes, so they are on screen.
    await t.ensureVisible(find.text('Season 2'));
    await t.pump();
    final picks = <int>[];
    for (final s in [2, 3, 4, 5, 6, 7, 8, 1]) {
      await t.tap(find.text('Season $s'));
      final w = Stopwatch()..start();
      await t.pump();
      picks.add(w.elapsedMicroseconds);
      await t.pump(const Duration(milliseconds: 400));
    }
    picks.sort();
    // ignore: avoid_print
    print('details landed after $frames frames (${open.elapsedMilliseconds} ms of test time); season pick frame: median ${picks[picks.length ~/ 2] / 1000} ms, worst ${picks.last / 1000} ms');
    router.dispose();
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async => store.dispose());
    addonHttp = null;
    dir.deleteSync(recursive: true);
    t.view.reset();
  });
}
