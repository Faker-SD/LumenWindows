import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

Map<String, Object?> _streamsFor(String host) => {
  'streams': [
    {'name': '[TB⚡] $host\n1080p', 'description': 'Northbound.S01E03.1080p.WEB\n💾 3 GB', 'url': 'https://cdn.example.test/$host/token-1'},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  late Set<String> dead;
  late Map<String, Duration> slow;
  late List<String> asked;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vsl');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    dead = {};
    slow = {};
    asked = [];
    clearStreamCache();
    addonHttp = MockClient((r) async {
      final host = r.url.host;
      asked.add('$host${r.url.path}');
      if (slow[host] case final d?) await Future<void>.delayed(d);
      if (r.url.path.endsWith('/manifest.json')) return _json(host.startsWith('meta') ? fakeManifest : fakeStreamManifest);
      if (dead.contains(host)) throw const SocketException('down');
      if (r.url.path.contains('/stream/')) return _json(_streamsFor(host));
      return http.Response('missing', 404);
    });
  });
  tearDown(() {
    addonHttp = null;
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('every stream addon is asked at once, and each fills in as it answers', () async {
    await s.addAddon('https://meta.example.test/m/manifest.json');
    await s.addAddon('https://a.example.test/k/manifest.json');
    await s.addAddon('https://b.example.test/k/manifest.json');
    slow['a.example.test'] = const Duration(milliseconds: 300);
    final seen = <String>[];
    final done = s.loadStreams('series', 'tt9100001:1:3', (groups) => seen.add(groups.map((g) => g.loading ? '.' : '${g.streams.length}').join()));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(seen.first, '..', reason: 'only the two stream addons, both waiting');
    expect(seen.last, '.1', reason: 'b is in while a waits');
    await done;
    expect(seen.last, '11');
    expect(asked.where((a) => a.startsWith('meta.') && a.contains('/stream/')), isEmpty);
    expect(asked.where((a) => a.contains('/stream/series/tt9100001%3A1%3A3.json') || a.contains('/stream/series/tt9100001:1:3.json')), hasLength(2));
  });

  test('a dead addon says why and the rest still list', () async {
    await s.addAddon('https://a.example.test/k/manifest.json');
    await s.addAddon('https://b.example.test/k/manifest.json');
    dead.add('a.example.test');
    late List<StreamGroup> last;
    await s.loadStreams('movie', 'tt9000001', (g) => last = g);
    expect(last.first.problem, addonFailure(AddonProblem.unreachable));
    expect(last.last.streams.single.instant, isTrue);
  });

  test('streams stay in memory for a while, never on disk', () async {
    await s.addAddon('https://a.example.test/k/manifest.json');
    await s.loadStreams('movie', 'tt9000001', (_) {});
    final n = asked.length;
    late List<StreamGroup> again;
    await s.loadStreams('movie', 'tt9000001', (g) => again = g);
    expect(asked.length, n, reason: 'the second look is answered from memory');
    expect(again.single.streams, hasLength(1));
    s.db.execute('PRAGMA me.wal_checkpoint(TRUNCATE)');
    final bytes = latin1.decode(File(profileFile(s.dbPath, activeProfile(s.db))).readAsBytesSync(), allowInvalid: true);
    expect(bytes, isNot(contains('token-1')));
    await s.loadStreams('movie', 'tt9000001', (_) {}, fresh: true);
    expect(asked.length, greaterThan(n), reason: 'Refresh asks again');
  });

  test('another profile never sees streams kept for this one', () async {
    await s.addAddon('https://a.example.test/k/manifest.json');
    await s.loadStreams('movie', 'tt9000001', (_) {});
    final other = s.createProfile('Sam')!;
    s.switchProfile(other);
    await s.addAddon('https://b.example.test/k/manifest.json');
    late List<StreamGroup> theirs;
    await s.loadStreams('movie', 'tt9000001', (g) => theirs = g);
    expect(theirs.single.addonName, 'Test Streams');
    expect(theirs.single.streams.single.label, contains('b.example.test'), reason: "asked again, with this profile's own addon");
  });

  test('with no stream addons there is nothing to wait for', () async {
    await s.addAddon('https://meta.example.test/m/manifest.json');
    List<StreamGroup>? last;
    await s.loadStreams('movie', 'tt9000001', (g) => last = g);
    expect(last, isEmpty);
  });
}
