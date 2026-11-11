import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/addon_client.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/vesper_catalog.dart';
import 'package:vesper/core/addons/vesper_catalog_meta.dart';
import 'package:vesper/core/addons/watch_rows.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/catalog_data.dart';
import 'package:vesper/core/data/for_you_data.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/log.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/sources/tmdb.dart';
import 'package:vesper/core/store.dart';

// A made-up key. No real key or network is ever used here.
const _key = 'fakekey0123456789';

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

// Every title here is made up.
final _movieGenres = {
  'genres': [
    {'id': 18, 'name': 'Drama'},
    {'id': 35, 'name': 'Comedy'},
  ],
};
final _tvGenres = {
  'genres': [
    {'id': 18, 'name': 'Drama'},
    {'id': 10765, 'name': 'Sci-Fi & Fantasy'},
  ],
};

Map<String, Object?> _page(List<int> ids, {String media = 'movie'}) => {
  'page': 1,
  'results': [
    for (final id in ids)
      {
        'id': id,
        'media_type': media,
        if (media == 'movie') 'title': 'Film $id' else 'name': 'Show $id',
        if (media == 'movie') 'release_date': '2024-03-0${id % 9 + 1}' else 'first_air_date': '2019-01-01',
        'poster_path': '/p$id.jpg',
        'backdrop_path': '/b$id.jpg',
        'overview': 'About $id.',
        'vote_average': 7.25,
        'vote_count': 100,
        'genre_ids': [18],
      },
  ],
};

final _movieDetails = {
  'id': 501,
  'title': 'The Lantern Coast',
  'overview': 'A keeper waits for a ship.',
  'release_date': '2023-10-06',
  'runtime': 112,
  'status': 'Released',
  'vote_average': 7.84,
  'vote_count': 2400,
  'poster_path': '/poster.jpg',
  'backdrop_path': '/back.jpg',
  'original_language': 'fr',
  'spoken_languages': [
    {'iso_639_1': 'fr', 'english_name': 'French'},
  ],
  'genres': [
    {'id': 18, 'name': 'Drama'},
  ],
  'production_countries': [
    {'iso_3166_1': 'FR', 'name': 'France'},
  ],
  'credits': {
    'cast': [
      for (var i = 0; i < 25; i++) {'name': 'Actor $i', 'character': 'Part $i', 'profile_path': '/a$i.jpg'},
    ],
    'crew': [
      {'name': 'Ada Vale', 'job': 'Director', 'department': 'Directing'},
      {'name': 'Ben Roe', 'job': 'Screenplay', 'department': 'Writing'},
      {'name': 'Ben Roe', 'job': 'Story', 'department': 'Writing'},
    ],
  },
  'images': {
    'logos': [
      {'file_path': '/logo-de.png', 'iso_639_1': 'de', 'vote_average': 9},
      {'file_path': '/logo-en.svg', 'iso_639_1': 'en', 'vote_average': 8},
      {'file_path': '/logo-en.png', 'iso_639_1': 'en', 'vote_average': 5},
    ],
  },
  'videos': {
    'results': [
      {'site': 'YouTube', 'key': 'teaser12345', 'type': 'Teaser', 'official': true, 'name': 'Teaser'},
      {'site': 'YouTube', 'key': 'trailer1234', 'type': 'Trailer', 'official': true, 'name': 'Official trailer'},
      {'site': 'Vimeo', 'key': 'nope', 'type': 'Trailer'},
    ],
  },
  'release_dates': {
    'results': [
      {
        'iso_3166_1': 'GB',
        'release_dates': [
          {'certification': '12A', 'type': 3},
        ],
      },
      {
        'iso_3166_1': 'US',
        'release_dates': [
          {'certification': '', 'type': 1},
          {'certification': 'PG-13', 'type': 3},
        ],
      },
    ],
  },
};

final _showDetails = {
  'id': 701,
  'name': 'Harbor Lights',
  'overview': 'A town by the sea.',
  'first_air_date': '2019-04-02',
  'last_air_date': '2022-06-01',
  'status': 'Ended',
  'episode_run_time': [44],
  'vote_average': 8.1,
  'vote_count': 900,
  'poster_path': '/sp.jpg',
  'backdrop_path': '/sb.jpg',
  'genres': [
    {'id': 18, 'name': 'Drama'},
  ],
  'created_by': [
    {'name': 'Cara Holt'},
  ],
  'seasons': [
    {'season_number': 0, 'poster_path': '/s0.jpg'},
    {'season_number': 1, 'poster_path': '/s1.jpg'},
    {'season_number': 2},
  ],
  'aggregate_credits': {
    'cast': [
      {
        'name': 'Dee North',
        'profile_path': '/dn.jpg',
        'roles': [
          {'character': 'Mara'},
        ],
      },
    ],
    'crew': [
      {'name': 'Few Eps', 'department': 'Writing', 'total_episode_count': 2},
      {'name': 'Many Eps', 'department': 'Writing', 'total_episode_count': 20},
    ],
  },
  'content_ratings': {
    'results': [
      {'iso_3166_1': 'US', 'rating': 'TV-14'},
    ],
  },
};

Map<String, Object?> _season(int n, int count) => {
  'season_number': n,
  'episodes': [
    for (var e = 1; e <= count; e++) {'season_number': n, 'episode_number': e, 'name': 'S$n E$e', 'overview': 'Ep $e.', 'still_path': '/st$n$e.jpg', 'air_date': '2019-05-0$e', 'runtime': 45},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final asked = <Uri>[];
  late Map<String, http.Response Function(Uri u)> routes;

  MockClient tmdb() => MockClient((r) async {
    asked.add(r.url);
    if (r.url.host != 'api.themoviedb.org') return http.Response('missing', 404);
    final path = r.url.path.replaceFirst('/3', '');
    final hit = routes[path];
    return hit == null ? http.Response('missing', 404) : hit(r.url);
  });

  setUp(() {
    asked.clear();
    forgetCatalogMemory();
    routes = {
      '/genre/movie/list': (_) => _json(_movieGenres),
      '/genre/tv/list': (_) => _json(_tvGenres),
      '/trending/movie/week': (u) => _json(_page(u.queryParameters['page'] == '2' ? [21, 22] : [1, 2, 3])),
      '/movie/1/external_ids': (_) => _json({'imdb_id': 'tt0000001'}),
      '/movie/2/external_ids': (_) => _json({'imdb_id': null}),
      '/movie/3/external_ids': (_) => _json({'imdb_id': 'tt0000003'}),
      '/movie/21/external_ids': (_) => _json({'imdb_id': 'tt0000021'}),
      '/movie/22/external_ids': (_) => _json({'imdb_id': 'tt0000022'}),
      '/discover/movie': (_) => _json(_page([1])),
      '/discover/tv': (_) => _json(_page([9], media: 'tv')),
      '/search/multi': (_) => _json({
        'results': [
          ..._page([1])['results'] as List,
          ...(_page([9], media: 'tv')['results'] as List),
          {'id': 77, 'media_type': 'person', 'name': 'Someone'},
        ],
      }),
      '/tv/9/external_ids': (_) => _json({'imdb_id': 'tt0000009'}),
      '/find/tt0000501': (_) => _json({
        'movie_results': [
          {'id': 501},
        ],
        'tv_results': [],
      }),
      '/movie/501': (_) => _json(_movieDetails),
      '/find/tt0000701': (_) => _json({
        'movie_results': [],
        'tv_results': [
          {'id': 701},
        ],
      }),
      // Seasons appended to the details come back under 'season/N', as TMDB sends them.
      '/tv/701': (u) => _json({
        ..._showDetails,
        for (final a in (u.queryParameters['append_to_response'] ?? '').split(','))
          if (const {'season/0': 1, 'season/1': 3, 'season/2': 2}[a] case final count?) a: _season(int.parse(a.split('/').last), count),
      }),
      '/tv/701/season/0': (_) => _json(_season(0, 1)),
      '/tv/701/season/1': (_) => _json(_season(1, 3)),
      '/tv/701/season/2': (_) => _json(_season(2, 2)),
    };
  });

  group('the client', () {
    VesperCatalogClient client({String region = 'US', Map<String, Map<int, String>>? memory}) {
      final kept = memory ?? {};
      return VesperCatalogClient(
        _key,
        client: tmdb(),
        region: region,
        recall: (m, ids) => {for (final i in ids) i: ?kept[m]?[i]},
        remember: (m, ids) => (kept[m] ??= {}).addAll(ids),
      );
    }

    test('the link is recognised as typed', () {
      expect(addonBase('vesper://catalog'), vesperCatalogLink);
      expect(addonBase(' VESPER://catalog/manifest.json '), vesperCatalogLink);
    });

    test('its manifest offers lists and details with TMDB genres', () async {
      final m = await client().manifest();
      expect(m.name, 'Vesper Catalog');
      expect(m.serves('meta', 'movie', 'tt0000501'), isTrue);
      expect(m.serves('catalog', 'series', 'tt1'), isTrue);
      expect(m.serves('stream', 'movie', 'tt1'), isFalse);
      final names = m.catalogs.map((c) => c.name).toList();
      expect(names, containsAll(['Trending movies', 'Trending series', 'Movies in cinemas now', 'Series with new episodes', 'Netflix movies', 'Peacock series', 'Crunchyroll series', 'Anime series', 'International movies']));
      final popular = m.catalogs.firstWhere((c) => c.id == 'vc.popular' && c.type == 'series');
      expect(popular.searchable, isTrue);
      expect(popular.extra.firstWhere((e) => e.name == 'genre').options, ['Drama', 'Sci-Fi & Fantasy']);
      // Only the two Popular lists search, so a search gives one row of each kind.
      expect(m.catalogs.where((c) => c.searchable).length, 2);
      expect(m.catalogs.every((c) => !c.needsExtra), isTrue);
    });

    test('a list page carries IMDb ids, TMDB pictures and a rating, and skips titles with none', () async {
      final items = await client().catalog('movie', 'vc.trending');
      expect(items.map((i) => i.id), ['tt0000001', 'tt0000003']);
      final first = items.first;
      expect(first.name, 'Film 1');
      expect(first.poster, 'https://image.tmdb.org/t/p/w500/p1.jpg');
      expect(first.background, 'https://image.tmdb.org/t/p/original/b1.jpg');
      expect(first.imdbRating, '7.3');
      expect(first.releaseInfo, '2024');
      expect(first.genres, ['Drama']);
    });

    test('IMDb ids are asked once, then remembered', () async {
      final memory = <String, Map<int, String>>{};
      await client(memory: memory).catalog('movie', 'vc.trending');
      expect(memory['movie'], {1: 'tt0000001', 2: '', 3: 'tt0000003'});
      asked.clear();
      await client(memory: memory).catalog('movie', 'vc.trending');
      expect(asked.where((u) => u.path.contains('external_ids')), isEmpty);
    });

    test('skip moves to the next TMDB page, even after a gap', () async {
      final c = client();
      for (final skip in [18, 20]) {
        asked.clear();
        final items = await c.catalog('movie', 'vc.trending', skip: skip);
        expect(items.map((i) => i.id), ['tt0000021', 'tt0000022']);
        expect(asked.firstWhere((u) => u.path.endsWith('/trending/movie/week')).queryParameters['page'], '2');
      }
    });

    test('a service row asks for that service where the person lives', () async {
      await client(region: 'GB').catalog('movie', 'vc.netflix');
      final q = asked.firstWhere((u) => u.path.endsWith('/discover/movie')).queryParameters;
      expect(q['with_watch_providers'], '8');
      expect(q['watch_region'], 'GB');
      expect(q['sort_by'], 'popularity.desc');
    });

    test("a collection's discover list asks TMDB with its own settings, and no others", () async {
      final c = client(region: 'GB');
      await c.fetchText(AddonClient.catalogPath('series', 'vc.discover', more: {'q': 'with_genres=10759&first_air_date.gte=1990-01-01&with_watch_providers=8&watch_region={region}&api_key=stolen'}));
      final q = asked.firstWhere((u) => u.path.endsWith('/discover/tv')).queryParameters;
      expect(q['with_genres'], '10759');
      expect(q['first_air_date.gte'], '1990-01-01');
      expect(q['watch_region'], 'GB');
      expect(q['api_key'], isNot('stolen'));
    });

    test('a genre narrows a list through discover', () async {
      final items = await client().catalog('movie', 'vc.popular', genre: 'Comedy');
      expect(items.single.id, 'tt0000001');
      final q = asked.firstWhere((u) => u.path.endsWith('/discover/movie')).queryParameters;
      expect(q['with_genres'], '35');
    });

    test('search uses one multi search for both kinds', () async {
      final c = client();
      final films = await c.catalog('movie', 'vc.popular', search: 'lantern');
      final shows = await c.catalog('series', 'vc.popular', search: 'lantern');
      expect(films.single.id, 'tt0000001');
      expect(shows.single.id, 'tt0000009');
      expect(shows.single.type, 'series');
      expect(asked.where((u) => u.path.endsWith('/search/multi')).length, 1);
      expect(asked.firstWhere((u) => u.path.endsWith('/search/multi')).queryParameters['query'], 'lantern');
    });

    test("a film's details read like a rich addon's", () async {
      final m = (await client(region: 'GB').meta('movie', 'tt0000501'))!;
      expect(m.name, 'The Lantern Coast');
      expect(m.logo, 'https://image.tmdb.org/t/p/original/logo-en.png');
      expect(m.poster, 'https://image.tmdb.org/t/p/w500/poster.jpg');
      expect(m.background, 'https://image.tmdb.org/t/p/original/back.jpg');
      expect(m.imdbRating, '7.8');
      expect(m.runtime, '112 min');
      expect(m.releaseInfo, '2023');
      expect(m.released, '2023-10-06T00:00:00.000Z');
      expect(m.language, 'French');
      expect(m.country, 'France');
      expect(m.genres, ['Drama']);
      expect(m.trailers, ['trailer1234', 'teaser12345']);
      expect(m.castMembers.length, 20);
      expect(m.castMembers.first.character, 'Part 0');
      expect(m.castMembers.first.photo, 'https://image.tmdb.org/t/p/w185/a0.jpg');
      expect(m.director, ['Ada Vale']);
      expect(m.writers, ['Ben Roe']);
      expect(m.certification, '12A');
      final detailsAsk = asked.firstWhere((u) => u.path.endsWith('/movie/501')).queryParameters;
      expect(detailsAsk['append_to_response'], 'credits,images,videos,release_dates');
      expect(detailsAsk['include_image_language'], 'en,null');
    });

    test("a series' details carry every season's episodes", () async {
      final m = (await client().meta('series', 'tt0000701'))!;
      expect(m.releaseInfo, '2019-2022');
      expect(m.status, 'Ended');
      expect(m.runtime, '44 min');
      expect(m.certification, 'TV-14');
      expect(m.director, ['Cara Holt']);
      expect(m.writers, ['Many Eps', 'Few Eps']);
      expect(m.castMembers.single.character, 'Mara');
      expect(m.seasons, [1, 2, 0]);
      expect(m.videos.length, 6);
      final e = m.videos.first;
      expect(e.id, 'tt0000701:1:1');
      expect(e.title, 'S1 E1');
      expect(e.thumbnail, 'https://image.tmdb.org/t/p/w500/st11.jpg');
      expect(e.released, '2019-05-01T00:00:00.000Z');
      expect(m.seasonPosters, {0: 'https://image.tmdb.org/t/p/w500/s0.jpg', 1: 'https://image.tmdb.org/t/p/w500/s1.jpg'});
    });

    test('season posters sit at their season number, Specials at 0', () {
      final withSpecials = seriesMeta('tt0000701', _showDetails, const [], 'US')['app_extras'] as Map;
      final list = withSpecials['seasonPosters'] as List;
      expect(list.length, 2);
      expect((list[0] as Map)['poster'], 'https://image.tmdb.org/t/p/w500/s0.jpg');
      expect((list[1] as Map)['poster'], 'https://image.tmdb.org/t/p/w500/s1.jpg');
      final noSpecials = {
        ..._showDetails,
        'seasons': [
          {'season_number': 1, 'poster_path': '/s1.jpg'},
          {'season_number': 2, 'poster_path': '/s2.jpg'},
        ],
      };
      final raw = (seriesMeta('tt0000701', noSpecials, [_season(1, 1), _season(2, 1)], 'US')['app_extras'] as Map)['seasonPosters'] as List;
      expect(raw.first, isNull);
      expect((raw[2] as Map)['poster'], 'https://image.tmdb.org/t/p/w500/s2.jpg');
      final read = parseMeta({'meta': seriesMeta('tt0000701', noSpecials, [_season(1, 1), _season(2, 1)], 'US')})!;
      expect(read.seasonPosters, {1: 'https://image.tmdb.org/t/p/w500/s1.jpg', 2: 'https://image.tmdb.org/t/p/w500/s2.jpg'});
    });

    test('seasons are kept, so the page again asks only for the show', () async {
      await client().meta('series', 'tt0000701');
      asked.clear();
      await client().meta('series', 'tt0000701');
      expect(asked.where((u) => u.path.contains('/season/') || (u.queryParameters['append_to_response'] ?? '').contains('season/')), isEmpty);
    });

    test('a title TMDB does not know gives no details', () async {
      routes['/find/tt0000999'] = (_) => _json({'movie_results': [], 'tv_results': []});
      expect(await client().meta('movie', 'tt0000999'), isNull);
    });

    test('a refused key fails in plain words that never hold it', () async {
      routes['/genre/movie/list'] = (_) => _json({'status_message': 'Invalid API key'}, 401);
      try {
        await client().manifest();
        fail('should fail');
      } on AddonFailure catch (e) {
        expect(e.problem, AddonProblem.refused);
        expect(e.message, isNot(contains(_key)));
      }
      expect(asked.first.queryParameters['api_key'], _key);
    });

    test('the key never shows in the log', () {
      vlog.hide([_key]);
      expect(vlog.clean('asked https://api.themoviedb.org/3/x?api_key=$_key and $_key'), isNot(contains(_key)));
      expect(tmdbCredit, 'This product uses the TMDB API but is not endorsed or certified by TMDB.');
    });
  });

  group('in a profile', () {
    late Directory dir;
    late Store s;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({'tmdb-key': _key});
      dir = Directory.systemTemp.createTempSync('vc');
      final path = p.join(dir.path, 'v.db');
      final db = openDb(path);
      db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [sportsEnabledPref, '0']);
      db.close();
      s = Store(path, dir.path, dir.path);
      addonHttp = tmdb();
    });
    tearDown(() {
      addonHttp = null;
      watchStartersOn = false;
      s.dispose();
      dir.deleteSync(recursive: true);
    });

    test('it is added from its link and fills Home rows', () async {
      final id = await s.addAddon(vesperCatalogLink);
      expect(s.watchAddons().single.manifest.name, 'Vesper Catalog');
      expect(await s.addonClient(id), isA<VesperCatalogClient>());
      var rows = <WatchRow>[];
      await s.loadHomeRows((r) => rows = r);
      final trending = rows.firstWhere((r) => r.catalog.id == 'vc.trending' && r.catalog.type == 'movie');
      expect(trending.title, 'Trending movies');
      expect(trending.items.map((i) => i.id), ['tt0000001', 'tt0000003']);
      expect(s.sql("SELECT imdb_id FROM tmdb_imdb WHERE kind = 'movie' AND tmdb_id = 1").single['imdb_id'], 'tt0000001');
    });

    test('with no key it is not offered, in plain words', () async {
      await s.writeSecret('tmdb-key', null);
      expect(await s.watchCatalogKey(), isNull);
      await expectLater(s.addAddon(vesperCatalogLink), throwsA(isA<AddonFailure>().having((e) => e.problem, 'problem', AddonProblem.noCatalogKey)));
    });

    test('services follow the country set in For You', () {
      expect(s.watchRegion, 'US');
      s.setForYouPlace(const ForYouPlace('UK'));
      expect(s.watchRegion, 'GB');
    });

    test('a new profile starts with Vesper Catalog first and no Cinemeta', () async {
      addonHttp = MockClient((r) async {
        if (r.url.host == 'opensubtitles-v3.strem.io') return _json({'id': 'org.subs', 'name': 'OpenSubtitles v3', 'types': ['movie'], 'resources': ['subtitles']});
        if (r.url.host == 'v3-cinemeta.strem.io') return _json({'id': 'com.linvo.cinemeta', 'name': 'Cinemeta', 'types': ['movie'], 'resources': ['catalog', 'meta']});
        return tmdb().get(r.url);
      });
      watchStartersOn = true;
      await s.addStarterAddons();
      expect(s.watchAddons().map((a) => a.manifest.name), ['Vesper Catalog', 'OpenSubtitles v3']);
    });

    test('a profile that has Cinemeta keeps it, with Vesper Catalog put first', () async {
      addonHttp = MockClient((r) async {
        if (r.url.host == 'opensubtitles-v3.strem.io') return _json({'id': 'org.subs', 'name': 'OpenSubtitles v3', 'types': ['movie'], 'resources': ['subtitles']});
        if (r.url.host == 'v3-cinemeta.strem.io') return _json({'id': 'com.linvo.cinemeta', 'name': 'Cinemeta', 'types': ['movie'], 'resources': ['catalog', 'meta']});
        return tmdb().get(r.url);
      });
      await s.writeSecret('tmdb-key', null);
      watchStartersOn = true;
      await s.addStarterAddons();
      expect(s.watchAddons().map((a) => a.manifest.name), ['Cinemeta', 'OpenSubtitles v3']);
      await s.writeSecret('tmdb-key', _key);
      await s.addStarterAddons();
      expect(s.watchAddons().map((a) => a.manifest.name), ['Vesper Catalog', 'Cinemeta', 'OpenSubtitles v3']);
    });

    test('remembered ids are capped by age and count', () {
      final now = nowS();
      for (var i = 0; i < 5; i++) {
        s.db.execute('INSERT INTO tmdb_imdb (kind, tmdb_id, imdb_id, checked_at) VALUES (?, ?, ?, ?)', ['movie', i, 'tt000000$i', now - i]);
      }
      s.db.execute('INSERT INTO tmdb_imdb (kind, tmdb_id, imdb_id, checked_at) VALUES (?, ?, ?, ?)', ['tv', 99, 'tt0000099', now - 91 * 86400]);
      s.pruneCatalogMemory(keep: 3);
      expect([for (final r in s.sql('SELECT tmdb_id FROM tmdb_imdb ORDER BY tmdb_id')) r['tmdb_id']], [0, 1, 2]);
    });

    test('its details lead on a title page when it answers in time', () async {
      routes['/find/tt0000501'] = (u) => _json({
        'movie_results': [
          {'id': 501},
        ],
      });
      addonHttp = MockClient((r) async {
        if (r.url.host == 'fast.example.test') {
          if (r.url.path.endsWith('/manifest.json')) return _json({'id': 'fast', 'name': 'Fast', 'types': ['movie'], 'idPrefixes': ['tt'], 'resources': ['meta']});
          return _json({
            'meta': {'id': 'tt0000501', 'type': 'movie', 'name': 'Plain copy'},
          });
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return tmdb().get(r.url);
      });
      final fast = await s.addAddon('https://fast.example.test/manifest.json');
      final mine = await s.addAddon(vesperCatalogLink);
      s.moveAddon(mine, 0);
      expect(s.watchAddons().first.id, mine);
      expect((await s.loadMeta('movie', 'tt0000501'))!.name, 'The Lantern Coast');
      s.moveAddon(fast, 0);
      s.db.execute('DELETE FROM addon_cache');
      expect((await s.loadMeta('movie', 'tt0000501'))!.name, 'Plain copy');
    });
  });
}
