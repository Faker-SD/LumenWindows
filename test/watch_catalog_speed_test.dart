// How Vesper Catalog keeps pages and episode lists quick: fewer calls, and
// what a person waits on first. A fake TMDB, no network. Every title is made up.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/addons/vesper_catalog.dart';

const _key = 'fakekey0123456789';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

Map<String, Object?> _season(int n, int count) => {
  'season_number': n,
  'episodes': [
    for (var e = 1; e <= count; e++) {'season_number': n, 'episode_number': e, 'name': 'S$n E$e'},
  ],
};

void main() {
  final asked = <Uri>[];
  // How many seasons show 701 has, Specials as 0, and whether TMDB answers
  // seasons appended to its details.
  var seasons = 2;
  var appends = true;

  http.Response answer(Uri u) {
    final path = u.path.replaceFirst('/3', '');
    if (path == '/genre/movie/list' || path == '/genre/tv/list') {
      return _json({
        'genres': [
          {'id': 18, 'name': 'Drama'},
        ],
      });
    }
    if (path == '/discover/movie' || path == '/search/multi') {
      return _json({
        'results': [
          {'id': 1, 'media_type': 'movie', 'title': 'Film 1'},
        ],
      });
    }
    if (path == '/movie/1/external_ids') return _json({'imdb_id': 'tt0000001'});
    if (path == '/find/tt0000701') {
      return _json({
        'tv_results': [
          {'id': 701},
        ],
      });
    }
    if (path == '/tv/701') {
      return _json({
        'id': 701,
        'name': 'Harbor Lights',
        'seasons': [
          for (var n = 0; n <= seasons; n++) {'season_number': n},
        ],
        if (appends)
          for (final a in (u.queryParameters['append_to_response'] ?? '').split(','))
            if (a.startsWith('season/')) a: _season(int.parse(a.split('/').last), 2),
      });
    }
    if (RegExp(r'^/tv/701/season/(\d+)$').firstMatch(path) case final m?) return _json(_season(int.parse(m[1]!), 2));
    return http.Response('missing', 404);
  }

  MockClient tmdb() => MockClient((r) async {
    asked.add(r.url);
    return answer(r.url);
  });

  setUp(() {
    asked.clear();
    forgetCatalogMemory();
    seasons = 2;
    appends = true;
  });

  List<Uri> seasonCalls() => [for (final u in asked) if ((u.queryParameters['append_to_response'] ?? '').startsWith('season/')) u];

  test("a series' seasons come in one call, not one each", () async {
    final m = (await VesperCatalogClient(_key, client: tmdb()).meta('series', 'tt0000701'))!;
    expect(m.videos.length, 6);
    expect(asked.where((u) => u.path.contains('/season/')), isEmpty);
    expect(seasonCalls().single.queryParameters['append_to_response'], 'season/0,season/1,season/2');
  });

  test('a long series asks 20 seasons a call', () async {
    seasons = 44;
    final m = (await VesperCatalogClient(_key, client: tmdb()).meta('series', 'tt0000701'))!;
    expect(m.videos.length, 90);
    expect(seasonCalls().map((u) => u.queryParameters['append_to_response']!.split(',').length), [20, 20, 5]);
  });

  test('a season a reply leaves out is asked on its own', () async {
    appends = false;
    final m = (await VesperCatalogClient(_key, client: tmdb()).meta('series', 'tt0000701'))!;
    expect(m.videos.length, 6);
    expect(asked.where((u) => u.path.contains('/season/')).length, 3);
  });

  test('kept seasons are not asked again', () async {
    await VesperCatalogClient(_key, client: tmdb()).meta('series', 'tt0000701');
    asked.clear();
    await VesperCatalogClient(_key, client: tmdb()).meta('series', 'tt0000701');
    expect(seasonCalls(), isEmpty);
    expect(asked.where((u) => u.path.contains('/season/')), isEmpty);
  });

  test('a title whose TMDB id is remembered skips the lookup', () async {
    final c = VesperCatalogClient(_key, client: tmdb(), recallTmdb: (m, imdb) => m == 'tv' && imdb == 'tt0000701' ? 701 : null);
    expect((await c.meta('series', 'tt0000701'))!.name, 'Harbor Lights');
    expect(asked.where((u) => u.path.contains('/find/')), isEmpty);
  });

  test('what a person waits on goes ahead of rows filling in the background', () async {
    await VesperCatalogClient(_key, client: tmdb()).manifest();
    final hold = Completer<void>();
    final c = VesperCatalogClient(
      _key,
      client: MockClient((r) async {
        if (r.url.path.endsWith('/discover/movie')) await hold.future;
        return tmdb().get(r.url);
      }),
    );
    asked.clear();
    // 25 rows fill at once: 20 go, 5 wait.
    final rows = [for (var i = 0; i < 25; i++) c.catalog('movie', 'vc.netflix')];
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final search = c.catalog('movie', 'vc.popular', search: 'lantern');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    hold.complete();
    await Future.wait([...rows, search]);
    final lists = [for (final (i, u) in asked.indexed) if (u.path.endsWith('/discover/movie')) i];
    expect(lists.length, 25);
    expect(asked.indexWhere((u) => u.path.endsWith('/search/multi')), lessThan(lists[20]));
  });
}
