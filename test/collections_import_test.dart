import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/vesper_catalog.dart' show discoverQuery;
import 'package:vesper/core/addons/watch_collections.dart';

void main() {
  test('a Nuvio collections export reads as Vesper collections', () {
    final j = jsonDecode('''{"collections": [{"id": "c1", "title": "Discovery", "folders": [
      {"id": "f1", "title": "Latest horror", "tileShape": "poster", "coverImageUrl": "https://x.test/c.jpg", "hideTitle": true,
       "sources": [{"type": "series", "genre": "Horror", "addonId": "aio-metadata", "provider": "addon", "catalogId": "mdblist.128046"}]}]}]}''');
    final list = [for (final x in watchCollectionList(j)!) ?WatchCollection.fromJson(x)];
    final f = list.single.folders.single;
    expect(list.single.title, 'Discovery');
    expect(f.shape, FolderShape.poster);
    expect(f.cover, 'https://x.test/c.jpg');
    expect(f.hideName, isTrue);
    expect(f.sources.single.toJson(), {'addon': 'aio-metadata', 'type': 'series', 'catalog': 'mdblist.128046', 'genre': 'Horror'});
  });

  test('Nuvio TMDB lists and AIOMetadata service lists become Vesper Catalog discover lists', () {
    final tmdb = CollectionSource.fromJson({
      'provider': 'tmdb',
      'tmdbSourceType': 'DISCOVER',
      'mediaType': 'TV',
      'sortBy': 'primary_release_date.desc',
      'filters': {'withGenres': '10759', 'releaseDateGte': '1990-01-01', 'releaseDateLte': '1999-12-31', 'voteCountGte': 100, 'withOriginalLanguage': 'en', 'withoutGenres': null},
    })!;
    expect(tmdb.addon, 'vesper.catalog');
    expect(tmdb.type, 'series');
    expect(tmdb.catalog, 'vc.discover');
    expect(Uri.splitQueryString(tmdb.query!), {
      'with_genres': '10759',
      'first_air_date.gte': '1990-01-01',
      'first_air_date.lte': '1999-12-31',
      'vote_count.gte': '100',
      'with_original_language': 'en',
      'sort_by': 'first_air_date.desc',
    });
    final netflix = CollectionSource.fromJson({'type': 'movie', 'addonId': 'aio-metadata', 'provider': 'addon', 'catalogId': 'tmdb.discover.movie.streaming_peacock_386_387_7.mo9oy2qb'})!;
    expect(netflix.catalog, 'vc.discover');
    expect(Uri.splitQueryString(netflix.query!), {'with_watch_providers': '386|387', 'watch_region': '{region}'});
    expect(CollectionSource.fromJson({'type': 'series', 'addonId': 'aio-metadata', 'catalogId': 'tmdb.trending'})!.catalog, 'vc.trending');
    expect(CollectionSource.fromJson({'type': 'movie', 'addonId': 'aio-metadata', 'catalogId': 'mdblist.32895'})!.addon, 'aio-metadata', reason: 'a list only AIOMetadata has stays its');
    expect(discoverQuery(tmdb.query!, 'US')['with_genres'], '10759');
    expect(discoverQuery('api_key=x&with_genres=1&bad key=2&with_keywords=<script>', 'US'), {'with_genres': '1'});
  });
}
