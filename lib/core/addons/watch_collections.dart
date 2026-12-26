import 'dart:convert';

import '../data/addon_data.dart';
import '../store.dart';
import 'watch_filter.dart';

// Collections on Movies & Shows' Home (the owner's ask, 2026-11-10, after
// Nuvio's): rows of big cards, each a folder that gathers titles from one or
// more addon lists, such as Netflix from its movies and its series. Kept per
// profile as one setting, so they travel with the account and the web setup
// page can edit them. An addon is named by its manifest id, the same on every
// device, never by this device's number for it.

const watchCollectionsPref = 'watch.collections';

/// Where a folder's titles come from: one list of one addon.
class CollectionSource {
  const CollectionSource({required this.addon, required this.type, required this.catalog, this.genre, this.query});
  final String addon;
  final String type;
  final String catalog;
  final String? genre;

  /// For Vesper Catalog's vc.discover: TMDB's discover settings, as a query string.
  final String? query;

  Map<String, Object?> toJson() => {'addon': addon, 'type': type, 'catalog': catalog, 'genre': ?genre, 'query': ?query};

  /// Reads Vesper's own form, and Nuvio's (addonId, catalogId) as well.
  /// Nuvio's own TMDB lists, and AIOMetadata's plain TMDB ones, become
  /// Vesper Catalog's, so they work with nothing more to set up.
  static CollectionSource? fromJson(Object? j) {
    if (j is! Map) return null;
    if (j['provider'] == 'tmdb') return _fromNuvioTmdb(j);
    final addon = j['addon'] ?? j['addonId'];
    final catalog = j['catalog'] ?? j['catalogId'];
    final type = j['type'];
    if (addon is! String || catalog is! String || type is! String) return null;
    final genre = j['genre'];
    final query = j['query'];
    final g = genre is String && genre.isNotEmpty ? genre : null;
    if (addon == 'aio-metadata' && g == null) {
      final plain = {'tmdb.top': 'vc.popular', 'tmdb.trending': 'vc.trending', 'tmdb.top_rated': 'vc.top'}[catalog];
      if (plain != null) return CollectionSource(addon: _vc, type: type, catalog: plain);
      // AIOMetadata's service lists: tmdb.discover.movie.streaming_netflix_8_0.<id>,
      // every number but the last a TMDB watch provider.
      final m = RegExp(r'^tmdb\.discover\.(?:movie|series)\.streaming_[a-z_]*?((?:_\d+)+)\.').firstMatch(catalog);
      if (m != null) {
        final ids = m[1]!.split('_').where((x) => x.isNotEmpty).toList()..removeLast();
        if (ids.isNotEmpty) return CollectionSource(addon: _vc, type: type, catalog: 'vc.discover', query: 'with_watch_providers=${ids.join('|')}&watch_region={region}');
      }
    }
    return CollectionSource(addon: addon, type: type, catalog: catalog, genre: g, query: query is String && query.isNotEmpty ? query : null);
  }

  // Nuvio's TMDB discover source: its filters, in TMDB's own names.
  static CollectionSource? _fromNuvioTmdb(Map j) {
    final media = '${j['mediaType'] ?? j['type'] ?? ''}'.toLowerCase();
    final tv = media == 'tv' || media == 'series';
    final f = j['filters'] is Map ? j['filters'] as Map : const {};
    final names = {
      'withGenres': 'with_genres',
      'withoutGenres': 'without_genres',
      'releaseDateGte': tv ? 'first_air_date.gte' : 'primary_release_date.gte',
      'releaseDateLte': tv ? 'first_air_date.lte' : 'primary_release_date.lte',
      'year': tv ? 'first_air_date_year' : 'primary_release_year',
      'voteAverageGte': 'vote_average.gte',
      'voteAverageLte': 'vote_average.lte',
      'voteCountGte': 'vote_count.gte',
      'withOriginalLanguage': 'with_original_language',
      'withOriginCountry': 'with_origin_country',
      'withKeywords': 'with_keywords',
      'withoutKeywords': 'without_keywords',
      'withCompanies': 'with_companies',
      'withoutCompanies': 'without_companies',
      'withNetworks': 'with_networks',
      'withWatchProviders': 'with_watch_providers',
      'withRuntimeGte': 'with_runtime.gte',
      'withRuntimeLte': 'with_runtime.lte',
    };
    final q = <String, String>{};
    for (final e in names.entries) {
      final v = f[e.key];
      if (v != null && '$v'.isNotEmpty) q[e.value] = '$v';
    }
    if (q.containsKey('with_watch_providers')) q['watch_region'] = '{region}';
    var sort = j['sortBy'];
    if (sort is String && sort.isNotEmpty) {
      if (tv) sort = sort.replaceAll('primary_release_date', 'first_air_date');
      q['sort_by'] = sort;
    }
    return CollectionSource(
      addon: _vc,
      type: tv ? 'series' : 'movie',
      catalog: 'vc.discover',
      query: Uri(queryParameters: q).query,
    );
  }
}

/// How a folder's card is drawn.
enum FolderShape { landscape, poster, square }

/// What a card without a picture of its own shows.
enum FolderArt { backdrop, posters }

/// One card in a collection.
class CollectionFolder {
  const CollectionFolder({
    required this.id,
    required this.title,
    this.shape = FolderShape.landscape,
    this.color,
    this.cover,
    this.logo,
    this.background,
    this.gif,
    this.emoji,
    this.hideName = false,
    this.art = FolderArt.backdrop,
    this.sources = const [],
  });
  final String id;
  final String title;
  final FolderShape shape;

  /// The card's color as #rrggbb, when it has no picture.
  final String? color;
  final String? cover;
  final String? logo;
  final String? background;
  final String? gif;
  final String? emoji;
  final bool hideName;

  /// With no picture of its own: its first title's wide picture, or a fan of posters.
  final FolderArt art;
  final List<CollectionSource> sources;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'shape': shape.name,
    'color': ?color,
    'cover': ?cover,
    'logo': ?logo,
    'background': ?background,
    'gif': ?gif,
    'emoji': ?emoji,
    if (hideName) 'hideName': true,
    'art': art.name,
    'sources': [for (final s in sources) s.toJson()],
  };

  /// Its cover is Lumen's own for the TV and the phone: here it's drawn from its titles, with its name.
  bool get drawn => cover?.startsWith(ourCover) ?? false;

  /// This folder with [changes] laid over it; an empty string clears a field.
  CollectionFolder edit(Map<String, Object?> changes) => fromJson({...toJson(), ...changes})!;

  static CollectionFolder? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    String? one(String k) => j[k] is String && (j[k] as String).trim().isNotEmpty ? (j[k] as String).trim() : null;
    // The first of several names a field goes by: Vesper's, then Nuvio's.
    String? s(String k, [List<String> also = const []]) => [k, ...also].map(one).nonNulls.firstOrNull;
    final shape = (s('shape', ['tileShape', 'tile_shape']) ?? '').toLowerCase();
    return CollectionFolder(
      id: j['id'] as String,
      title: s('title', ['name']) ?? '',
      shape: switch (shape) {
        'poster' || 'portrait' || 'tall' => FolderShape.poster,
        'square' => FolderShape.square,
        _ => FolderShape.landscape,
      },
      color: s('color', ['backgroundColor', 'tileColor']),
      cover: s('cover', ['coverImageUrl', 'coverImage', 'image', 'imageUrl']),
      logo: s('logo', ['titleLogoUrl', 'logoUrl', 'titleLogo']),
      background: s('background', ['backgroundImageUrl', 'backgroundUrl', 'backdrop', 'heroBackdropUrl']),
      gif: j['focusGifEnabled'] == false ? null : s('gif', ['focusGifUrl', 'gifUrl', 'focusGif']),
      emoji: s('emoji', ['coverEmoji']),
      hideName: j['hideName'] == true || j['hideTitle'] == true,
      art: FolderArt.values.where((x) => x.name == j['art']).firstOrNull ?? FolderArt.backdrop,
      sources: [for (final x in (j['sources'] is List ? j['sources'] as List : const [])) ?CollectionSource.fromJson(x)],
    );
  }
}

/// A row of folders on Home.
class WatchCollection {
  const WatchCollection({required this.id, required this.title, this.hidden = false, this.backdrop, this.folders = const []});
  final String id;
  final String title;
  final bool hidden;
  final String? backdrop;
  final List<CollectionFolder> folders;

  WatchCollection copyWith({bool? hidden, String? title, String? backdrop, bool clearBackdrop = false, List<CollectionFolder>? folders}) =>
      WatchCollection(id: id, title: title ?? this.title, hidden: hidden ?? this.hidden, backdrop: clearBackdrop ? null : (backdrop ?? this.backdrop), folders: folders ?? this.folders);

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    if (hidden) 'hidden': true,
    'backdrop': ?backdrop,
    'folders': [for (final f in folders) f.toJson()],
  };

  static WatchCollection? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    return WatchCollection(
      id: j['id'] as String,
      title: j['title'] is String ? j['title'] as String : '',
      hidden: j['hidden'] == true,
      backdrop: [j['backdrop'], j['backdropImageUrl']].whereType<String>().where((x) => x.isNotEmpty).firstOrNull,
      folders: [for (final x in (j['folders'] is List ? j['folders'] as List : const [])) ?CollectionFolder.fromJson(x)],
    );
  }
}

// ── The ones a profile starts with, from Vesper Catalog ────────────────

CollectionSource _m(String catalog, {String? genre}) => CollectionSource(addon: _vc, type: 'movie', catalog: catalog, genre: genre);
CollectionSource _s(String catalog, {String? genre}) => CollectionSource(addon: _vc, type: 'series', catalog: catalog, genre: genre);

CollectionFolder _f(String id, String title, List<CollectionSource> sources, {String? color, FolderArt art = FolderArt.backdrop}) => CollectionFolder(id: id, title: title, sources: sources, color: color, art: art, cover: '$ourCover$id', hideName: true);

// TMDB's genre names: films and series name a few differently.
CollectionFolder _genre(String id, String title, String movie, String? series) => _f(id, title, [_m('vc.popular', genre: movie), if (series != null) _s('vc.popular', genre: series)]);

/// A cover of Lumen's own on the TV and the phone ("lumen:netflix"), kept so a list changed here still has it
/// there. This PC draws those folders from their own first titles instead ([CollectionFolder.drawn]).
const ourCover = 'lumen:';

CollectionFolder _decade(int year) {
  CollectionSource one(String type, String date, int votes) =>
      CollectionSource(addon: _vc, type: type, catalog: 'vc.discover', query: '$date.gte=$year-01-01&$date.lte=${year + 9}-12-31&vote_count.gte=$votes&sort_by=popularity.desc');
  return _f('decade-$year', '${year}s', [one('movie', 'primary_release_date', 200), one('series', 'first_air_date', 60)]);
}

/// Discover, Platform Streaming, Genres and Decades, all from Vesper Catalog; the TV's and the phone's start with
/// the same (their collections/start.json).
final defaultCollections = <WatchCollection>[
  WatchCollection(
    id: 'discover',
    title: 'Discover',
    folders: [
      _f('trending-movies', 'Trending Movies', [_m('vc.trending')], art: FolderArt.posters),
      _f('trending-shows', 'Trending Shows', [_s('vc.trending')], art: FolderArt.posters),
      _f('popular-movies', 'Popular Movies', [_m('vc.popular')], art: FolderArt.posters),
      _f('popular-shows', 'Popular Shows', [_s('vc.popular')], art: FolderArt.posters),
      _f('top-movies', 'Top Rated Movies', [_m('vc.top')], art: FolderArt.posters),
      _f('top-shows', 'Top Rated Shows', [_s('vc.top')], art: FolderArt.posters),
    ],
  ),
  WatchCollection(
    id: 'streaming',
    title: 'Platform Streaming',
    folders: [
      _f('netflix', 'Netflix', [_m('vc.netflix'), _s('vc.netflix')], color: '#141414'),
      _f('max', 'Max', [_m('vc.max'), _s('vc.max')], color: '#0b1d6b'),
      _f('prime', 'Prime Video', [_m('vc.prime'), _s('vc.prime')], color: '#1f8fe5'),
      _f('apple', 'Apple TV+', [_m('vc.apple'), _s('vc.apple')], color: '#000000'),
      _f('disney', 'Disney+', [_m('vc.disney'), _s('vc.disney')], color: '#0a1f6e'),
      _f('hulu', 'Hulu', [_m('vc.hulu'), _s('vc.hulu')], color: '#0b2d24'),
      _f('peacock', 'Peacock', [_m('vc.peacock'), _s('vc.peacock')], color: '#1c1c1c'),
      _f('paramount', 'Paramount+', [_m('vc.paramount'), _s('vc.paramount')], color: '#0a3fa8'),
      _f('crunchyroll', 'Crunchyroll', [_s('vc.crunchyroll')], color: '#f47521'),
    ],
  ),
  WatchCollection(
    id: 'genres',
    title: 'Genres',
    folders: [
      _genre('action', 'Action', 'Action', 'Action & Adventure'),
      _genre('adventure', 'Adventure', 'Adventure', 'Action & Adventure'),
      _genre('animation', 'Animation', 'Animation', 'Animation'),
      _f('anime', 'Anime', [_s('vc.anime'), _m('vc.anime')]),
      _genre('comedy', 'Comedy', 'Comedy', 'Comedy'),
      _genre('crime', 'Crime', 'Crime', 'Crime'),
      _f('documentary', 'Documentary', [_m('vc.docs'), _s('vc.docs')]),
      _genre('drama', 'Drama', 'Drama', 'Drama'),
      _f('family', 'Family', [_m('vc.family'), _s('vc.family')]),
      _genre('fantasy', 'Fantasy', 'Fantasy', 'Sci-Fi & Fantasy'),
      _genre('horror', 'Horror', 'Horror', null),
      _genre('mystery', 'Mystery', 'Mystery', 'Mystery'),
      _genre('romance', 'Romance', 'Romance', null),
      _genre('scifi', 'Sci-Fi', 'Science Fiction', 'Sci-Fi & Fantasy'),
      _genre('thriller', 'Thriller', 'Thriller', null),
    ],
  ),
  WatchCollection(id: 'decades', title: 'Decades', folders: [for (var y = 2020; y >= 1960; y -= 10) _decade(y)]),
];

const _vc = 'vesper.catalog';

/// The list of collections in saved or pasted JSON: a bare list, Vesper's
/// {"list": [...]}, Nuvio's {"collections": [...]}, or one collection alone.
List<Object?>? watchCollectionList(Object? j) => switch (j) {
  final List l => l,
  {'list': final List l} => l,
  {'collections': final List l} => l,
  {'folders': List _} => [j],
  _ => null,
};

extension WatchCollections on Store {
  /// None ever chosen, here or on the account: the starting ones show.
  bool get collectionsStarting => (watchPref(watchCollectionsPref) ?? '').isEmpty;

  /// The profile's collections; the starting ones until it changes them.
  List<WatchCollection> get watchCollections {
    final raw = watchPref(watchCollectionsPref);
    if (raw == null || raw.isEmpty) return defaultCollections;
    try {
      final j = jsonDecode(raw);
      final list = watchCollectionList(j);
      if (list == null) return defaultCollections;
      return [for (final x in list) ?WatchCollection.fromJson(x)];
    } on Object {
      return defaultCollections;
    }
  }

  void setWatchCollections(List<WatchCollection> list) => setWatchPref(
    watchCollectionsPref,
    jsonEncode({
      'v': 1,
      'list': [for (final c in list) c.toJson()],
    }),
  );

  /// The lists a folder reads, with this device's number for each addon.
  /// A source whose addon is not here, or is switched off, is left out.
  List<WatchGridSource> folderSources(CollectionFolder f) {
    final addons = watchAddons(enabledOnly: true);
    return [
      for (final s in f.sources)
        for (final a in addons.where((a) => a.manifest.id == s.addon).take(1))
          // A TMDB discover list needs no listing in a manifest saved before it existed.
          if (s.catalog == 'vc.discover' && s.addon == _vc)
            WatchGridSource(addonId: a.id, type: s.type, catalog: s.catalog, query: s.query)
          else
            // Nuvio's "all" is every type the list comes in.
            for (final c in a.manifest.catalogs.where((c) => (c.type == s.type || s.type == 'all') && c.id == s.catalog).take(s.type == 'all' ? 9 : 1))
              WatchGridSource(addonId: a.id, type: c.type, catalog: s.catalog, genre: s.genre, paged: c.extra.any((e) => e.name == 'skip')),
    ];
  }
}
