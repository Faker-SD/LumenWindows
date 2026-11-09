import 'package:vesper/core/addons/vesper_catalog.dart';

/// Vesper Catalog's manifest as a profile keeps it, with made-up TMDB genres
/// for each kind. A test can serve it from a fake web addon, so the menus treat
/// it as Vesper Catalog while nothing reaches TMDB.
Map<String, Object?> catalogManifest({
  List<String> movie = const ['Action', 'Animation', 'Comedy', 'Drama', 'Horror', 'Science Fiction'],
  List<String> series = const ['Action & Adventure', 'Animation', 'Comedy', 'Drama', 'Kids', 'Sci-Fi & Fantasy'],
}) => {
  'id': 'vesper.catalog',
  'version': '1.0.0',
  'name': 'Vesper Catalog',
  'description': 'Made-up lists for tests.',
  'types': ['movie', 'series'],
  'idPrefixes': ['tt'],
  'resources': ['catalog', 'meta'],
  'catalogs': [
    for (final l in catalogLists)
      {
        'type': l.type,
        'id': l.id,
        'name': l.name,
        'extra': [
          if (l.search) {'name': 'search'},
          {'name': 'skip'},
          if (l.genres) {'name': 'genre', 'options': l.type == 'movie' ? movie : series},
        ],
      },
  ],
};
