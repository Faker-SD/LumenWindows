import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/backup_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/data/title_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/sources/tmdb.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/titles.dart';
import 'package:vesper/ui/look.dart';

const _key = 'abc123testkey';

const _details = '''{
  "id": 603, "overview": "A hacker learns the truth.", "vote_average": 8.216, "vote_count": 25000, "backdrop_path": "/wide.jpg",
  "credits": {"cast": [{"name": "Ann Example"}, {"name": "Ben Sample"}, {"name": ""}]},
  "videos": {"results": [
    {"site": "Vimeo", "type": "Trailer", "key": "nope-nope"},
    {"site": "YouTube", "type": "Featurette", "key": "featurette1"},
    {"site": "YouTube", "type": "Teaser", "key": "teaser12345"},
    {"site": "YouTube", "type": "Trailer", "official": true, "key": "trailer1234"}
  ]},
  "recommendations": {"results": [{"title": "Dark Tide"}, {"title": "Not In Library"}, {"name": "Open Water"}, {"title": "The Matrix"}, {"title": "Hidden Film"}]}
}''';

String _results(List<Map<String, Object?>> r) => jsonEncode({'results': r});

/// Answers like TMDB and records every request.
class _Fake {
  final asked = <Uri>[];
  var search = _results([{'id': 603, 'title': 'The Matrix', 'release_date': '1999-03-31'}]);
  late final client = MockClient((r) async {
    asked.add(r.url);
    if (r.url.path.contains('/search/')) return http.Response(search, 200);
    if (r.url.path.endsWith('/configuration')) return http.Response('{}', r.url.queryParameters['api_key'] == 'bad' ? 401 : 200);
    return http.Response(_details, 200);
  });
}

/// A store with the score feed off, so nothing reaches for the network.
Store _offline(String path, String dir) {
  final db = openDb(path);
  db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [sportsEnabledPref, '0']);
  db.close();
  return Store(path, dir, dir);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('cleaning a title', () {
    test('drops provider tags, brackets and release words', () {
      expect(cleanTitle('EN - The Matrix (1999) [4K]'), ('The Matrix', 1999));
      expect(cleanTitle('|UK| Arrival 2016 1080p'), ('Arrival', 2016));
      expect(cleanTitle('The.Matrix.1999.1080p.BluRay'), ('The Matrix', 1999));
      expect(cleanTitle('[DE] Das Boot'), ('Das Boot', null));
    });

    test('keeps names a simple rule would damage', () {
      expect(cleanTitle('Alien: Covenant').$1, 'Alien: Covenant');
      expect(cleanTitle('Blade Runner 2049').$1, 'Blade Runner 2049');
      expect(cleanTitle('2012').$1, '2012');
    });

    test('a year already known wins', () => expect(cleanTitle('Dune (2021)', year: 1984).$2, 1984));
  });

  group('reading a reply', () {
    test('takes each field and prefers an official trailer', () {
      final d = parseDetails(_details);
      expect(d.id, 603);
      expect(d.overview, 'A hacker learns the truth.');
      expect(d.rating, 8.2);
      expect(d.cast, ['Ann Example', 'Ben Sample']);
      expect(d.trailer, 'trailer1234');
      expect(d.backdrop, 'https://image.tmdb.org/t/p/w1280/wide.jpg');
      expect(d.similar, contains('Open Water'));
    });

    test('a title with no votes has no rating', () => expect(parseDetails('{"id":1,"vote_average":0,"vote_count":0}').rating, isNull));

    test('a reply cannot point the browser or the image loader elsewhere', () {
      expect(trailerLink('trailer1234'), 'https://www.youtube.com/watch?v=trailer1234');
      expect(trailerLink('x&y=https://evil'), isNull);
      expect(parseDetails('{"id":1,"backdrop_path":"/../../evil"}').backdrop, isNull);
      expect(parseDetails('{"id":1,"videos":{"results":[{"site":"YouTube","type":"Trailer","key":"a/b?c=d"}]}}').trailer, isNull);
    });

    test('a broken reply is a failure, not a crash', () {
      expect(() => parseDetails('{"nothing": true}'), throwsA(isA<TmdbFailure>()));
    });
  });

  group('picking a match', () {
    test('needs the name, and a year within one', () {
      final rows = [
        {'id': 1, 'title': 'The Matrix Reloaded', 'release_date': '2003-05-15'},
        {'id': 2, 'title': 'The Matrix', 'release_date': '1999-03-31'},
      ];
      expect(pickMatch(rows, 'the matrix', 1999)?['id'], 2);
      expect(pickMatch(rows, 'The Matrix', 2000)?['id'], 2);
      expect(pickMatch(rows, 'The Matrix', 2021), isNull);
      expect(pickMatch(rows, 'Something Else', null), isNull);
    });

    test('spacing and punctuation do not matter', () {
      expect(pickMatch([{'id': 3, 'title': 'Spider-Man'}], 'Spiderman', null)?['id'], 3);
    });

    test('series use their name and first air date', () {
      expect(pickMatch([{'id': 4, 'name': 'Open Water', 'first_air_date': '2020-01-01'}], 'Open Water', 2020)?['id'], 4);
    });
  });

  group('the client', () {
    test('sends only the title, the year and the key', () async {
      final f = _Fake();
      await TmdbClient(_key, client: f.client).lookup('The Matrix', 1999, series: false);
      expect(f.asked.first.host, 'api.themoviedb.org');
      expect(f.asked.first.path, '/3/search/movie');
      expect(f.asked.first.queryParameters, {'query': 'The Matrix', 'include_adult': 'false', 'year': '1999', 'api_key': _key});
      expect(f.asked.last.path, '/3/movie/603');
      expect(f.asked.last.queryParameters['append_to_response'], 'credits,videos,recommendations');
    });

    test('a series searches tv and reads tv details', () async {
      final f = _Fake()..search = _results([{'id': 9, 'name': 'Open Water', 'first_air_date': '2020-02-02'}]);
      await TmdbClient(_key, client: f.client).lookup('Open Water', 2020, series: true);
      expect(f.asked.first.path, '/3/search/tv');
      expect(f.asked.first.queryParameters['first_air_date_year'], '2020');
      expect(f.asked.last.path, '/3/tv/9');
    });

    test('a long read token goes in a header, not the address', () async {
      Map<String, String>? headers;
      Uri? url;
      final c = MockClient((r) async {
        headers = r.headers;
        url = r.url;
        return http.Response('{}', 200);
      });
      await TmdbClient('eyJ.token', client: c).checkKey();
      expect(headers!['Authorization'], 'Bearer eyJ.token');
      expect(url.toString(), isNot(contains('eyJ')));
    });

    test('a network error never carries the key in its text', () async {
      final c = MockClient((r) async => throw http.ClientException('failed', r.url));
      try {
        await TmdbClient(_key, client: c).lookup('X', null, series: false);
        fail('should have thrown');
      } on TmdbFailure catch (e) {
        expect('$e', isNot(contains(_key)));
      }
    });

    test('no match means no details request', () async {
      final f = _Fake()..search = _results([{'id': 1, 'title': 'Other'}]);
      expect(await TmdbClient(_key, client: f.client).lookup('The Matrix', null, series: false), isNull);
      expect(f.asked, hasLength(1));
    });
  });

  group('on a title page', () {
    late Directory dir;
    late Store s;
    late _Fake f;

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      dir = Directory.systemTemp.createTempSync('vp');
      s = _offline(p.join(dir.path, 'v.db'), dir.path);
      f = _Fake();
      await s.writeSecret(tmdbKeyName, null);
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'T', 'file')");
      s.db.execute("INSERT INTO category (id, source_id, kind, name, hidden) VALUES (1, 1, 'movie', 'Films', 0), (2, 1, 'movie', 'Gone', 1)");
      s.db.execute('''INSERT INTO item (id, source_id, kind, category_id, name, title, year, seen_at) VALUES
        ('s1:m1', 1, 'movie', 1, 'EN - The Matrix (1999)', 'EN - The Matrix (1999)', 1999, 1),
        ('s1:m2', 1, 'movie', 1, 'EN - Dark Tide (2012) [HD]', 'EN - Dark Tide (2012) [HD]', 2012, 1),
        ('s1:m3', 1, 'movie', 2, 'Hidden Film', 'Hidden Film', NULL, 1),
        ('s1:t1', 1, 'series', NULL, 'Open Water', 'Open Water', NULL, 1)''');
      s.db.execute("INSERT INTO find (kind, ref, text) SELECT kind, id, title || ' ' || name FROM item");
    });

    tearDown(() {
      s.dispose();
      dir.deleteSync(recursive: true);
    });

    test('no key means no request at all', () async {
      await s.loadTitleInfo('s1:m1', client: f.client);
      expect(f.asked, isEmpty);
      expect(s.titleInfo('s1:m1'), isNull);
    });

    test('an empty key counts as no key', () async {
      await s.loadTitleInfo('s1:m1', client: f.client, key: '  ');
      expect(f.asked, isEmpty);
    });

    test('caches what it fetched and does not ask again', () async {
      await s.loadTitleInfo('s1:m1', client: f.client, key: _key);
      final i = s.titleInfo('s1:m1')!;
      expect(i.overview, 'A hacker learns the truth.');
      expect(i.rating, 8.2);
      expect(i.cast, ['Ann Example', 'Ben Sample']);
      expect(i.trailerUrl, contains('trailer1234'));
      expect(i.similar, contains('Dark Tide'));
      expect(s.backdropOf('s1:m1'), contains('wide.jpg'));
      final n = f.asked.length;
      await s.loadTitleInfo('s1:m1', client: f.client, key: _key);
      expect(f.asked, hasLength(n));
    });

    test('asks again after 30 days', () async {
      await s.loadTitleInfo('s1:m1', client: f.client, key: _key);
      s.db.execute('UPDATE title_info SET fetched_at = ?', [nowS() - 31 * 86400]);
      final n = f.asked.length;
      await s.loadTitleInfo('s1:m1', client: f.client, key: _key);
      expect(f.asked.length, greaterThan(n));
    });

    test('searches with the cleaned title', () async {
      await s.loadTitleInfo('s1:m1', client: f.client, key: _key);
      expect(f.asked.first.queryParameters['query'], 'The Matrix');
    });

    test('remembers no match, so the page does not ask on every visit', () async {
      f.search = _results([]);
      await s.loadTitleInfo('s1:m1', client: f.client, key: _key);
      final i = s.titleInfo('s1:m1')!;
      expect(i.tmdbId, isNull);
      expect(i.overview, isNull);
      final n = f.asked.length;
      await s.loadTitleInfo('s1:m1', client: f.client, key: _key);
      expect(f.asked, hasLength(n));
    });

    test('a failed request stores nothing', () async {
      await s.loadTitleInfo('s1:m1', client: MockClient((_) async => http.Response('down', 503)), key: _key);
      expect(s.titleInfo('s1:m1'), isNull);
    });

    test('a page for a channel asks nothing', () async {
      s.db.execute("INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES ('s1:l1', 1, 'live', 'Ch', 'Ch', 1)");
      await s.loadTitleInfo('s1:l1', client: f.client, key: _key);
      expect(f.asked, isEmpty);
    });

    test('more like this lists only titles in the library that may be shown', () async {
      await s.loadTitleInfo('s1:m1', client: f.client, key: _key);
      final like = s.moreLikeThis('s1:m1', s.titleInfo('s1:m1')!);
      expect(like.map((r) => r['id']), ['s1:m2']);
    });

    test('saving a key checks it first and keeps it in the keystore only', () async {
      expect(await s.saveTmdbKey('bad', client: f.client), 'TMDB did not accept this key.');
      expect(await s.readSecret(tmdbKeyName), isNull);
      expect(await s.saveTmdbKey(' $_key ', client: f.client), isNull);
      expect(await s.readSecret(tmdbKeyName), _key);
      expect(s.sql('SELECT value FROM pref').map((r) => r['value']), isNot(contains(_key)));
      expect(jsonEncode(buildBackup(s.db)), isNot(contains(_key)));
    });

    test('removing the key clears what was fetched, so nothing more loads from TMDB', () async {
      await s.saveTmdbKey(_key, client: f.client);
      await s.loadTitleInfo('s1:m1', client: f.client);
      expect(s.titleInfo('s1:m1'), isNotNull);
      await s.removeTmdbKey();
      expect(await s.readSecret(tmdbKeyName), isNull);
      expect(s.backdropOf('s1:m1'), isNull);
      expect(s.titleInfo('s1:m1'), isNull);
    });

    Future<void> page(WidgetTester t) async {
      t.view.physicalSize = const Size(1400, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: const Scaffold(body: TitleScreen(id: 's1:m1')))));
      await t.pump();
    }

    testWidgets('with nothing fetched the page is as it was', (t) async {
      await page(t);
      expect(find.text('Trailer'), findsNothing);
      expect(find.text('More like this'), findsNothing);
      expect(find.textContaining('With '), findsNothing);
      expect(find.text('Play'), findsOneWidget);
    });

    testWidgets('with details it shows them, and More like this lists only the library', (t) async {
      await t.runAsync(() => s.loadTitleInfo('s1:m1', client: f.client, key: _key));
      await page(t);
      expect(find.text('A hacker learns the truth.'), findsOneWidget);
      expect(find.text('1999  ·  ★ 8.2'), findsOneWidget);
      expect(find.text('With Ann Example, Ben Sample'), findsOneWidget);
      expect(find.text('Trailer'), findsOneWidget);
      expect(find.text('More like this'), findsOneWidget);
      expect(find.text('EN - Dark Tide (2012) [HD]'), findsWidgets);
      expect(find.text('Not In Library'), findsNothing);
    });

    testWidgets('a Kids profile gets no way out to the browser', (t) async {
      await t.runAsync(() => s.loadTitleInfo('s1:m1', client: f.client, key: _key));
      s.setPin('1234');
      s.switchProfile(s.createProfile('Bea', kids: true)!);
      await page(t);
      expect(find.text('A hacker learns the truth.'), findsOneWidget);
      expect(find.text('Trailer'), findsNothing);
    });

    test('forgetting a source forgets its details, because ids are reused', () async {
      await s.loadTitleInfo('s1:m1', client: f.client, key: _key);
      await s.forgetSource(1);
      expect(s.titleInfo('s1:m1'), isNull);
    });
  });
}
