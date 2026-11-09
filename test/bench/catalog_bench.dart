// Times Vesper Catalog against a fake TMDB that answers like the real one: each
// request takes 150 ms, and past 40 requests in a second it says "too many"
// (429) and asks to wait a second, as TMDB does. No network is used.
//   flutter test test/bench/catalog_bench.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:vesper/core/addons/vesper_catalog.dart';

const _delay = Duration(milliseconds: 150);
const _perSecond = 40;

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', if (status == 429) 'retry-after': '1'});

Map<String, Object?> _season(int show, int n) => {
  'season_number': n,
  'episodes': [
    for (var e = 1; e <= 10; e++) {'season_number': n, 'episode_number': e, 'name': 'S$n E$e', 'air_date': '2020-01-0${e % 9 + 1}'},
  ],
};

void main() {
  final starts = <DateTime>[];
  var refused = 0;
  var asked = 0;
  // Shows 7xxxxx have xxxxx % 100 seasons, plus Specials.
  int seasonsOf(int show) => show % 100;

  http.Response answer(Uri u) {
    final path = u.path.replaceFirst('/3', '');
    final q = u.queryParameters;
    if (path == '/genre/tv/list' || path == '/genre/movie/list') {
      return _json({
        'genres': [
          {'id': 18, 'name': 'Drama'},
        ],
      });
    }
    if (RegExp(r'^/(discover|trending|movie/[a-z_]+|tv/[a-z_]+)').hasMatch(path) && !path.contains('external_ids')) {
      // Each list its own titles, so nothing is remembered from another.
      final page = int.parse(q['page'] ?? '1');
      final row = '$path ${q['with_watch_providers']} ${q['with_genres']} ${q['with_original_language']}'.hashCode % 9000 + 1;
      return _json({
        'results': [
          for (var i = 0; i < 20; i++) {'id': row * 100000 + page * 100 + i, 'name': 'Show $i', 'poster_path': '/p.jpg', 'first_air_date': '2020-01-01'},
        ],
      });
    }
    if (RegExp(r'^/(?:tv|movie)/(\d+)/external_ids$').firstMatch(path) case final m?) return _json({'imdb_id': 'tt${m[1]!.padLeft(7, '0')}'});
    if (RegExp(r'^/find/tt(\d+)$').firstMatch(path) case final m?) {
      return _json({
        'movie_results': [],
        'tv_results': [
          {'id': int.parse(m[1]!)},
        ],
      });
    }
    if (RegExp(r'^/tv/(\d+)/season/(\d+)$').firstMatch(path) case final m?) return _json(_season(int.parse(m[1]!), int.parse(m[2]!)));
    if (RegExp(r'^/tv/(\d+)$').firstMatch(path) case final m?) {
      final show = int.parse(m[1]!);
      final appended = (q['append_to_response'] ?? '').split(',');
      return _json({
        'id': show,
        'name': 'Show $show',
        'status': 'Ended',
        'first_air_date': '2010-01-01',
        'seasons': [
          for (var n = 0; n <= seasonsOf(show); n++) {'season_number': n},
        ],
        for (final a in appended)
          if (RegExp(r'^season/(\d+)$').firstMatch(a) case final s? when int.parse(s[1]!) <= seasonsOf(show)) a: _season(show, int.parse(s[1]!)),
      });
    }
    return http.Response('missing', 404);
  }

  MockClient tmdb() => MockClient((r) async {
    asked++;
    final now = DateTime.now();
    starts.removeWhere((t) => now.difference(t) >= const Duration(seconds: 1));
    starts.add(now);
    await Future<void>.delayed(_delay);
    if (starts.length > _perSecond) {
      refused++;
      return _json({'status_message': 'Too many requests'}, 429);
    }
    return answer(r.url);
  });

  Future<void> quiet() => Future<void>.delayed(const Duration(seconds: 2));

  VesperCatalogClient client([Map<String, Map<int, String>>? memory]) {
    final kept = memory ?? {};
    return VesperCatalogClient(
      'fakekey0123456789',
      client: tmdb(),
      recall: (m, ids) => {for (final i in ids) i: ?kept[m]?[i]},
      remember: (m, ids) => (kept[m] ??= {}).addAll(ids),
      recallTmdb: (m, imdb) => kept[m]?.entries.where((e) => e.value == imdb).firstOrNull?.key,
    );
  }

  Future<int> timed(Future<Object?> Function() f) async {
    final w = Stopwatch()..start();
    await f();
    return w.elapsedMilliseconds;
  }

  void report(String what, int ms) {
    // ignore: avoid_print
    print('${what.padRight(58)} ${'$ms'.padLeft(6)} ms   asked $asked, refused $refused');
    asked = 0;
    refused = 0;
  }

  setUp(() async {
    forgetCatalogMemory();
    await quiet();
    asked = 0;
    refused = 0;
  });

  test('See all, next page of 20 new titles', () async {
    await client().manifest();
    asked = 0;
    report('See all page 2, nothing remembered', await timed(() => client().fetch('catalog/series/vc.netflix/skip=20.json')));
  });

  test('See all, next page while Home fills its rows', () async {
    await client().manifest();
    asked = 0;
    // A first start: every row at once, as Home asks, nothing remembered.
    final rows = [for (final l in catalogLists) client().fetch('catalog/${l.type}/${l.id}.json').then((_) {}, onError: (Object _) {})];
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final ms = await timed(() => client().fetch('catalog/series/vc.netflix/skip=20.json'));
    report('See all page 2 while Home fills ${rows.length} rows', ms);
    report('  then Home finishing', await timed(() => Future.wait(rows)));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('A series with 6 seasons and Specials', () async {
    final memory = <String, Map<int, String>>{};
    report('Series page, 6 seasons, opened from a search', await timed(() => client(memory).fetch('meta/series/tt0700006.json')));
    await quiet();
    forgetCatalogMemory();
    asked = 0;
    // Seen in a row first, so its TMDB id is remembered.
    memory['tv'] = {700106: 'tt0700106'};
    report('Series page, 6 seasons, its row seen first', await timed(() => client(memory).fetch('meta/series/tt0700106.json')));
  });

  test('Finding a TMDB id by IMDb id in a full memory of 20,000', () async {
    final db = sqlite3.openInMemory();
    db.execute('CREATE TABLE tmdb_imdb (kind TEXT NOT NULL, tmdb_id INTEGER NOT NULL, imdb_id TEXT, checked_at INTEGER NOT NULL, PRIMARY KEY (kind, tmdb_id)) WITHOUT ROWID');
    final add = db.prepare('INSERT INTO tmdb_imdb VALUES (?, ?, ?, ?)');
    for (var i = 0; i < 20000; i++) {
      add.execute([i.isEven ? 'tv' : 'movie', i, 'tt${i.toString().padLeft(7, '0')}', i]);
    }
    add.close();
    final w = Stopwatch()..start();
    for (var i = 0; i < 100; i++) {
      db.select('SELECT tmdb_id FROM tmdb_imdb WHERE kind = ? AND imdb_id = ? ORDER BY checked_at DESC LIMIT 1', ['tv', 'tt${(i * 197 % 20000).toString().padLeft(7, '0')}']);
    }
    // ignore: avoid_print
    print('${'One lookup, average of 100'.padRight(58)} ${(w.elapsedMicroseconds / 100 / 1000).toStringAsFixed(2).padLeft(6)} ms');
    db.close();
  });

  test('A long series with 30 seasons', () async {
    report('Series page, 30 seasons', await timed(() => client().fetch('meta/series/tt0700030.json')));
  });

  test('A series while Home fills its rows', () async {
    await client().manifest();
    asked = 0;
    final rows = [for (final l in catalogLists) client().fetch('catalog/${l.type}/${l.id}.json').then((_) {}, onError: (Object _) {})];
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final ms = await timed(() => client().fetch('meta/series/tt0700012.json'));
    report('Series page, 12 seasons, while Home fills ${rows.length} rows', ms);
    report('  then Home finishing', await timed(() => Future.wait(rows)));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
