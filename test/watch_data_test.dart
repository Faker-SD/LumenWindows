import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/addon_client.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/data/watch_progress_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/log.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';

import 'watch_fixtures.dart';

const _link = 'https://a.example.test/abc/manifest.json';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

/// A fake addon. [down] makes every request fail as if offline.
class _Fake {
  bool down = false;
  int asked = 0;
  Duration? wait;
  Object movies = fakeMovies;
  Object manifest = fakeManifest;
  Object? Function(String host)? manifestFor;
  late final client = MockClient((r) async {
    asked++;
    if (wait case final w?) await Future<void>.delayed(w);
    if (down) throw const SocketException('offline');
    final path = r.url.path;
    if (path.endsWith('/manifest.json')) return _json(manifestFor?.call(r.url.host) ?? manifest);
    if (path.endsWith('/catalog/movie/top.json')) return _json(movies);
    if (path.endsWith('/catalog/series/top.json')) return _json(fakeShows);
    return http.Response('missing', 404);
  });
}

Store _store(Directory dir) {
  final path = p.join(dir.path, 'v.db');
  final db = openDb(path);
  db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [sportsEnabledPref, '0']);
  db.close();
  return Store(path, dir.path, dir.path);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  late _Fake fake;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vw');
    s = _store(dir);
    fake = _Fake();
    addonHttp = fake.client;
  });
  tearDown(() {
    addonHttp = null;
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  String profileBytes() => latin1.decode(File(profileFile(s.dbPath, activeProfile(s.db))).readAsBytesSync(), allowInvalid: true);

  test('adding keeps the manifest, and the link only in the keystore', () async {
    final id = await s.addAddon(_link);
    final list = s.watchAddons();
    expect(list.single.id, id);
    expect(list.single.manifest.name, 'Test Meta');
    expect(list.single.enabled, isTrue);
    s.db.execute('PRAGMA me.wal_checkpoint(TRUNCATE)');
    expect(profileBytes(), isNot(contains('a.example.test')));
    expect(File(s.dbPath).readAsStringSync(encoding: latin1), isNot(contains('a.example.test')));
    expect(await s.readSecret(addonSecretName(activeProfile(s.db), id)), 'https://a.example.test/abc');
    expect((await s.addonClient(id))!.base, 'https://a.example.test/abc');
  });

  test('pasting the same addon twice keeps one', () async {
    final a = await s.addAddon(_link);
    final b = await s.addAddon('stremio://a.example.test/abc/');
    expect(b, a);
    expect(s.watchAddons(), hasLength(1));
  });

  test('a bad link throws a worded failure and saves nothing', () async {
    await expectLater(s.addAddon('not a link'), throwsA(isA<AddonFailure>().having((e) => e.problem, 'problem', AddonProblem.notAddon)));
    fake.down = true;
    await expectLater(s.addAddon(_link), throwsA(isA<AddonFailure>().having((e) => e.problem, 'problem', AddonProblem.unreachable)));
    expect(s.watchAddons(), isEmpty);
  });

  test('switching off, moving and removing', () async {
    final a = await s.addAddon(_link);
    final b = await s.addAddon('https://b.example.test/x/manifest.json');
    expect(s.watchAddons().map((w) => w.id), [a, b]);
    s.moveAddon(b, 0);
    expect(s.watchAddons().map((w) => w.id), [b, a]);
    s.setAddonOn(b, false);
    expect(s.watchAddons(enabledOnly: true).map((w) => w.id), [a]);
    await s.watchFetch(a, 'catalog/movie/top.json', parseMetas);
    await s.removeAddon(a);
    expect(s.watchAddons().map((w) => w.id), [b]);
    expect(await s.readSecret(addonSecretName(activeProfile(s.db), a)), isNull);
    expect(s.sql('SELECT * FROM addon_cache WHERE addon_id = ?', [a]), isEmpty);
  });

  test('the cache answers with the network down', () async {
    final id = await s.addAddon(_link);
    final first = await s.watchFetch(id, 'catalog/movie/top.json', parseMetas);
    expect(first!.map((m) => m.name), contains('Ember Line'));
    fake.down = true;
    final again = await s.watchFetch(id, 'catalog/movie/top.json', parseMetas, fresh: Duration.zero);
    expect(again!.map((m) => m.name), first.map((m) => m.name));
    await expectLater(s.watchFetch(id, 'catalog/series/top.json', parseMetas), throwsA(isA<AddonFailure>()));
  });

  test('a fresh cache does not ask the network, a stale one tells onFresh', () async {
    final id = await s.addAddon(_link);
    await s.watchFetch(id, 'catalog/movie/top.json', parseMetas);
    final asked = fake.asked;
    await s.watchFetch(id, 'catalog/movie/top.json', parseMetas);
    expect(fake.asked, asked);
    fake.movies = fakeShows;
    List<MetaPreview>? newer;
    final old = await s.watchFetch(id, 'catalog/movie/top.json', parseMetas, fresh: Duration.zero, onFresh: (v) => newer = v);
    expect(old!.first.name, 'The Glass Orchard');
    await pumpEventQueue();
    expect(newer!.first.name, 'Northbound');
  });

  test('a kids profile sees no addons, and addons belong to one profile', () async {
    await s.addAddon(_link);
    s.setPin('1234');
    final kid = s.createProfile('Bea', kids: true)!;
    final grown = s.createProfile('Sam')!;
    s.switchProfile(kid);
    expect(s.kidsLocked, isTrue);
    expect(s.watchAddons(), isEmpty);
    await expectLater(s.addAddon(_link), throwsA(isA<AddonFailure>()));
    s.relock();
    s.switchProfile(grown);
    expect(s.watchAddons(), isEmpty, reason: 'a new profile starts with no addons');
  });

  test('refresh saves what the addon offers now', () async {
    final id = await s.addAddon(_link);
    await s.watchFetch(id, 'catalog/movie/top.json', parseMetas);
    expect(s.watchAddons().single.manifest.catalogs, hasLength(3));
    fake.manifest = {...fakeManifest, 'catalogs': [(fakeManifest['catalogs']! as List).first]};
    await s.refreshAddon(id);
    expect(s.watchAddons().single.manifest.catalogs, hasLength(1));
    expect(s.sql('SELECT * FROM addon_cache WHERE addon_id = ?', [id]), isEmpty, reason: 'old replies go with the old lists');
    fake.down = true;
    await expectLater(s.refreshAddon(id), throwsA(isA<AddonFailure>()));
    expect(s.watchAddons().single.manifest.catalogs, hasLength(1), reason: 'a failed refresh keeps what was there');
  });

  test('a reply that lands after a profile switch stays out of the new profile', () async {
    final id = await s.addAddon(_link);
    fake.wait = const Duration(milliseconds: 200);
    final late = s.watchFetch(id, 'catalog/movie/top.json', parseMetas);
    s.switchProfile(s.createProfile('Sam')!);
    await late.catchError((Object _) => null);
    expect(s.sql('SELECT * FROM addon_cache'), isEmpty);
  });

  test("a removed addon's late reply is not kept, and its id is not reused", () async {
    final id = await s.addAddon(_link);
    fake.wait = const Duration(milliseconds: 200);
    final late = s.watchFetch(id, 'catalog/movie/top.json', parseMetas);
    await s.removeAddon(id);
    await late.catchError((Object _) => null);
    expect(s.sql('SELECT * FROM addon_cache'), isEmpty);
    fake.wait = null;
    expect(await s.addAddon('https://b.example.test/x/manifest.json'), isNot(id));
  });

  test("artwork that holds an addon's own address is not kept with the place", () async {
    await s.addAddon(_link);
    const keyed = MetaPreview(id: 'tt1', type: 'movie', name: 'Keyed', poster: 'https://a.example.test/abc/poster/tt1.jpg', background: 'https://image.example.test/bg.jpg');
    s.saveWatchProgress(meta: keyed, videoId: 'tt1', posMs: 120000, lenMs: 600000);
    s.db.execute('PRAGMA me.wal_checkpoint(TRUNCATE)');
    expect(profileBytes(), isNot(contains('a.example.test/abc')));
    final w = s.watchProgress('movie', 'tt1')!;
    expect(w.poster, isNull);
    expect(w.background, 'https://image.example.test/bg.jpg', reason: 'other artwork stays');
  });

  test("the addon's own address inside a reply is never kept on disk, but still works", () async {
    final id = await s.addAddon(_link);
    fake.movies = {
      'metas': [
        {'id': 'tt1', 'type': 'movie', 'name': 'Keyed', 'poster': 'https://a.example.test/abc/poster/tt1.jpg'},
      ],
    };
    await s.watchFetch(id, 'catalog/movie/top.json', parseMetas);
    s.db.execute('PRAGMA me.wal_checkpoint(TRUNCATE)');
    expect(profileBytes(), isNot(contains('a.example.test/abc')));
    fake.down = true;
    final kept = await s.watchFetch(id, 'catalog/movie/top.json', parseMetas);
    expect(kept!.single.poster, 'https://a.example.test/abc/poster/tt1.jpg', reason: 'put back when read');
  });

  test('old replies are cleared out, searches soonest', () async {
    final id = await s.addAddon(_link);
    final old = nowS() - 2 * 86400;
    s.db.execute('INSERT INTO addon_cache (addon_id, path, body, fetched_at) VALUES (?, ?, ?, ?), (?, ?, ?, ?), (?, ?, ?, ?)', [id, 'catalog/movie/top/search=a.json', '{}', old, id, 'catalog/movie/top.json', '{}', old, id, 'meta/movie/tt1.json', '{}', nowS() - 40 * 86400]);
    s.pruneAddonCache();
    expect(s.sql('SELECT path FROM addon_cache').map((r) => r['path']), ['catalog/movie/top.json']);
  });

  test('deleting a profile forgets its addon links', () async {
    final first = activeProfile(s.db);
    final id = await s.addAddon(_link);
    s.switchProfile(s.createProfile('Sam')!);
    expect(s.deleteProfile(first), isTrue);
    await pumpEventQueue();
    expect(await s.readSecret(addonSecretName(first, id)), isNull);
  });

  test('every profile starts with the list and subtitle addons, once', () async {
    watchStartersOn = true;
    addTearDown(() => watchStartersOn = false);
    fake.manifestFor = (host) => host == 'v3-cinemeta.strem.io' ? {...fakeManifest, 'id': 'com.linvo.cinemeta', 'name': 'Cinemeta'} : (host == 'opensubtitles-v3.strem.io' ? {'id': 'org.stremio.opensubtitlesv3', 'name': 'OpenSubtitles v3', 'resources': ['subtitles'], 'types': ['movie', 'series'], 'catalogs': []} : null);
    fake.down = true;
    await s.addStarterAddons();
    expect(s.watchAddons(), isEmpty, reason: 'offline, so nothing yet');
    fake.down = false;
    await s.addStarterAddons();
    expect(s.watchAddons().map((a) => a.manifest.name), ['Cinemeta', 'OpenSubtitles v3']);
    await s.removeAddon(s.watchAddons().first.id);
    await s.addStarterAddons();
    expect(s.watchAddons().map((a) => a.manifest.name), ['OpenSubtitles v3'], reason: 'removed stays removed');
    s.setPin('1234');
    s.switchProfile(s.createProfile('Bea', kids: true)!);
    await s.addStarterAddons();
    s.relock();
    expect(s.sql('SELECT * FROM addon'), isEmpty, reason: 'kids get none');
  });

  test('each profile keeps its own small settings', () async {
    s.setWatchPref('watch.recent', '["north"]');
    expect(s.watchPref('watch.recent'), '["north"]');
    final other = s.createProfile('Sam')!;
    s.switchProfile(other);
    expect(s.watchPref('watch.recent'), isNull);
  });

  test("the addon's host never reaches the log", () async {
    final id = await s.addAddon(_link);
    fake.down = true;
    try {
      await s.watchFetch(id, 'catalog/series/top.json', parseMetas);
    } on AddonFailure catch (e) {
      vlog.info('watch', 'row failed: $e https://a.example.test/abc');
    }
    expect(vlog.clean('see https://a.example.test/abc/manifest.json'), isNot(contains('a.example.test')));
  });
}
