// How fast an episode's streams arrive: what Vesper adds on top of the
// addons, and what it starts early. Fake addons only, with real delays.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/log.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

const _key = 'DEBRIDKEY0123456789';

http.Response _json(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json; charset=utf-8'});

/// [n] streams from [host], each link signed with the made-up key.
Map<String, Object?> _streams(String host, int n) => {
  'streams': [
    for (var i = 0; i < n; i++)
      {
        'name': '[TB⚡] $host ${i.isEven ? '2160p' : '1080p'}',
        'description': '🎞️ Long.Road.S01E03.${i.isEven ? '2160p' : '1080p'}.WEB-DL-GRP$i\n📦 ${i % 9 + 1}.2 GB ⚙️ GRP$i\n🔍 Comet',
        'url': 'https://$host/$_key/playback/${'x' * 200}$i',
        'behaviorHints': {'bingeGroup': '$host|$i', 'filename': 'Long.Road.S01E03.GRP$i.mkv'},
      },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  late Map<String, Duration> wait;
  late Map<String, int> count;
  late Set<String> dead;
  late List<String> asked;
  late DateTime now;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vss');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    wait = {};
    count = {};
    dead = {};
    asked = [];
    now = DateTime(2026, 11, 5, 20);
    streamsNow = () => now;
    clearStreamCache();
    addonHttp = MockClient((r) async {
      final host = r.url.host;
      if (r.url.path.endsWith('/manifest.json')) return _json(fakeStreamManifest);
      asked.add('$host ${Uri.decodeComponent(r.url.path.split('/stream/').last)}');
      if (wait[host] case final d?) await Future<void>.delayed(d);
      if (dead.contains(host)) throw const SocketException('down');
      return _json(_streams(host, count[host] ?? 2));
    });
  });
  tearDown(() {
    addonHttp = null;
    streamsNow = DateTime.now;
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> addons(List<String> hosts) async {
    for (final h in hosts) {
      await s.addAddon('https://$h/$_key/manifest.json');
    }
  }

  test("a quick addon's streams arrive while a slow one is still asked, and are marked first", () async {
    await addons(['slow.example.test', 'quick.example.test']);
    wait['slow.example.test'] = const Duration(milliseconds: 400);
    wait['quick.example.test'] = const Duration(milliseconds: 20);
    final seen = <List<StreamGroup>>[];
    final done = s.loadStreams('series', 'tt9100001:1:3', seen.add);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect([for (final g in seen.last) g.loading], [true, false], reason: 'the slow one still asked, the quick one in');
    expect(seen.last.last.streams, hasLength(2));
    await done;
    final last = seen.last;
    expect([for (final g in last) g.addonName], ['Test Streams', 'Test Streams'], reason: "the chips keep the person's addon order");
    expect(last.last.arrived < last.first.arrived, isTrue, reason: 'the quick one answered first, so the list shows it first');
  });

  test('a second open is answered from memory at once, and the memory runs out', () async {
    await addons(['slow.example.test']);
    wait['slow.example.test'] = const Duration(milliseconds: 200);
    await s.loadStreams('movie', 'tt9000001', (_) {});
    expect(asked, hasLength(1));
    final clock = Stopwatch()..start();
    final calls = <List<StreamGroup>>[];
    await s.loadStreams('movie', 'tt9000001', calls.add);
    expect(clock.elapsedMilliseconds, lessThan(50));
    expect(calls, hasLength(1), reason: 'one answer, straight away');
    expect(calls.single.single.streams, hasLength(2));
    expect(asked, hasLength(1), reason: 'nothing asked again');

    now = now.add(streamsKeep - const Duration(seconds: 1));
    await s.loadStreams('movie', 'tt9000001', (_) {});
    expect(asked, hasLength(1), reason: 'still kept');
    now = now.add(const Duration(seconds: 2));
    await s.loadStreams('movie', 'tt9000001', (_) {});
    expect(asked, hasLength(2), reason: 'too old: asked again, so its links are fresh');
  });

  test('Back and open again while an addon is still asked joins that ask', () async {
    await addons(['slow.example.test']);
    wait['slow.example.test'] = const Duration(milliseconds: 300);
    final clock = Stopwatch()..start();
    unawaited(s.loadStreams('movie', 'tt9000001', (_) {}));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await s.loadStreams('movie', 'tt9000001', (_) {});
    expect(asked, hasLength(1), reason: 'not asked twice');
    expect(clock.elapsedMilliseconds, lessThan(390), reason: 'ready when the first ask is, not a whole wait after the second open');
  });

  test('a failure is shown but not kept, so the next open asks again', () async {
    await addons(['slow.example.test']);
    dead.add('slow.example.test');
    late List<StreamGroup> last;
    await s.loadStreams('movie', 'tt9000001', (g) => last = g);
    expect(last.single.problem, isNotNull);
    dead.clear();
    await s.loadStreams('movie', 'tt9000001', (g) => last = g);
    expect(asked, hasLength(2));
    expect(last.single.streams, hasLength(2));
  });

  test('asking ahead fills the memory, at most two titles at once, never twice', () async {
    await addons(['slow.example.test', 'quick.example.test']);
    wait['slow.example.test'] = const Duration(milliseconds: 200);
    s.streamsAhead('series', 'tt9100001:1:1');
    s.streamsAhead('series', 'tt9100001:1:1');
    s.streamsAhead('series', 'tt9100001:1:2');
    s.streamsAhead('series', 'tt9100001:1:3');
    await Future<void>.delayed(Duration.zero);
    expect(asked.map((a) => a.split(' ').last).toSet(), {'series/tt9100001:1:1.json', 'series/tt9100001:1:2.json'}, reason: 'the third is let go while two are asked: $asked');
    expect(asked, hasLength(4), reason: 'two titles, two addons each, each asked once');
    await Future<void>.delayed(const Duration(milliseconds: 260));

    // The click finds it all in memory.
    final calls = <List<StreamGroup>>[];
    await s.loadStreams('series', 'tt9100001:1:1', calls.add);
    expect(calls.single.every((g) => !g.loading && g.streams.length == 2), isTrue);
    expect(asked, hasLength(4));

    s.streamsAhead('series', 'tt9100001:1:1');
    await Future<void>.delayed(Duration.zero);
    expect(asked, hasLength(4), reason: 'already in memory, so nothing to ask');
    s.streamsAhead('series', 'tt9100001:1:3');
    await Future<void>.delayed(Duration.zero);
    expect(asked, hasLength(6), reason: 'with room again, the next one goes');
  });

  test('a click while the ask ahead is still out joins it', () async {
    await addons(['slow.example.test']);
    wait['slow.example.test'] = const Duration(milliseconds: 300);
    s.streamsAhead('movie', 'tt9000001');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final clock = Stopwatch()..start();
    await s.loadStreams('movie', 'tt9000001', (_) {});
    expect(asked, hasLength(1));
    expect(clock.elapsedMilliseconds, lessThan(250), reason: 'about 100 ms left of the 300, not 300 from the click');
  });

  test('the memory is capped', () async {
    await addons(['quick.example.test']);
    for (var i = 0; i <= streamsMost; i++) {
      await s.loadStreams('movie', 'tt90000$i', (_) {});
    }
    expect(asked, hasLength(streamsMost + 1));
    await s.loadStreams('movie', 'tt90000$streamsMost', (_) {});
    expect(asked, hasLength(streamsMost + 1), reason: 'the newest is kept');
    await s.loadStreams('movie', 'tt900000', (_) {});
    expect(asked, hasLength(streamsMost + 2), reason: 'the oldest made room');
  });

  test("a big reply is read off the UI, the same as on it", () async {
    await addons(['slow.example.test']);
    count['slow.example.test'] = 300;
    late List<StreamGroup> last;
    await s.loadStreams('movie', 'tt9000001', (g) => last = g);
    final inline = parseStreams(_streams('slow.example.test', 300), addonId: last.single.addonId, addonName: 'Test Streams');
    expect(last.single.streams, hasLength(300));
    expect([for (final x in last.single.streams) '${x.quality} ${x.sizeBytes} ${x.bingeGroup} ${x.instant}'], [for (final x in inline) '${x.quality} ${x.sizeBytes} ${x.bingeGroup} ${x.instant}']);
  });

  test('no link or key reaches the log or the disk', () async {
    final logs = Directory(p.join(dir.path, 'logs'));
    vlog.open(logs.path);
    addTearDown(vlog.close);
    await addons(['slow.example.test', 'down.example.test']);
    dead.add('down.example.test');
    count['slow.example.test'] = 120;
    await s.loadStreams('movie', 'tt9000001', (_) {});
    s.streamsAhead('series', 'tt9100001:1:1');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await vlog.flush();
    final said = (await vlog.recent(lines: 10000)).join('\n');
    for (final secret in [_key, 'slow.example.test', 'down.example.test', 'playback/']) {
      expect(said, isNot(contains(secret)), reason: secret);
    }
    s.db.execute('PRAGMA me.wal_checkpoint(TRUNCATE)');
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      final bytes = latin1.decode(f.readAsBytesSync(), allowInvalid: true);
      expect(bytes, isNot(contains('playback/')), reason: 'no stream link in ${p.basename(f.path)}');
      expect(bytes, isNot(contains(_key)), reason: 'no key in ${p.basename(f.path)}');
    }
    expect(File(profileFile(s.dbPath, activeProfile(s.db))).existsSync(), isTrue);
  });
}
