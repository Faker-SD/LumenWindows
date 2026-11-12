import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/watch_download_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/downloads/downloader.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/watch/watch_play_args.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

const _movie = '/watch/streams/movie/tt9000001';
const _episode = '/watch/streams/series/tt9100001?video=tt9100001:1:2';

final _otherManifest = <String, Object>{...fakeStreamManifest, 'id': 'test.vesper.other', 'name': 'Other Streams'};

/// Four ways to watch the film, and one note dressed as a stream.
const _filmStreams = {
  'streams': [
    {
      'name': 'Test 720p',
      'description': 'Glass.Orchard.2025.720p.WEB\n1.1 GB',
      'url': 'https://cdn.example.test/s/720-token',
    },
    {
      'name': '[TB+] Test 1080p',
      'description': 'Glass.Orchard.2025.1080p.WEB\n💾 3.1 GB',
      'url': 'https://cdn.example.test/s/1080-token',
      'behaviorHints': {'bingeGroup': 'test|1080'},
    },
    {
      'name': 'Torrent 1080p',
      'description': 'Glass.Orchard.2025.1080p.BluRay',
      'infoHash': '0123456789abcdef0123456789abcdef01234567',
    },
    {
      'name': '[TB⚡] Test 4K',
      'description': 'Glass.Orchard.2025.2160p.WEB-DL.HDR\n💾 14.2 GB\nEnglish · DD+ 5.1',
      'url': 'https://cdn.example.test/s/4k-token',
      'behaviorHints': {'bingeGroup': 'test|4k'},
    },
    {'name': '[❌] Test', 'description': 'Something went wrong', 'externalUrl': 'https://help.example.test/'},
  ],
};

const _otherStreams = {
  'streams': [
    {'name': '[RD+] Other 1080p', 'description': 'Glass.Orchard.1080p.Other.Release\n2.0 GB', 'url': 'https://cdn.example.test/o/token'},
  ],
};

void main() {
  late Store store;
  late Directory dir;
  // What each fake addon host answers, and which hosts are slow or down.
  late Map<String, Object> streams;
  late Map<String, Duration> slow;
  late Set<String> dead;
  late List<String> asked;
  WatchPlayArgs? played;

  setUp(() {
    streams = {'s.example.test': _filmStreams};
    slow = {};
    dead = {};
    asked = [];
    played = null;
    clearStreamCache();
    addonHttp = MockClient((r) async {
      final host = r.url.host;
      final path = r.url.path;
      asked.add('$host$path');
      if (path.endsWith('/manifest.json')) {
        return _json(switch (host) {
          'meta.example.test' => fakeManifest,
          'o.example.test' => _otherManifest,
          _ => fakeStreamManifest,
        });
      }
      if (slow[host] case final d?) await Future<void>.delayed(d);
      if (dead.contains(host)) throw const SocketException('down');
      if (path.endsWith('/meta/series/tt9100001.json')) return _json(fakeShowMeta);
      if (path.endsWith('/meta/movie/tt9000001.json')) return _json(fakeMovieMeta);
      if (path.contains('/stream/')) return _json(streams[host] ?? {'streams': <Object>[]});
      return _json({'meta': null});
    });
  });
  tearDown(() => addonHttp = null);

  Future<GoRouter> boot(WidgetTester t, {bool tv = false, String at = _movie, List<String> hosts = const ['s'], void Function(Store s)? before}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwsp');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      await s.addAddon('https://meta.example.test/k/manifest.json');
      for (final h in hosts) {
        await s.addAddon('https://$h.example.test/k/manifest.json');
      }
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
        // A stand-in for the player, which hears what the page hands it.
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
      tvMode = null;
    });
    t.view.physicalSize = const Size(1600, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router, builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null)));
    await settle(t);
    return router;
  }

  int addonNamed(String name) => store.watchAddons().firstWhere((a) => a.manifest.name == name).id;

  void resumeAt(Store s, {required String video, required Duration at, String? binge, String type = 'movie', String id = 'tt9000001'}) {
    final addon = s.watchAddons().firstWhere((a) => a.manifest.name == 'Test Streams').id;
    s.saveWatchProgress(
      meta: MetaPreview(id: id, type: type, name: type == 'movie' ? 'The Glass Orchard' : 'Northbound'),
      videoId: video,
      posMs: at.inMilliseconds,
      lenMs: const Duration(minutes: 124).inMilliseconds,
      pick: binge == null ? null : StreamPick(addonId: addon, bingeGroup: binge),
    );
  }

  double top(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

  testWidgets('right-click a stream to play it or download it, never one still to fetch', (t) async {
    downloadFreeSpace = (_) async => null;
    downloadHttp = () => MockClient((_) async => http.Response('', 404));
    addTearDown(() => downloadHttp = http.Client.new);
    await boot(t);
    await t.tap(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'), buttons: kSecondaryMouseButton);
    await settle(t);
    expect(find.text('Play'), findsWidgets);
    await t.tap(find.text('Download'));
    await settle(t);
    expect(find.text('Downloading The Glass Orchard.'), findsOneWidget);
    final d = store.downloadOf('movie', 'tt9000001', 'tt9000001')!;
    expect(d.quality, 2160);
    expect(d.pick, contains('test|4k'), reason: 'the chosen file, found again by its group, never its link');
    expect(store.sql('SELECT * FROM me.watch_download').single.values.whereType<String>().where((v) => v.contains('token')), isEmpty);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a kept download is listed first, with every online stream still there to pick', (t) async {
    late String file;
    await boot(
      t,
      before: (s) {
        file = p.join(dir.path, 'Glass.Orchard.2025.1080p.mkv');
        File(file).writeAsBytesSync([1, 2, 3]);
        s.queueDownload(const WatchDownload(type: 'movie', id: 'tt9000001', videoId: 'tt9000001', name: 'The Glass Orchard', fileName: 'Glass.Orchard.2025.1080p.mkv', quality: 1080));
        s.updateDownload(s.downloadOf('movie', 'tt9000001', 'tt9000001')!, state: DownloadState.done, path: file);
      },
    );
    expect(find.text('On this PC'), findsOneWidget);
    expect(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'), findsOneWidget, reason: 'the online streams are still there');
    expect(t.getTopLeft(find.text('On this PC')).dy, lessThan(t.getTopLeft(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR')).dy));
    await t.tap(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'));
    await settle(t);
    expect(played!.stream.url, 'https://cdn.example.test/s/4k-token', reason: 'another source plays when picked');
  });

  testWidgets('streams list by addon, best first, with quality, size and Instant', (t) async {
    await boot(t);
    expect(find.text('THE GLASS ORCHARD'), findsOneWidget, reason: 'the title sits on the left');
    expect(find.text('2h 4m'), findsOneWidget);
    expect(find.text('TEST STREAMS'), findsOneWidget, reason: 'the group is named for its addon');
    for (final words in ['4K', 'HDR', 'Glass.Orchard.2025.2160p.WEB-DL.HDR', '14.2 GB', '1080p', '3.1 GB', '720p', 'Needs a debrid service', '[TB⚡] Test 4K']) {
      expect(find.text(words), findsWidgets, reason: words);
    }
    expect(find.text('English · DD+ 5.1'), findsOneWidget, reason: 'the other lines show quietly');
    expect(find.text('Instant'), findsNWidgets(2), reason: 'the two the debrid service already holds');
    expect(find.text('Something went wrong'), findsNothing, reason: 'notes dressed as streams are hidden');
    final order = [for (final w in ['Glass.Orchard.2025.2160p.WEB-DL.HDR', 'Glass.Orchard.2025.1080p.WEB', 'Glass.Orchard.2025.720p.WEB', 'Glass.Orchard.2025.1080p.BluRay']) top(t, w)];
    expect(order, orderedEquals([...order]..sort()), reason: 'instant first, then playable, then the torrent last: $order');
    expect(find.textContaining('example.test'), findsNothing, reason: 'a stream link is never shown');
  });

  testWidgets('tapping a stream opens the player with it and every playable one, best first', (t) async {
    final router = await boot(t);
    await t.tap(find.text('Glass.Orchard.2025.1080p.WEB'));
    await settle(t);
    expect(router.state.uri.path, '/watch/play');
    final a = played!;
    expect(a.stream.lines.first, 'Glass.Orchard.2025.1080p.WEB');
    expect(a.videoId, 'tt9000001');
    expect(a.meta.name, 'The Glass Orchard');
    expect(a.from, isNull, reason: 'nothing to resume');
    expect([for (final s in a.streams) s.quality], [2160, 1080, 720], reason: 'the torrent is not playable');

    // Back returns to the same list.
    router.pop();
    await settle(t);
    expect(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'), findsOneWidget);
  });

  testWidgets('a torrent row is dimmed and does not play', (t) async {
    final router = await boot(t);
    await t.tap(find.text('Glass.Orchard.2025.1080p.BluRay'));
    await settle(t);
    expect(router.state.uri.path, _movie);
    expect(played, isNull);
  });

  testWidgets('resume pill, Start over, and the stream used last time first', (t) async {
    final router = await boot(t, before: (s) => resumeAt(s, video: 'tt9000001', at: const Duration(minutes: 23, seconds: 10), binge: 'test|1080'));
    expect(find.text('Resume from 23:10'), findsOneWidget);
    expect(find.text('Start over'), findsOneWidget);
    expect(find.text('Played last time'), findsOneWidget);
    expect(top(t, 'Glass.Orchard.2025.1080p.WEB') < top(t, 'Glass.Orchard.2025.2160p.WEB-DL.HDR'), isTrue, reason: 'last time sits first');
    expect(find.text('Glass.Orchard.2025.1080p.WEB'), findsOneWidget, reason: 'and is not listed twice');

    await t.tap(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'));
    await settle(t);
    expect(played!.from, const Duration(minutes: 23, seconds: 10));
    router.pop();
    await settle(t);

    await t.tap(find.text('Start over'));
    await t.pump();
    await t.tap(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'));
    await settle(t);
    expect(played!.from, isNull);
  });

  testWidgets('chips filter by addon, a loading one shimmers and a failed one says why', (t) async {
    slow['o.example.test'] = const Duration(seconds: 2);
    streams['o.example.test'] = _otherStreams;
    await boot(t, hosts: ['s', 'o']);
    expect(find.byKey(const ValueKey('watch chip loading Other Streams')), findsOneWidget);
    expect(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'), findsOneWidget, reason: 'one addon fills in while the other is still asked');
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(find.byKey(const ValueKey('watch chip loading Other Streams')), findsNothing);
    expect(find.text('Glass.Orchard.1080p.Other.Release'), findsOneWidget);
    expect(find.text('OTHER STREAMS'), findsOneWidget);

    await t.tap(find.text('Other Streams'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'), findsNothing);
    expect(find.text('Glass.Orchard.1080p.Other.Release'), findsOneWidget);
    await t.tap(find.text('All'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'), findsOneWidget);
  });

  testWidgets('an addon that is down says why, quietly, and the rest still play', (t) async {
    dead.add('o.example.test');
    await boot(t, hosts: ['s', 'o']);
    expect(find.text(addonFailure(AddonProblem.unreachable)), findsOneWidget);
    expect(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'), findsOneWidget);
  });

  testWidgets('with no streams it says so, and Refresh asks again', (t) async {
    streams.clear();
    await boot(t);
    expect(find.text('None of your addons has a stream for this yet.'), findsOneWidget);
    streams['s.example.test'] = _filmStreams;
    await t.tap(find.text('Refresh').last);
    await settle(t);
    expect(find.text('None of your addons has a stream for this yet.'), findsNothing);
    expect(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'), findsOneWidget, reason: 'Refresh skips what is in memory');
  });

  testWidgets('with no streams, Add an addon opens the addons, and Back comes straight back', (t) async {
    streams.clear();
    final router = await boot(t);
    expect(find.text('Addons'), findsOneWidget, reason: 'the shortcut sits with Refresh at the top too');
    await t.tap(find.text('Add an addon'));
    await settle(t);
    expect(router.state.uri.path, '/watch/addons');
    router.pop();
    await settle(t);
    expect(router.state.uri.path, _movie.split('?').first);
    expect(find.text('Add an addon'), findsOneWidget);
  });

  testWidgets("an episode shows its code and name and asks for that episode's streams", (t) async {
    final router = await boot(t, at: _episode);
    expect(find.text('S1 · E2 · White Miles'), findsOneWidget);
    expect(find.text('52m'), findsOneWidget);
    expect(asked.where((a) => a.startsWith('s.example.test') && a.contains('/stream/series/tt9100001')), isNotEmpty);
    expect(asked.where((a) => a.startsWith('s.example.test') && a.contains('/stream/') && !(a.contains('1:2') || a.contains('1%3A2'))), isEmpty);
    await t.tap(find.text('Glass.Orchard.2025.720p.WEB'));
    await settle(t);
    expect(router.state.uri.path, '/watch/play');
    expect(played!.videoId, 'tt9100001:1:2');
    expect(played!.label, 'S1 · E2');
    expect(played!.episodeTitle, 'White Miles');
    expect(played!.meta.id, 'tt9100001');
  });

  testWidgets('autoplay off is the default: nothing starts by itself', (t) async {
    final router = await boot(t);
    await t.pump(const Duration(seconds: 4));
    expect(find.textContaining('Playing '), findsNothing);
    expect(router.state.uri.path, _movie);
  });

  testWidgets('autoplay best counts down, then plays the best instant stream', (t) async {
    final router = await boot(t, before: (s) => s.setWatchPref('watch.autoplay', 'best'));
    expect(find.text('Playing 4K from Test Streams'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('2'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(router.state.uri.path, '/watch/play');
    expect(played!.stream.quality, 2160);

    // Coming back does not start it again.
    played = null;
    router.pop();
    await settle(t);
    await t.pump(const Duration(seconds: 4));
    expect(played, isNull);
  });

  testWidgets('autoplay Cancel stops it', (t) async {
    final router = await boot(t, before: (s) => s.setWatchPref('watch.autoplay', 'best'));
    await t.tap(find.text('Cancel'));
    await t.pump(const Duration(seconds: 4));
    expect(router.state.uri.path, _movie);
    expect(find.text('Playing 4K from Test Streams'), findsNothing);
  });

  testWidgets('autoplay same as last time plays last time\'s stream from where it stopped', (t) async {
    final router = await boot(t, before: (s) {
      s.setWatchPref('watch.autoplay', 'last');
      resumeAt(s, video: 'tt9000001', at: const Duration(minutes: 5), binge: 'test|1080');
    });
    expect(find.text('Playing 1080p from Test Streams'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    await settle(t);
    expect(router.state.uri.path, '/watch/play');
    expect(played!.stream.bingeGroup, 'test|1080');
    expect(played!.from, const Duration(minutes: 5));
    expect(addonNamed('Test Streams'), played!.stream.addonId);
  });

  testWidgets('TV focus starts on the first stream, Down moves on and OK plays', (t) async {
    final router = await boot(t, tv: true);
    String? at() => FocusManager.instance.primaryFocus?.debugLabel;
    expect(at(), 'watch first stream');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 300));
    expect(at(), isNot('watch first stream'));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump(const Duration(milliseconds: 300));
    expect(at(), 'watch first stream');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    expect(router.state.uri.path, '/watch/play');
    // A TV takes up to 1080p until another is chosen (the owner's Google TV, 2026-11-11).
    expect(played!.stream.quality, 1080);
  });

  testWidgets('TV focus starts on Resume when there is a place to resume', (t) async {
    await boot(t, tv: true, before: (s) => resumeAt(s, video: 'tt9000001', at: const Duration(minutes: 2)));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'watch resume');
  });

  testWidgets('filter chips narrow the list, and Clear filters brings it back', (t) async {
    await boot(t);
    for (final chip in ['4K', '1080p', 'HDR', 'Instant only', 'Best', 'Quality', 'Size']) {
      expect(find.text(chip), findsWidgets, reason: chip);
    }
    await t.tap(find.text('1080p').first);
    await settle(t);
    expect(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'), findsNothing);
    expect(find.text('Glass.Orchard.2025.720p.WEB'), findsNothing);
    expect(find.text('Glass.Orchard.2025.1080p.WEB'), findsOneWidget);
    expect(find.text('Glass.Orchard.2025.1080p.BluRay'), findsOneWidget, reason: 'the torrent is 1080p too');
    await t.tap(find.text('Instant only'));
    await settle(t);
    expect(find.text('Glass.Orchard.2025.1080p.BluRay'), findsNothing);
    expect(find.text('Glass.Orchard.2025.1080p.WEB'), findsOneWidget);
    await t.tap(find.text('HDR'));
    await settle(t);
    expect(find.text('No streams match these filters.'), findsOneWidget);
    await t.tap(find.text('Clear filters'));
    await settle(t);
    expect(find.text('Glass.Orchard.2025.720p.WEB'), findsOneWidget);
    expect(find.text('Glass.Orchard.2025.2160p.WEB-DL.HDR'), findsOneWidget);
  });

  testWidgets('sort chips: Best puts ready first, Quality the sharpest, Size the biggest', (t) async {
    streams['s.example.test'] = {
      'streams': [
        {'name': '[TB+] Ready 720p', 'description': 'Ready.720p\n1.0 GB', 'url': 'https://cdn.example.test/a'},
        {'name': '[RD download] Slow 1080p', 'description': 'Slow.1080p\n9.0 GB', 'url': 'https://cdn.example.test/b'},
        {'name': '[RD download] Slow 4K', 'description': 'Slow.2160p\n5.0 GB', 'url': 'https://cdn.example.test/c'},
      ],
    };
    await boot(t);
    List<String> order() => ([for (final n in ['Ready.720p', 'Slow.1080p', 'Slow.2160p']) (n, top(t, n))]..sort((a, b) => a.$2.compareTo(b.$2))).map((e) => e.$1).toList();
    expect(order(), ['Ready.720p', 'Slow.2160p', 'Slow.1080p']);
    await t.tap(find.text('Quality'));
    await settle(t);
    expect(order(), ['Slow.2160p', 'Slow.1080p', 'Ready.720p']);
    await t.tap(find.text('Size'));
    await settle(t);
    expect(order(), ['Slow.1080p', 'Slow.2160p', 'Ready.720p']);
  });

  testWidgets('autoplay follows Best quality up to', (t) async {
    final router = await boot(t, before: (s) {
      s.setWatchPref('watch.autoplay', 'best');
      s.setWatchPref(StreamPrefs.maxKey, '1080');
    });
    expect(find.text('Playing 1080p from Test Streams'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    await settle(t);
    expect(router.state.uri.path, '/watch/play');
    expect(played!.stream.quality, 1080);
  });

  testWidgets('autoplay skips a CAM copy by default', (t) async {
    streams['s.example.test'] = {
      'streams': [
        {'name': '[TB+] Cam 1080p', 'description': 'Film.2025.HDCAM.1080p', 'url': 'https://cdn.example.test/a'},
        {'name': '[TB+] Web 720p', 'description': 'Film.2025.720p.WEB', 'url': 'https://cdn.example.test/b'},
      ],
    };
    await boot(t, before: (s) => s.setWatchPref('watch.autoplay', 'best'));
    expect(find.text('Playing 720p from Test Streams'), findsOneWidget);
  });
}

/// Lets the page fetch, paint and fade in.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
