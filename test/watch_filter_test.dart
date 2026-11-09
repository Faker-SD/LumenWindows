import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/vesper_catalog.dart';
import 'package:vesper/core/addons/watch_filter.dart';

import 'watch_catalog_fixture.dart';
import 'watch_fixtures.dart';

const _movies = {'movie'};
const _series = {'series'};

void main() {
  final vc = WatchFilterPlan.of([(7, AddonManifest.parse(catalogManifest())!)]);
  String paths(WatchFilterPlan plan, WatchFilter f) => [for (final s in plan.sources(f)) s.path(0)].join(' ');

  test('with Vesper Catalog every menu shows, services in its own order', () {
    expect(vc.shown, isTrue);
    expect(vc.hasServices, isTrue);
    expect(vc.kinds, WatchKind.values);
    expect([for (final s in vc.services(WatchFilter.none)) s.$2], ['Netflix', 'Disney+', 'Max', 'Prime Video', 'Apple TV+', 'Hulu', 'Paramount+', 'Peacock', 'Crunchyroll']);
    expect([for (final s in vc.services(const WatchFilter(types: _movies))) s.$2], isNot(contains('Crunchyroll')), reason: 'it has series only');
  });

  test('Type keeps movies, series, or both or neither for all', () {
    expect(const WatchFilter(types: _movies).kind, WatchKind.movies);
    expect(const WatchFilter(types: _series).kind, WatchKind.series);
    expect(const WatchFilter(types: {'movie', 'series'}).kind, WatchKind.all);
    expect(const WatchFilter(types: {'movie', 'series'}).isEmpty, isTrue, reason: 'both on is all');
    expect(WatchFilter.none.flipType('movie').flipType('series').flipType('movie').kind, WatchKind.series);
    expect(const WatchFilter(services: {'netflix', 'max'}), const WatchFilter(services: {'max', 'netflix'}), reason: 'the order picked does not change the choice');
  });

  test('genres follow what TMDB has for the kinds kept, Anime first', () {
    expect(vc.genres(WatchFilter.none), ['Anime', 'Action', 'Comedy', 'Drama', 'Horror', 'Kids', 'Sci-Fi', 'Animation', 'Fantasy', 'Adventure']);
    expect(vc.genres(const WatchFilter(types: _series)), isNot(contains('Horror')));
    expect(vc.genres(const WatchFilter(types: _movies)), isNot(contains('Kids')));
    expect(vc.genres(WatchFilter.none, typing: true), isNot(contains('Anime')));
  });

  test('each single choice reads the right lists, movies then series', () {
    expect(vc.sources(WatchFilter.none), isEmpty);
    expect(paths(vc, const WatchFilter(types: _series)), 'catalog/series/vc.popular.json');
    expect(paths(vc, const WatchFilter(services: {'netflix'})), 'catalog/movie/vc.netflix.json catalog/series/vc.netflix.json');
    expect(paths(vc, const WatchFilter(services: {'crunchyroll'})), 'catalog/series/vc.crunchyroll.json');
    expect(paths(vc, const WatchFilter(genres: {'Anime'}, types: _movies)), 'catalog/movie/vc.anime.json');
    expect(paths(vc, const WatchFilter(genres: {'Sci-Fi'})), 'catalog/movie/vc.popular/genre=Science%20Fiction.json catalog/series/vc.popular/genre=Sci-Fi%20%26%20Fantasy.json');
    expect(paths(vc, const WatchFilter(genres: {'Horror'})), 'catalog/movie/vc.popular/genre=Horror.json', reason: 'TMDB has no horror series');
    expect(paths(vc, const WatchFilter(genres: {'Comedy'}, services: {'max'})), 'catalog/movie/vc.max/genre=Comedy.json catalog/series/vc.max/genre=Comedy.json');
    expect(paths(vc, const WatchFilter(genres: {'Anime'}, services: {'netflix'}, types: _series)), 'catalog/series/vc.netflix/genre=Anime.json');
  });

  test('picks are or within a menu and and across menus, in one list a kind', () {
    expect(
      paths(vc, const WatchFilter(services: {'max', 'netflix'}, genres: {'Comedy', 'Action'}, types: _movies)),
      'catalog/movie/vc.netflix/genre=Action%7CComedy&service=netflix%7Cmax.json',
      reason: "in the menus' order, so the same picks share a cache",
    );
    expect(
      paths(vc, const WatchFilter(services: {'netflix', 'crunchyroll'})),
      'catalog/movie/vc.netflix.json catalog/series/vc.netflix/service=netflix%7Ccrunchyroll.json',
      reason: 'Crunchyroll has no movies',
    );
    expect(paths(vc, const WatchFilter(genres: {'Sci-Fi', 'Fantasy'}, types: _series)), 'catalog/series/vc.popular/genre=Sci-Fi%20%26%20Fantasy.json', reason: 'both are one genre among series');
  });

  test('Anime with another genre mixes two lists, as All mixes movies and series', () {
    expect(paths(vc, const WatchFilter(genres: {'Comedy', 'Anime'}, types: _movies)), 'catalog/movie/vc.anime.json catalog/movie/vc.popular/genre=Comedy.json');
    expect(
      paths(vc, const WatchFilter(genres: {'Anime', 'Drama'}, services: {'netflix'}, types: _series)),
      'catalog/series/vc.netflix/genre=Anime.json catalog/series/vc.netflix/genre=Drama.json',
    );
  });

  test('the grid is headed in plain words', () {
    expect(vc.title(const WatchFilter(types: _series)), 'Series');
    expect(vc.title(const WatchFilter(services: {'netflix'}, types: _series)), 'Netflix series');
    expect(vc.title(const WatchFilter(services: {'netflix'})), 'Netflix');
    expect(vc.title(const WatchFilter(genres: {'Anime'}, types: _movies)), 'Anime movies');
    expect(vc.title(const WatchFilter(genres: {'Comedy'}, services: {'max'})), 'Comedy on Max');
    expect(vc.title(const WatchFilter(genres: {'Drama'}, services: {'hulu'}, types: _series)), 'Drama series on Hulu');
    expect(vc.title(const WatchFilter(services: {'netflix', 'max'}, types: _series)), 'Netflix and Max series');
    expect(vc.title(const WatchFilter(genres: {'Comedy', 'Action'}, types: _movies)), 'Comedy and Action movies');
    expect(vc.title(const WatchFilter(genres: {'Comedy'}, services: {'netflix', 'max'})), 'Comedy on Netflix and Max');
    expect(vc.title(const WatchFilter(services: {'netflix', 'max', 'hulu'}, types: _series)), 'Series on 3 services');
    expect(vc.title(const WatchFilter(services: {'netflix', 'max', 'hulu'})), '3 services');
    expect(vc.title(const WatchFilter(genres: {'Comedy', 'Drama', 'Horror'}, types: _movies, services: {'netflix'})), 'Movies in 3 genres on Netflix');
  });

  test('a pill shows one pick by name and more as the first and a count', () {
    expect(vc.serviceLabel(WatchFilter.none), 'Service');
    expect(vc.serviceLabel(const WatchFilter(services: {'netflix'})), 'Netflix');
    expect(vc.serviceLabel(const WatchFilter(services: {'netflix', 'max'})), 'Netflix +1');
    expect(vc.genreLabel(const WatchFilter(genres: {'Comedy', 'Drama', 'Anime'})), 'Comedy +2');
  });

  test('a new type drops picks it no longer allows and keeps the rest', () {
    expect(
      vc.fit(const WatchFilter(types: _movies, services: {'crunchyroll', 'max'}, genres: {'Kids', 'Comedy'})),
      const WatchFilter(types: _movies, services: {'max'}, genres: {'Comedy'}),
    );
    expect(vc.fit(const WatchFilter(types: _series, services: {'netflix'}, genres: {'Comedy'})), const WatchFilter(types: _series, services: {'netflix'}, genres: {'Comedy'}));
  });

  test('typed results match any picked genre by any name it goes by', () {
    const show = MetaPreview(id: 'tt1', type: 'series', name: 'A', genres: ['Sci-Fi & Fantasy']);
    expect(vc.matches(show, ['Sci-Fi']), isTrue);
    expect(vc.matches(show, ['Comedy']), isFalse);
    expect(vc.matches(show, ['Comedy', 'Fantasy']), isTrue);
    expect(vc.matches(const MetaPreview(id: 'tt2', type: 'movie', name: 'B'), ['Comedy']), isFalse, reason: 'no genres known');
  });

  test('without Vesper Catalog, Type and Genre come from lists that offer a genre, one list a genre', () {
    final plan = WatchFilterPlan.of([(3, AddonManifest.parse(fakeManifest)!)]);
    expect(plan.shown, isTrue);
    expect(plan.hasServices, isFalse);
    expect(plan.kinds, [WatchKind.all, WatchKind.movies], reason: 'only its movie list offers a genre');
    expect(plan.genres(WatchFilter.none), ['Drama', 'Comedy'], reason: 'a list of years is not a genre');
    expect(paths(plan, const WatchFilter(genres: {'Comedy'})), 'catalog/movie/top/genre=Comedy.json');
    expect(paths(plan, const WatchFilter(genres: {'Comedy', 'Drama'})), 'catalog/movie/top/genre=Comedy.json catalog/movie/top/genre=Drama.json', reason: 'a list takes one genre');
    expect(plan.title(const WatchFilter(genres: {'Comedy'})), 'Comedy');
    expect(plan.genreLabel(const WatchFilter(genres: {'Comedy', 'Drama'})), 'Comedy +1');
  });

  test('with no list that offers a genre there are no menus', () {
    final plan = WatchFilterPlan.of([(3, AddonManifest.parse(fakeStreamManifest)!)]);
    expect(plan.shown, isFalse);
    expect(WatchFilterPlan.of(const []).shown, isFalse);
  });

  group('Vesper Catalog asks TMDB', () {
    late List<Uri> asked;
    late VesperCatalogClient client;
    http.Response json(Object o) => http.Response(jsonEncode(o), 200, headers: {'content-type': 'application/json'});

    setUp(() {
      forgetCatalogMemory();
      asked = [];
      client = VesperCatalogClient(
        'fakekey0123456789',
        client: MockClient((r) async {
          asked.add(r.url);
          if (r.url.path.contains('/genre/')) {
            return json({
              'genres': [
                {'id': 16, 'name': 'Animation'},
                {'id': 28, 'name': 'Action'},
                {'id': 35, 'name': 'Comedy'},
              ],
            });
          }
          return json({'results': []});
        }),
      );
    });

    Uri discover(String media) => asked.singleWhere((u) => u.path.endsWith('/discover/$media'));

    test('for Anime on a service as Japanese animation there', () async {
      await client.fetchText('catalog/series/vc.netflix/genre=Anime.json');
      final d = discover('tv');
      expect(d.queryParameters['with_watch_providers'], '8');
      expect(d.queryParameters['with_genres'], '16');
      expect(d.queryParameters['with_original_language'], 'ja');
    });

    test('for any of the services and any of the genres in one request', () async {
      await client.fetchText(const WatchGridSource(addonId: 1, type: 'movie', catalog: 'vc.netflix', genre: 'Comedy|Action', service: 'netflix|max').path(20));
      final d = discover('movie');
      expect(d.queryParameters['with_watch_providers'], '8|1899', reason: 'a pipe is or');
      expect(d.queryParameters['with_genres'], '35|28');
      expect(d.queryParameters['watch_region'], 'US');
      expect(d.queryParameters['page'], '2');
    });

    test('for any of the genres on a list that is not a discover list', () async {
      await client.fetchText('catalog/movie/vc.popular/genre=Comedy%7CAction.json');
      final d = discover('movie');
      expect(d.queryParameters['with_genres'], '35|28');
      expect(d.queryParameters.containsKey('with_watch_providers'), isFalse);
    });
  });
}
