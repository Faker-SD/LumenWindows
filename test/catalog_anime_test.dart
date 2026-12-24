import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/vesper_catalog.dart';
import 'package:vesper/core/addons/vesper_catalog_anime.dart';
import 'package:vesper/core/addons/vesper_catalog_meta.dart';

// A made-up key. No real key or network is ever used here.
const _key = 'fakekey0123456789';
const _imdb = 'tt0000801';

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

// Every title here is made up. The episodes air a week apart from 6 January.
String _day(int i) => DateTime.utc(2024, 1, 6 + 7 * i).toIso8601String().substring(0, 10);

// TMDB lumps all five episodes into season 1; the fourth has no name.
Map<String, Object?> _lumped() => {
  'season_number': 1,
  'episodes': [
    for (var e = 1; e <= 5; e++) {'season_number': 1, 'episode_number': e, if (e != 4) 'name': 'Tmdb $e', 'overview': 'Tmdb about $e.', 'still_path': '/still$e.jpg', 'air_date': _day(e - 1), 'runtime': 24},
  ],
};

Map<String, Object?> _specials() => {
  'season_number': 0,
  'episodes': [
    {'season_number': 0, 'episode_number': 1, 'name': 'Tmdb special', 'air_date': '2023-12-01'},
  ],
};

// Cinemeta splits them three and two, as IMDb does.
Map<String, Object?> _split({String id = _imdb, bool specials = false, int Function(int i)? shift}) => {
  'meta': {
    'id': id,
    'videos': [
      if (specials) {'season': 0, 'episode': 1, 'name': 'Cinemeta special', 'released': '2023-11-01T00:00:00.000Z'},
      for (var i = 0; i < 5; i++)
        {
          'id': '$id:${i < 3 ? 1 : 2}:${i < 3 ? i + 1 : i - 2}',
          'season': i < 3 ? 1 : 2,
          'number': i < 3 ? i + 1 : i - 2,
          'name': 'Cinemeta ${i + 1}',
          'overview': 'Cinemeta about ${i + 1}.',
          'thumbnail': 'https://episodes.metahub.space/$id/${i < 3 ? 1 : 2}/${i < 3 ? i + 1 : i - 2}/w780.jpg',
          'released': DateTime.utc(2024, 1, 6 + 7 * i + (shift?.call(i) ?? 0), 14).toIso8601String(),
        },
    ],
  },
};

final _details = {
  'id': 801,
  'name': 'Lantern Mage',
  'original_language': 'ja',
  'origin_country': ['JP'],
  'first_air_date': '2024-01-06',
  'status': 'Returning Series',
  'genres': [
    {'id': 16, 'name': 'Animation'},
  ],
  'seasons': [
    {'season_number': 0, 'poster_path': '/sp0.jpg'},
    {'season_number': 1, 'poster_path': '/sp1.jpg'},
  ],
};

List<Map<String, Object?>> _tmdbVideos(List<Map> seasons) => (seriesMeta(_imdb, _details, seasons, 'US')['videos'] as List).cast<Map<String, Object?>>();

void main() {
  group('the merge', () {
    test('a lumped TMDB season takes Cinemeta split ids and names, with TMDB words and pictures', () {
      final m = parseMeta({
        'meta': seriesMeta(_imdb, _details, [_specials(), _lumped()], 'US', cinemeta: _split()),
      })!;
      final eps = m.videos.where((v) => (v.season ?? 0) > 0).toList();
      expect(eps.map((v) => v.id), ['$_imdb:1:1', '$_imdb:1:2', '$_imdb:1:3', '$_imdb:2:1', '$_imdb:2:2']);
      expect(eps[3].season, 2);
      expect(eps[3].episode, 1);
      // The name is Cinemeta's, as Stremio apps show it (the owner, 2026-12-23).
      expect(eps.first.title, 'Cinemeta 1');
      expect(eps.first.overview, 'Tmdb about 1.');
      expect(eps.first.thumbnail, 'https://image.tmdb.org/t/p/w500/still1.jpg');
      expect(eps.first.released, '${_day(0)}T00:00:00.000Z');
      // TMDB had only "Episode 4" for it, so Cinemeta's name stays.
      expect(eps[3].title, 'Cinemeta 4');
      expect(eps[3].thumbnail, 'https://image.tmdb.org/t/p/w500/still4.jpg');
      // Cinemeta has no specials, so TMDB's stay, poster and all; season 1's
      // poster was the lumped season's, so neither new season keeps it.
      expect(m.videos.where((v) => v.season == 0).single.title, 'Tmdb special');
    });

    test('season posters: a lumped season fits none of its parts, Specials keep theirs', () {
      final meta = seriesMeta(_imdb, _details, [_specials(), _lumped()], 'US', cinemeta: _split());
      expect(parseMeta({'meta': meta})!.seasonPosters, {0: 'https://image.tmdb.org/t/p/w500/sp0.jpg'});
      final withCinemetaSpecials = seriesMeta(_imdb, _details, [_specials(), _lumped()], 'US', cinemeta: _split(specials: true));
      expect((withCinemetaSpecials['app_extras'] as Map)['seasonPosters'], isEmpty);
    });

    test('Cinemeta specials replace TMDB ones', () {
      final m = parseMeta({
        'meta': seriesMeta(_imdb, _details, [_specials(), _lumped()], 'US', cinemeta: _split(specials: true)),
      })!;
      final special = m.videos.where((v) => v.season == 0).single;
      expect(special.title, 'Cinemeta special');
      expect(special.id, '$_imdb:0:1');
    });

    test('an episode whose dates disagree is Cinemeta own', () {
      final r = renumberAnime(_tmdbVideos([_lumped()]), cinemetaEpisodes(_imdb, _split(shift: (i) => i == 1 ? 3 : 0)))!;
      final second = r.videos.firstWhere((v) => v['id'] == '$_imdb:1:2');
      expect(second['title'], 'Cinemeta 2');
      expect(second['overview'], 'Cinemeta about 2.');
      expect(second['thumbnail'], 'https://episodes.metahub.space/$_imdb/1/2/w780.jpg');
      expect(second.containsKey('runtime'), isFalse);
      // Its neighbours still pair.
      expect(r.videos.firstWhere((v) => v['id'] == '$_imdb:1:1')['overview'], 'Tmdb about 1.');
      expect(r.videos.firstWhere((v) => v['id'] == '$_imdb:1:3')['overview'], 'Tmdb about 3.');
    });

    test('two days apart still pairs, three does not', () {
      final near = renumberAnime(_tmdbVideos([_lumped()]), cinemetaEpisodes(_imdb, _split(shift: (_) => 1)))!;
      expect(near.videos.first['overview'], 'Tmdb about 1.');
      final far = renumberAnime(_tmdbVideos([_lumped()]), cinemetaEpisodes(_imdb, _split(shift: (_) => 3)))!;
      expect(far.videos.first['overview'], 'Cinemeta about 1.');
    });

    test('a show TMDB already splits the same way keeps its numbers and words, under Cinemeta names', () {
      final s1 = {
        'season_number': 1,
        'episodes': [for (final e in (_lumped()['episodes'] as List).take(3)) e],
      };
      final s2 = {
        'season_number': 2,
        'episodes': [
          for (final (i, e) in (_lumped()['episodes'] as List).skip(3).indexed) {...e as Map, 'season_number': 2, 'episode_number': i + 1},
        ],
      };
      final tmdb = _tmdbVideos([s1, s2]);
      expect(renumberAnime(tmdb, cinemetaEpisodes(_imdb, _split())), isNull);
      final details = {
        ..._details,
        'seasons': [
          {'season_number': 1, 'poster_path': '/sp1.jpg'},
          {'season_number': 2, 'poster_path': '/sp2.jpg'},
        ],
      };
      final meta = seriesMeta(_imdb, details, [s1, s2], 'US', cinemeta: _split());
      final plain = seriesMeta(_imdb, details, [s1, s2], 'US');
      final eps = (meta['videos'] as List).cast<Map>(), was = (plain['videos'] as List).cast<Map>();
      expect(eps.map((v) => v['id']), was.map((v) => v['id']));
      expect(eps.first['title'], 'Cinemeta 1');
      expect(eps.first['overview'], was.first['overview']);
      expect(meta['app_extras'], plain['app_extras']);
    });

    test('a season cut cleanly from one TMDB season keeps its poster', () {
      // TMDB: season 1 has three, season 2 lumps four. Cinemeta: 3, 2, 2.
      final s1 = {'season_number': 1, 'episodes': (_lumped()['episodes'] as List).take(3).toList()};
      final s2 = {
        'season_number': 2,
        'episodes': [
          for (var e = 1; e <= 4; e++) {'season_number': 2, 'episode_number': e, 'name': 'Late $e', 'air_date': _day(2 + e)},
        ],
      };
      final cinemeta = {
        'meta': {
          'id': _imdb,
          'videos': [
            for (var i = 0; i < 7; i++) {'season': i < 3 ? 1 : (i < 5 ? 2 : 3), 'episode': i < 3 ? i + 1 : (i < 5 ? i - 2 : i - 4), 'name': 'C$i', 'released': DateTime.utc(2024, 1, 6 + 7 * i).toIso8601String()},
          ],
        },
      };
      final details = {
        ..._details,
        'seasons': [
          {'season_number': 1, 'poster_path': '/sp1.jpg'},
          {'season_number': 2, 'poster_path': '/sp2.jpg'},
        ],
      };
      final m = parseMeta({
        'meta': seriesMeta(_imdb, details, [s1, s2], 'US', cinemeta: cinemeta),
      })!;
      expect(m.seasonPosters, {1: 'https://image.tmdb.org/t/p/w500/sp1.jpg'});
      expect(m.seasons, [1, 2, 3]);
    });

    test("Cinemeta's list for another title, or with no episodes, is not used", () {
      expect(cinemetaEpisodes(_imdb, _split(id: 'tt0000802')), isEmpty);
      expect(
        cinemetaEpisodes(_imdb, {
          'meta': {'id': _imdb, 'videos': []},
        }),
        isEmpty,
      );
      expect(cinemetaEpisodes(_imdb, 'garbage'), isEmpty);
      final onlySpecials = cinemetaEpisodes(_imdb, {
        'meta': {
          'id': _imdb,
          'videos': [
            {'season': 0, 'episode': 1, 'name': 'Extra'},
          ],
        },
      });
      expect(renumberAnime(_tmdbVideos([_lumped()]), onlySpecials), isNull);
    });

    test('what counts as anime', () {
      expect(tmdbIsAnime(_details), isTrue);
      expect(tmdbIsAnime({'original_language': 'ja'}), isTrue);
      expect(
        tmdbIsAnime({
          'original_language': 'en',
          'origin_country': ['JP'],
          'genres': [
            {'id': 16},
          ],
        }),
        isTrue,
      );
      expect(
        tmdbIsAnime({
          'original_language': 'en',
          'origin_country': ['US'],
          'genres': [
            {'id': 16},
          ],
        }),
        isFalse,
      );
      expect(
        tmdbIsAnime({
          'original_language': 'en',
          'origin_country': ['JP'],
          'genres': [
            {'id': 18},
          ],
        }),
        isFalse,
      );
    });
  });

  group('the client', () {
    final asked = <Uri>[];
    late Future<http.Response> Function(Uri u) cinemeta;
    late Map<String, Object?> details;

    setUp(() {
      asked.clear();
      forgetCatalogMemory();
      details = _details;
      cinemeta = (_) async => _json(_split());
    });

    VesperCatalogClient client() => VesperCatalogClient(
      _key,
      client: MockClient((r) async {
        asked.add(r.url);
        if (r.url.host == 'v3-cinemeta.strem.io') return cinemeta(r.url);
        if (r.url.host != 'api.themoviedb.org') return http.Response('missing', 404);
        final path = r.url.path.replaceFirst('/3', '');
        if (path == '/find/$_imdb') {
          return _json({
            'tv_results': [
              {'id': 801},
            ],
          });
        }
        if (path == '/tv/801') {
          final append = (r.url.queryParameters['append_to_response'] ?? '').split(',');
          return _json({...details, if (append.contains('season/0')) 'season/0': _specials(), if (append.contains('season/1')) 'season/1': _lumped()});
        }
        return http.Response('missing', 404);
      }),
    );

    Iterable<Uri> cinemetaAsks() => asked.where((u) => u.host == 'v3-cinemeta.strem.io');

    test('an anime series asks Cinemeta for its IMDb id and takes its numbers', () async {
      final m = (await client().meta('series', _imdb))!;
      expect(cinemetaAsks().single.path, '/meta/series/$_imdb.json');
      expect(cinemetaAsks().single.query, isEmpty);
      expect(m.seasons, [1, 2, 0]);
      expect(m.videos.firstWhere((v) => v.id == '$_imdb:2:2').thumbnail, 'https://image.tmdb.org/t/p/w500/still5.jpg');
    });

    for (final (why, reply) in <(String, Future<http.Response> Function(Uri))>[
      ('is down', (Uri _) async => http.Response('down', 503)),
      ('sends garbage', (Uri _) async => http.Response('<html>', 200)),
      ('cannot be reached', (Uri _) async => throw http.ClientException('offline')),
      (
        'has no episodes',
        (Uri _) async => _json({
          'meta': {'id': _imdb, 'videos': []},
        }),
      ),
    ]) {
      test('when Cinemeta $why, TMDB numbers stay as today', () async {
        cinemeta = reply;
        final m = (await client().meta('series', _imdb))!;
        expect(m.seasons, [1, 0]);
        expect(m.videos.where((v) => v.season == 1).map((v) => v.id).last, '$_imdb:1:5');
        expect(m.seasonPosters, {0: 'https://image.tmdb.org/t/p/w500/sp0.jpg', 1: 'https://image.tmdb.org/t/p/w500/sp1.jpg'});
      });
    }

    test('a series that is not anime asks Cinemeta only for episodes TMDB folds, and keeps its numbers', () async {
      details = {
        ..._details,
        'original_language': 'en',
        'origin_country': ['US'],
      };
      final m = (await client().meta('series', _imdb))!;
      // Asked since 2026-11-11 (the owner's ask: Friends' two-part wedding was one episode).
      expect(cinemetaAsks(), hasLength(1));
      expect(m.seasons, [1, 0]);
    });
  });

  test("a season TMDB counts fewer episodes in takes IMDb's numbers, with TMDB's pictures where they match", () {
    Map ep(int s, int n, String name, {String? still, String? air}) => {'season_number': s, 'episode_number': n, 'name': name, 'still_path': ?still, 'air_date': ?air};
    final tmdb = [
      // Season 1 agrees; season 2 folds a two-parter in the middle, as TMDB does.
      {
        'episodes': [for (var n = 1; n <= 3; n++) ep(1, n, 'One $n')],
      },
      {
        'episodes': [ep(2, 1, 'The Start', still: '/a.jpg'), ep(2, 2, "The One with Ross's Wedding", still: '/wed.jpg', air: '1998-05-07'), ep(2, 3, 'The End', still: '/z.jpg')],
      },
    ];
    final imdb = {
      'meta': {
        'id': _imdb,
        'videos': [
          for (var n = 1; n <= 3; n++) {'season': 1, 'episode': n, 'name': 'Other $n'},
          {'season': 2, 'episode': 1, 'name': 'The Start'},
          {'season': 2, 'episode': 2, 'name': "The One with Ross's Wedding (1)", 'released': '1998-05-07T00:00:00.000Z'},
          {'season': 2, 'episode': 3, 'name': "The One with Ross's Wedding (2)", 'released': '1998-05-07T00:00:00.000Z'},
          {'season': 2, 'episode': 4, 'name': 'The End'},
          {'season': 9, 'episode': 1, 'name': 'A season TMDB does not have'},
        ],
      },
    };
    final m = parseMeta({'meta': seriesMeta(_imdb, _details, tmdb, 'US', imdbOrder: imdb)})!;
    final s1 = m.videos.where((v) => v.season == 1).toList();
    final s2 = m.videos.where((v) => v.season == 2).toList();
    expect([for (final v in s1) v.title], ['One 1', 'One 2', 'One 3'], reason: 'a season that agrees keeps TMDB');
    expect([for (final v in s2) v.title], ['The Start', "The One with Ross's Wedding (1)", "The One with Ross's Wedding (2)", 'The End']);
    expect([for (final v in s2) v.id], [for (var n = 1; n <= 4; n++) '$_imdb:2:$n'], reason: "IMDb's numbers, as stream addons go by");
    expect(s2[1].thumbnail, contains('wed.jpg'));
    expect(s2[2].thumbnail, contains('wed.jpg'), reason: 'both halves aired the same day');
    expect(s2[3].thumbnail, contains('z.jpg'), reason: 'matched by name after the fold');
    expect(m.videos.any((v) => v.season == 9), isFalse);
  });
}
