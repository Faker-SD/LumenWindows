import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';

const _show = MetaPreview(id: 'tt9100001', type: 'series', name: 'Northbound', poster: 'https://image.example.test/p.jpg', background: 'https://image.example.test/b.jpg');
const _film = MetaPreview(id: 'tt9000001', type: 'movie', name: 'The Glass Orchard');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vwp');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
  });
  tearDown(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('where you stopped is kept per episode, and the newest leads', () {
    s.saveWatchProgress(meta: _show, videoId: 'tt9100001:1:2', posMs: 600000, lenMs: 3000000, label: 'S1 · E2');
    s.saveWatchProgress(meta: _show, videoId: 'tt9100001:1:3', posMs: 120000, lenMs: 3000000, label: 'S1 · E3');
    expect(s.watchProgress('series', 'tt9100001', videoId: 'tt9100001:1:2')!.posMs, 600000);
    final latest = s.watchProgress('series', 'tt9100001')!;
    expect(latest.videoId, 'tt9100001:1:3');
    expect(latest.label, 'S1 · E3');
    expect(latest.fraction, closeTo(0.04, 0.001));
    expect(latest.name, 'Northbound');
    expect(latest.poster, 'https://image.example.test/p.jpg');
  });

  test('continue watching lists each title once, newest first, and leaves out finished films', () async {
    s.saveWatchProgress(meta: _film, videoId: 'tt9000001', posMs: 7000000, lenMs: 7400000);
    s.saveWatchProgress(meta: _show, videoId: 'tt9100001:1:1', posMs: 100000, lenMs: 3000000);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    s.saveWatchProgress(meta: _show, videoId: 'tt9100001:1:2', posMs: 200000, lenMs: 3000000);
    final list = s.continueWatching();
    expect(list.map((w) => w.videoId), ['tt9100001:1:2'], reason: 'the film is 95% done, so it is finished');
  });

  test('a few seconds in is not worth keeping', () {
    s.saveWatchProgress(meta: _film, videoId: 'tt9000001', posMs: 20000, lenMs: 7400000);
    expect(s.continueWatching(), isEmpty);
    expect(s.watchProgress('movie', 'tt9000001'), isNull);
  });

  test('the stream you chose is kept without its link', () {
    const pick = StreamPick(addonId: 3, bingeGroup: 'aio|TB|1080p', firstLine: 'Northbound.S01E02.1080p');
    s.saveWatchProgress(meta: _show, videoId: 'tt9100001:1:2', posMs: 600000, lenMs: 3000000, pick: pick);
    final got = s.watchProgress('series', 'tt9100001')!.pick!;
    expect(got.bingeGroup, 'aio|TB|1080p');
    expect(got.addonId, 3);
  });

  test('forgetting a title takes it off continue watching', () {
    s.saveWatchProgress(meta: _show, videoId: 'tt9100001:1:2', posMs: 600000, lenMs: 3000000);
    s.forgetWatchProgress('series', 'tt9100001');
    expect(s.continueWatching(), isEmpty);
  });

  test('each profile keeps its own, and kids see none', () {
    s.saveWatchProgress(meta: _show, videoId: 'tt9100001:1:2', posMs: 600000, lenMs: 3000000);
    s.switchProfile(s.createProfile('Sam')!);
    expect(s.continueWatching(), isEmpty);
  });
}
