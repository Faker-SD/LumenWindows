import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_rows.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/store.dart';

import 'watch_fixtures.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

Map<String, Object?> _manifest(String id, String name, {bool meta = true, bool search = true}) => {
  'id': id,
  'version': '1',
  'name': name,
  'types': ['movie', 'series'],
  'idPrefixes': ['tt'],
  'resources': ['catalog', if (meta) 'meta'],
  'catalogs': [
    {
      'type': 'movie',
      'id': 'top',
      'name': 'Popular',
      'extra': [
        if (search) {'name': 'search'},
      ],
    },
    {
      'type': 'movie',
      'id': 'year',
      'name': 'New',
      'extra': [
        {'name': 'genre', 'isRequired': true},
      ],
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  // Per host: what it answers, and how long it waits first.
  late Map<String, Object> replies;
  late Map<String, Duration> slow;
  late Set<String> dead;
  final asked = <String>[];

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vr');
    final path = p.join(dir.path, 'v.db');
    final db = openDb(path);
    db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [sportsEnabledPref, '0']);
    db.close();
    s = Store(path, dir.path, dir.path);
    replies = {};
    slow = {};
    dead = {};
    asked.clear();
    addonHttp = MockClient((r) async {
      final host = r.url.host;
      asked.add('$host${r.url.path}');
      if (slow[host] case final d?) await Future<void>.delayed(d);
      if (dead.contains(host) && !r.url.path.endsWith('/manifest.json')) throw const SocketException('down');
      final path = r.url.path;
      if (path.endsWith('/manifest.json')) return _json(replies['$host:manifest']!);
      if (path.contains('/catalog/movie/top/search=')) return _json(replies['$host:search'] ?? {'metas': []});
      if (path.endsWith('/catalog/movie/top.json')) return _json(replies['$host:top'] ?? fakeMovies);
      if (path.contains('/meta/')) return _json(replies['$host:meta'] ?? {'meta': null});
      return http.Response('missing', 404);
    });
  });
  tearDown(() {
    addonHttp = null;
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<int> add(String host, String name, {bool meta = true, bool search = true}) {
    replies['$host:manifest'] = _manifest('x.$host', name, meta: meta, search: search);
    return s.addAddon('https://$host/k/manifest.json');
  }

  test('a series row says series, even where its addon says shows', () {
    WatchRow row(String name, [String type = 'series']) => WatchRow(
      addonId: 1,
      addonName: 'A',
      catalog: AddonCatalog(type: type, id: 'x', name: name),
    );
    expect(row('Popular').title, 'Popular series');
    expect(row('Netflix shows').title, 'Netflix series');
    expect(row('Shows airing today').title, 'Series airing today');
    expect(row('Showtime').title, 'Showtime series');
    expect(row('Movie shows', 'movie').title, 'Movie shows');
    expect(row('Popular').kindTitle, 'Series');
  });

  test('rows come in addon order and skip ones needing extras', () async {
    await add('a.example.test', 'Alpha');
    final b = await add('b.example.test', 'Beta');
    replies['b.example.test:top'] = fakeShows;
    s.moveAddon(b, 0);
    List<WatchRow> last = [];
    await s.loadHomeRows((rows) => last = rows);
    expect(last.map((r) => '${r.addonName} ${r.catalog.id}'), ['Beta top', 'Alpha top']);
    expect(last.first.items.first.name, 'Northbound');
    expect(last.last.items.first.name, 'The Glass Orchard');
  });

  test('a dead addon gives a row with a problem, and others still fill', () async {
    await add('a.example.test', 'Alpha');
    await add('b.example.test', 'Beta');
    dead.add('a.example.test');
    List<WatchRow> last = [];
    await s.loadHomeRows((rows) => last = rows);
    expect(last.first.problem, addonFailure(AddonProblem.unreachable));
    expect(last.first.items, isEmpty);
    expect(last.last.problem, isNull);
    expect(last.last.items, isNotEmpty);
  });

  test('each row shows as soon as it lands', () async {
    await add('a.example.test', 'Alpha');
    await add('b.example.test', 'Beta');
    slow['a.example.test'] = const Duration(milliseconds: 300);
    final seen = <String>[];
    final done = s.loadHomeRows((rows) => seen.add(rows.map((r) => r.items.isEmpty ? '-' : '+').join()));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(seen.last, '-+', reason: 'Beta is in while Alpha still waits');
    await done;
    expect(seen.last, '++');
  });

  test('the order is kept by add-on, not by this device, and collections take places among the rows', () async {
    final alpha = await add('a.example.test', 'Alpha');
    await add('b.example.test', 'Beta');
    List<WatchRow> last = [];
    await s.loadHomeRows((rows) => last = rows);
    s.moveHomeRow(last.first.key, 1);
    final saved = jsonDecode(s.watchPref(watchRowsPref)!) as Map;
    expect(saved['order'], ['x.b.example.test movie top', 'x.a.example.test movie top']);
    // As the Vesper Setup page writes it, with a collection between the rows.
    s.setWatchPref(
      watchRowsPref,
      jsonEncode({
        'order': ['x.a.example.test movie top', 'collection:genres', 'x.b.example.test movie top'],
        'hidden': [],
      }),
    );
    expect(s.homeOrder, ['$alpha movie top', 'collection:genres', '${alpha + 1} movie top']);
    s.moveHomeRow('$alpha movie top', 1);
    expect(s.homeOrder, ['collection:genres', '${alpha + 1} movie top', '$alpha movie top'], reason: 'the collection stays before the row it was before');
    // Keys saved the old way still read, and are rewritten the shared way.
    s.setWatchPref(
      watchRowsPref,
      jsonEncode({
        'order': ['${alpha + 1} movie top'],
        'hidden': ['$alpha movie top'],
      }),
    );
    await s.loadHomeRows((rows) => last = rows);
    expect(jsonDecode(s.watchPref(watchRowsPref)!), {
      'order': ['x.b.example.test movie top'],
      'hidden': ['x.a.example.test movie top'],
    });
  });

  test('switched-off addons give no rows', () async {
    final a = await add('a.example.test', 'Alpha');
    s.setAddonOn(a, false);
    List<WatchRow> last = [WatchRow.empty];
    await s.loadHomeRows((rows) => last = rows);
    expect(last, isEmpty);
  });

  test('rows follow the saved order, and hidden rows are not asked for', () async {
    await add('a.example.test', 'Alpha');
    await add('b.example.test', 'Beta');
    replies['b.example.test:top'] = fakeShows;
    List<WatchRow> last = [];
    await s.loadHomeRows((rows) => last = rows);
    final keys = [for (final r in last) r.key];
    expect(keys, hasLength(2));
    expect(s.homeRowChoices().map((c) => c.title), ['Popular movies', 'Popular movies'], reason: 'one per addon, no network needed');

    s.moveHomeRow(keys.first, 1);
    await s.loadHomeRows((rows) => last = rows);
    expect(last.map((r) => r.addonName), ['Beta', 'Alpha']);
    expect(s.watchPref(watchRowsPref), isNotNull, reason: 'kept per profile');

    s.setHomeRowHidden(keys.last, true);
    asked.clear();
    await s.loadHomeRows((rows) => last = rows);
    expect(last.map((r) => r.addonName), ['Alpha'], reason: 'Beta first, but hidden');
    expect(asked.where((a) => a.startsWith('b.example.test')), isEmpty, reason: 'a hidden row is never fetched');
    expect([for (final c in s.homeRowChoices()) (c.addon, c.hidden)], [('Beta', true), ('Alpha', false)], reason: 'Settings lists every row');

    // Home's moves skip hidden rows; Settings' move past them.
    s.moveHomeRow(keys.first, -1);
    expect([for (final c in s.homeRowChoices()) c.addon], ['Beta', 'Alpha'], reason: 'nothing shown above it');
    s.moveHomeRow(keys.first, -1, skipHidden: false);
    expect([for (final c in s.homeRowChoices()) c.addon], ['Alpha', 'Beta']);
    s.moveHomeRow(keys.first, -1, skipHidden: false);
    expect([for (final c in s.homeRowChoices()) c.addon], ['Alpha', 'Beta'], reason: 'already first');

    s.showHiddenHomeRows();
    expect(s.homeRowChoices().every((c) => !c.hidden), isTrue);
    s.reorderHomeRows([keys.last, keys.first]);
    expect([for (final c in s.homeRowChoices()) c.addon], ['Beta', 'Alpha']);
  });

  test('details take the first good answer', () async {
    await add('a.example.test', 'Alpha');
    await add('b.example.test', 'Beta');
    replies['a.example.test:meta'] = fakeMovieMeta;
    replies['b.example.test:meta'] = {
      'meta': {'id': 'tt9000001', 'type': 'movie', 'name': 'Quick Answer'},
    };
    slow['a.example.test'] = const Duration(seconds: 2);
    final watch = Stopwatch()..start();
    final m = await s.loadMeta('movie', 'tt9000001', preferFor: const Duration(milliseconds: 200));
    expect(m!.name, 'Quick Answer');
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test('the first addon in order wins when it answers in time', () async {
    await add('a.example.test', 'Alpha');
    await add('b.example.test', 'Beta');
    replies['a.example.test:meta'] = fakeMovieMeta;
    replies['b.example.test:meta'] = {
      'meta': {'id': 'tt9000001', 'type': 'movie', 'name': 'Quick Answer'},
    };
    slow['a.example.test'] = const Duration(milliseconds: 300);
    expect((await s.loadMeta('movie', 'tt9000001'))!.director, ['Wren Okafor']);
  });

  test('a later addon wins at once when the first one fails', () async {
    await add('a.example.test', 'Alpha');
    await add('b.example.test', 'Beta');
    replies['b.example.test:meta'] = {
      'meta': {'id': 'tt9000001', 'type': 'movie', 'name': 'Quick Answer'},
    };
    dead.add('a.example.test');
    final watch = Stopwatch()..start();
    expect((await s.loadMeta('movie', 'tt9000001'))!.name, 'Quick Answer');
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test('details skip addons that do not serve them', () async {
    await add('a.example.test', 'Alpha', meta: false);
    await add('b.example.test', 'Beta');
    replies['b.example.test:meta'] = fakeMovieMeta;
    expect((await s.loadMeta('movie', 'tt9000001'))!.director, ['Wren Okafor']);
    expect(asked.where((a) => a.startsWith('a.example.test') && a.contains('/meta/')), isEmpty);
    expect(await s.loadMeta('movie', 'kitsu:1'), isNull, reason: 'nobody serves kitsu ids');
  });

  test('search asks only searchable catalogs', () async {
    await add('a.example.test', 'Alpha');
    await add('b.example.test', 'Beta', search: false);
    replies['a.example.test:search'] = fakeShows;
    List<WatchRow> last = [];
    await s.searchWatch('north', (rows) => last = rows);
    expect(last.map((r) => r.addonName), ['Alpha']);
    expect(last.single.items.first.name, 'Northbound');
    expect(asked.where((a) => a.contains('search=')), hasLength(1));
  });
}
