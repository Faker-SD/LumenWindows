import 'dart:io';

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/watch_download_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/downloads/downloader.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/watch/watch_download_play.dart';
import 'package:vesper/screens/watch/watch_downloads.dart';
import 'package:vesper/screens/watch/watch_play_args.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';

const _film = MetaPreview(id: 'tt9000001', type: 'movie', name: 'The Glass Orchard', releaseInfo: '2025');
const _show = MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound', releaseInfo: '2026-');

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late Store store;
  late Directory dir;
  WatchPlayArgs? played;
  final shown = <String>[];

  setUp(() {
    downloadFreeSpace = (_) async => 400 * 1024 * 1024 * 1024;
    downloadHttp = () => MockClient((_) async => http.Response('', 404));
    addonHttp = MockClient((_) async => http.Response('{}', 404));
    showInFolder = shown.add;
    openFolder = shown.add;
    played = null;
    shown.clear();
  });
  tearDown(() {
    downloadHttp = http.Client.new;
    addonHttp = null;
  });

  /// A kept file for [video], [mb] long.
  WatchDownload keep(Store s, MetaPreview m, String video, {int? season, int? episode, String? name, int mb = 2}) {
    final file = File(p.join(dir.path, 'files', '$video.mkv'.replaceAll(':', '_')))..createSync(recursive: true);
    file.writeAsBytesSync(List.filled(mb * 1024 * 1024, 1));
    s.queueDownload(WatchDownload(type: m.type, id: m.id, videoId: video, name: m.name, year: m.releaseInfo, season: season, episode: episode, episodeName: name, quality: 2160, size: mb * 1024 * 1024));
    final d = s.downloadOf(m.type, m.id, video)!;
    s.updateDownload(d, state: DownloadState.done, got: mb * 1024 * 1024, path: file.path);
    return s.downloadOf(m.type, m.id, video)!;
  }

  Future<GoRouter> boot(WidgetTester t, {String at = '/watch/downloads', void Function(Store s)? before}) async {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwdp');
    store = (await t.runAsync(() async {
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      before?.call(s);
      return s;
    }))!;
    final router = GoRouter(
      initialLocation: at,
      routes: [
        ShellRoute(
          builder: (_, s, child) => Shell(path: s.uri.path, child: child),
          routes: [GoRoute(path: '/home', pageBuilder: (_, s) => shellPage(s, const Text('Vesper home')))],
        ),
        watchRoutes,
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
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router)));
    await settle(t);
    return router;
  }

  testWidgets('empty, it says how downloads come here', (t) async {
    await boot(t);
    expect(find.text('Keep movies and episodes on this PC'), findsOneWidget);
    expect(find.text('Downloads'), findsWidgets, reason: 'the page, and its place in the side panel');
    await t.tap(find.text('Open folder'));
    expect(shown.single, endsWith(p.join('Videos', 'Vesper')));
  });

  testWidgets('on its way first, then series, then movies, with sizes and free space', (t) async {
    await boot(
      t,
      before: (s) {
        keep(s, _film, 'tt9000001', mb: 3);
        keep(s, _show, 'tt9100001:1:1', season: 1, episode: 1, name: 'Pilot');
        keep(s, _show, 'tt9100001:1:2', season: 1, episode: 2, name: 'Second Light');
        keep(s, _show, 'tt9100001:2:1', season: 2, episode: 1, name: 'Return');
        s.queueDownload(const WatchDownload(type: 'series', id: 'tt9100001', videoId: 'tt9100001:2:2', name: 'Northbound', season: 2, episode: 2, episodeName: 'Far Shore', size: 1000));
        s.updateDownload(s.downloadOf('series', 'tt9100001', 'tt9100001:2:2')!, state: DownloadState.paused, got: 400);
      },
    );
    expect(find.text('3 episodes and 1 movie · 9.0 MB on this PC · 400.00 GB free'), findsOneWidget);
    expect(find.text('Downloading · 0 of 1'), findsOneWidget);
    expect(find.text('Northbound · S2 E2 · Far Shore'), findsOneWidget);
    expect(find.textContaining('Paused'), findsOneWidget);
    expect(find.text('2 seasons · 3 episodes · 6.0 MB'), findsOneWidget);
    expect(find.text('The Glass Orchard'), findsOneWidget);
    double y(String text) => t.getTopLeft(find.text(text).last).dy;
    expect(y('Downloading · 0 of 1') < y('Series') && y('Series') < y('Movies'), isTrue);

    await t.tap(find.text('Movies').first);
    await settle(t);
    expect(find.text('2 seasons · 3 episodes · 6.0 MB'), findsNothing, reason: 'Movies alone');

    await t.tap(find.byTooltip('Resume'));
    await settle(t);
    expect(store.downloadOf('series', 'tt9100001', 'tt9100001:2:2')!.state, isNot(DownloadState.paused));
  });

  testWidgets('a series opens by season, and an episode plays from its file', (t) async {
    late WatchDownload pilot;
    await boot(
      t,
      before: (s) {
        pilot = keep(s, _show, 'tt9100001:1:1', season: 1, episode: 1, name: 'Pilot');
        keep(s, _show, 'tt9100001:1:2', season: 1, episode: 2, name: 'Second Light');
        keep(s, _show, 'tt9100001:2:1', season: 2, episode: 1, name: 'Return');
        s.markWatched(_show, [('tt9100001:1:1', 'S1 E1')]);
      },
    );
    await t.tap(find.bySemanticsLabel('Northbound').first);
    await settle(t);
    expect(find.text('Season 1 · 2 episodes · 4.0 MB'), findsOneWidget);
    expect(find.text('1. Pilot'), findsOneWidget);
    expect(find.textContaining('watched'), findsOneWidget);
    expect(find.text('1. Return'), findsNothing);
    await t.tap(find.text('Season 2'));
    await settle(t);
    expect(find.text('1. Return'), findsOneWidget);
    await t.tap(find.text('Season 1'));
    await settle(t);
    await t.tap(find.text('1. Pilot'));
    await settle(t);
    expect(played!.stream.url, pilot.path, reason: 'the file on this PC, no internet needed');
    expect(played!.videoId, 'tt9100001:1:1');
    expect(played!.label, 'S1 · E1');
  });

  testWidgets('a film plays from its file, and Delete asks before the file goes', (t) async {
    late WatchDownload film;
    await boot(t, before: (s) => film = keep(s, _film, 'tt9000001'));
    await t.tap(find.text('THE GLASS ORCHARD'), buttons: kSecondaryMouseButton);
    await settle(t);
    await t.tap(find.text('Show in folder'));
    await settle(t);
    expect(shown.single, film.path);
    await t.tap(find.text('THE GLASS ORCHARD'), buttons: kSecondaryMouseButton);
    await settle(t);
    await t.tap(find.text('Delete'));
    await settle(t);
    expect(find.text('Delete The Glass Orchard?'), findsOneWidget);
    await t.tap(find.text('Delete').last);
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await settle(t);
    expect(store.downloads(), isEmpty);
    expect(File(film.path!).existsSync(), isFalse);
    expect(find.text('Keep movies and episodes on this PC'), findsOneWidget);
  });

  testWidgets('in a series, Select picks episodes, or the watched ones, and deletes only those after asking', (t) async {
    await boot(
      t,
      before: (s) {
        keep(s, _show, 'tt9100001:1:1', season: 1, episode: 1, name: 'Pilot');
        keep(s, _show, 'tt9100001:1:2', season: 1, episode: 2, name: 'Second Light');
        keep(s, _show, 'tt9100001:1:3', season: 1, episode: 3, name: 'Third');
        s.markWatched(_show, [('tt9100001:1:1', 'S1 E1')]);
      },
    );
    await t.tap(find.bySemanticsLabel('Northbound').first);
    await settle(t);
    await t.tap(find.text('Select'));
    await settle(t);
    expect(find.text('Pick what to delete'), findsOneWidget);
    await t.tap(find.text('Pick watched'));
    await settle(t);
    expect(find.text('1 picked'), findsOneWidget);
    await t.tap(find.text('3. Third'));
    await settle(t);
    expect(find.text('2 picked'), findsOneWidget);
    expect(played, isNull, reason: 'a tap picks while picking, it never plays');
    await t.tap(find.text('Delete 2'));
    await settle(t);
    expect(find.text('Delete 2 episodes?'), findsOneWidget);
    await t.tap(find.text('Delete').last);
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await settle(t);
    expect([for (final d in store.downloads()) d.videoId], ['tt9100001:1:2']);
    expect(find.text('Select'), findsOneWidget, reason: 'picking ends once they are gone');
  });

  testWidgets('on Downloads, Select picks films and whole series, and Pick all takes what is in view', (t) async {
    await boot(
      t,
      before: (s) {
        keep(s, _film, 'tt9000001');
        keep(s, _show, 'tt9100001:1:1', season: 1, episode: 1, name: 'Pilot');
        keep(s, _show, 'tt9100001:1:2', season: 1, episode: 2, name: 'Second Light');
      },
    );
    await t.tap(find.text('Select'));
    await settle(t);
    await t.tap(find.text('Pick all'));
    await settle(t);
    expect(find.text('2 picked'), findsOneWidget);
    await t.tap(find.text('THE GLASS ORCHARD'));
    await settle(t);
    expect(find.text('1 picked'), findsOneWidget);
    await t.tap(find.text('Delete 1'));
    await settle(t);
    expect(find.text('Delete 1 series?'), findsOneWidget);
    await t.tap(find.text('Delete').last);
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await settle(t);
    expect([for (final d in store.downloads()) d.videoId], ['tt9000001'], reason: 'the whole series went, the film stayed');
  });

  test('a download says how it is going in plain words', () {
    const d = WatchDownload(type: 'movie', id: 'a', videoId: 'a', name: 'A', size: 2 * 1024 * 1024 * 1024, quality: 2160, state: DownloadState.downloading);
    expect(downloadLine(d, (got: 1024 * 1024 * 1024, size: 2 * 1024 * 1024 * 1024, speed: 20 * 1024 * 1024)), '1.00 GB of 2.00 GB · 20.0 MB/s · about 51 s left · 4K');
    expect(downloadLine(d, null), 'Waiting · 0 KB of 2.00 GB');
    expect(leftAt(3 * 3600 * 1024, 1024), 'about 3 h 0 min left');
  });
}
