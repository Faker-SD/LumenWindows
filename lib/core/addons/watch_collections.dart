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
  const CollectionSource({required this.addon, required this.type, required this.catalog, this.genre});
  final String addon;
  final String type;
  final String catalog;
  final String? genre;

  Map<String, Object?> toJson() => {'addon': addon, 'type': type, 'catalog': catalog, 'genre': ?genre};

  /// Reads Vesper's own form, and Nuvio's (addonId, catalogId) as well.
  static CollectionSource? fromJson(Object? j) {
    if (j is! Map) return null;
    final addon = j['addon'] ?? j['addonId'];
    final catalog = j['catalog'] ?? j['catalogId'];
    final type = j['type'];
    if (addon is! String || catalog is! String || type is! String) return null;
    final genre = j['genre'];
    return CollectionSource(addon: addon, type: type, catalog: catalog, genre: genre is String && genre.isNotEmpty ? genre : null);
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
      background: s('background', ['backgroundImageUrl', 'backgroundUrl', 'backdrop']),
      gif: s('gif', ['focusGifUrl', 'gifUrl', 'focusGif']),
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
      backdrop: j['backdrop'] is String && (j['backdrop'] as String).isNotEmpty ? j['backdrop'] as String : null,
      folders: [for (final x in (j['folders'] is List ? j['folders'] as List : const [])) ?CollectionFolder.fromJson(x)],
    );
  }
}

// ── The ones a profile starts with, from Vesper Catalog ────────────────

const _vc = 'vesper.catalog';

CollectionSource _m(String catalog, {String? genre}) => CollectionSource(addon: _vc, type: 'movie', catalog: catalog, genre: genre);
CollectionSource _s(String catalog, {String? genre}) => CollectionSource(addon: _vc, type: 'series', catalog: catalog, genre: genre);

CollectionFolder _f(String id, String title, List<CollectionSource> sources, {String? color, FolderArt art = FolderArt.backdrop}) => CollectionFolder(id: id, title: title, sources: sources, color: color, art: art);

// TMDB's genre names: films and series name a few differently.
CollectionFolder _genre(String id, String title, String movie, String? series) => _f(id, title, [_m('vc.popular', genre: movie), if (series != null) _s('vc.popular', genre: series)]);

/// Discover, Streaming services and Genres, all from Vesper Catalog.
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
];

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
          // Nuvio's "all" is every type the list comes in.
          for (final c in a.manifest.catalogs.where((c) => (c.type == s.type || s.type == 'all') && c.id == s.catalog).take(s.type == 'all' ? 9 : 1))
            WatchGridSource(addonId: a.id, type: c.type, catalog: s.catalog, genre: s.genre, paged: c.extra.any((e) => e.name == 'skip')),
    ];
  }
}
