import 'addon_client.dart';
import 'stremio.dart';
import 'vesper_catalog.dart' show catalogAnime, catalogServices;
import 'watch_holidays.dart';

// The filter menus of Movies & Shows: Type, Service, Genre, Holiday and Year, and the
// addon lists each choice is answered from. Pure Dart, no widgets.

/// What kind of title the Type menu keeps.
enum WatchKind {
  all('All', ['movie', 'series']),
  movies('Movies', ['movie']),
  series('Series', ['series']);

  const WatchKind(this.label, this.types);
  final String label;

  /// The addon types it keeps.
  final List<String> types;
}

/// A genre in the Genre menu, with TMDB's name for it among films and among
/// series. Null where TMDB has no such genre for that kind.
class WatchGenre {
  const WatchGenre(this.label, {this.movie, this.series});
  final String label;
  final String? movie;
  final String? series;

  String? nameFor(String type) => type == 'movie' ? movie : (type == 'series' ? series : null);

  /// Every name a title's own genres may give it.
  Set<String> get names => {label.toLowerCase(), ?movie?.toLowerCase(), ?series?.toLowerCase()};
}

/// Japanese animation. Vesper Catalog answers it as a genre of its own.
const watchAnime = catalogAnime;

/// The Genre menu's order with Vesper Catalog. Each shows only when TMDB has it
/// for the kinds the Type menu keeps.
const watchGenres = [
  WatchGenre(watchAnime, movie: watchAnime, series: watchAnime),
  WatchGenre('Action', movie: 'Action', series: 'Action & Adventure'),
  WatchGenre('Comedy', movie: 'Comedy', series: 'Comedy'),
  WatchGenre('Drama', movie: 'Drama', series: 'Drama'),
  WatchGenre('Horror', movie: 'Horror'),
  WatchGenre('Documentary', movie: 'Documentary', series: 'Documentary'),
  WatchGenre('Family', movie: 'Family', series: 'Family'),
  WatchGenre('Kids', series: 'Kids'),
  WatchGenre('Sci-Fi', movie: 'Science Fiction', series: 'Sci-Fi & Fantasy'),
  WatchGenre('Thriller', movie: 'Thriller'),
  WatchGenre('Romance', movie: 'Romance'),
  WatchGenre('Animation', movie: 'Animation', series: 'Animation'),
  WatchGenre('Crime', movie: 'Crime', series: 'Crime'),
  WatchGenre('Mystery', movie: 'Mystery', series: 'Mystery'),
  WatchGenre('Fantasy', movie: 'Fantasy', series: 'Sci-Fi & Fantasy'),
  WatchGenre('Adventure', movie: 'Adventure', series: 'Action & Adventure'),
  WatchGenre('History', movie: 'History'),
  WatchGenre('War', movie: 'War', series: 'War & Politics'),
  WatchGenre('Western', movie: 'Western', series: 'Western'),
  WatchGenre('Music', movie: 'Music'),
  WatchGenre('Reality', series: 'Reality'),
];

/// The services in the Service menu, in Vesper Catalog's own order.
final watchServices = <(String, String)>[for (final (id, name, _) in catalogServices) (id, name), ('crunchyroll', 'Crunchyroll')];

/// The choices. Within a menu the picks are or: Netflix or Max. Across
/// menus they are and: Netflix or Max, and Comedy. Nothing picked means any.
class WatchFilter {
  const WatchFilter({this.types = const {}, this.services = const {}, this.genres = const {}, this.holidays = const {}, this.year = ''});

  /// The kinds Type has on, `movie` and `series`. Neither or both means all.
  final Set<String> types;

  /// Services' ids, such as `netflix`.
  final Set<String> services;

  /// Genres' menu labels, such as `Sci-Fi`.
  final Set<String> genres;

  /// Holidays' ids, such as `christmas`.
  final Set<String> holidays;

  /// One year or decade, "2019" or "1990s"; empty for any.
  final String year;

  static const none = WatchFilter();

  WatchKind get kind => types.length == 1 ? (types.single == 'movie' ? WatchKind.movies : WatchKind.series) : WatchKind.all;

  bool get isEmpty => kind == WatchKind.all && services.isEmpty && genres.isEmpty && holidays.isEmpty && year.isEmpty;

  WatchFilter copy({Set<String>? types, Set<String>? services, Set<String>? genres, Set<String>? holidays, String? year}) =>
      WatchFilter(types: types ?? this.types, services: services ?? this.services, genres: genres ?? this.genres, holidays: holidays ?? this.holidays, year: year ?? this.year);

  WatchFilter flipType(String t) => copy(types: _flip(types, t));
  WatchFilter flipService(String s) => copy(services: _flip(services, s));
  WatchFilter flipGenre(String g) => copy(genres: _flip(genres, g));
  WatchFilter flipHoliday(String h) => copy(holidays: _flip(holidays, h));

  static Set<String> _flip(Set<String> s, String v) => s.contains(v) ? ({...s}..remove(v)) : {...s, v};
  static bool _same(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);

  @override
  bool operator ==(Object other) => other is WatchFilter && _same(other.types, types) && _same(other.services, services) && _same(other.genres, genres) && _same(other.holidays, holidays) && other.year == year;
  @override
  int get hashCode => Object.hash(Object.hashAllUnordered(types), Object.hashAllUnordered(services), Object.hashAllUnordered(genres), Object.hashAllUnordered(holidays), year);
}

/// One addon list the filtered grid reads, page by page.
class WatchGridSource {
  const WatchGridSource({required this.addonId, required this.type, required this.catalog, this.genre, this.service, this.holiday, this.year, this.query, this.paged = true});
  final int addonId;
  final String type;
  final String catalog;

  /// One genre, or for Vesper Catalog several joined by `|`, any of which may match.
  final String? genre;

  /// Vesper Catalog only: every service picked, joined by `|`, when more than one.
  final String? service;

  /// Vesper Catalog only: the holidays picked, joined by `|`, and the year or decade.
  final String? holiday;
  final String? year;

  /// Vesper Catalog's vc.discover only: TMDB's own discover settings, as a query string.
  final String? query;

  /// It takes `skip`, so it has further pages.
  final bool paged;

  String path(int skip) => AddonClient.catalogPath(type, catalog, genre: genre, skip: skip, more: {'service': ?service, 'holiday': ?holiday, 'year': ?year, 'q': ?query});

  String get key => '$addonId|$type|$catalog|${genre ?? ''}|${service ?? ''}|${holiday ?? ''}|${year ?? ''}|${query ?? ''}';
}

// A list of years is not a genre.
final _year = RegExp(r'^\d+$');

// The genres a list can narrow to, years left out.
List<String> _options(AddonCatalog c) => [
  for (final e in c.extra)
    if (e.name == 'genre')
      for (final o in e.options)
        if (!_year.hasMatch(o.trim())) o,
];

// "Comedy", "Comedy and Action", or for three or more "3 genres".
String _names(List<String> n, String many) => n.length <= 2 ? n.join(' and ') : '${n.length} $many';

/// What the menus offer for a profile's enabled addons, and the lists each
/// choice is read from. With Vesper Catalog, every choice comes from it. Without
/// it there is no Service menu, and Type and Genre come from the lists that
/// offer a genre; with none of those, no menu shows at all.
class WatchFilterPlan {
  WatchFilterPlan._(this._catalogId, this._catalog, this._genreLists);

  /// [addons] are the enabled ones, in the person's order.
  factory WatchFilterPlan.of(List<(int, AddonManifest)> addons) {
    for (final (id, m) in addons) {
      if (m.id == 'vesper.catalog') return WatchFilterPlan._(id, m, const []);
    }
    return WatchFilterPlan._(null, null, [
      for (final (id, m) in addons)
        for (final c in m.catalogs)
          if (_options(c).isNotEmpty && (c.type == 'movie' || c.type == 'series')) (id, c),
    ]);
  }

  static final empty = WatchFilterPlan._(null, null, const []);

  final int? _catalogId;
  final AddonManifest? _catalog;
  final List<(int, AddonCatalog)> _genreLists;

  /// Whether the menus show at all.
  bool get shown => _catalog != null || _genreLists.isNotEmpty;

  /// Whether there is a Service menu.
  bool get hasServices => _catalog != null;

  AddonCatalog? _vc(String type, String id) => _catalog?.catalogs.where((c) => c.type == type && c.id == id).firstOrNull;

  Iterable<String> get _types => _catalog != null ? {for (final c in _catalog.catalogs) c.type} : {for (final (_, c) in _genreLists) c.type};

  /// The Type menu's choices: All, then each kind there is a list for.
  List<WatchKind> get kinds {
    final have = _types.toSet();
    return [
      WatchKind.all,
      for (final k in [WatchKind.movies, WatchKind.series])
        if (have.contains(k.types.single)) k,
    ];
  }

  /// The Service menu's choices for [f]'s kind, as id and name.
  List<(String, String)> services(WatchFilter f) => [
    if (_catalog != null)
      for (final s in watchServices)
        if (f.kind.types.any((t) => _vc(t, 'vc.${s.$1}') != null)) s,
  ];

  // The genre name [list] takes for menu genre [label], or null.
  String? _genreIn(AddonCatalog list, String label) {
    if (_catalog == null) return _options(list).contains(label) ? label : null;
    if (label == watchAnime) return watchAnime;
    final g = watchGenres.where((g) => g.label == label).firstOrNull;
    final name = g?.nameFor(list.type);
    return name != null && _options(list).contains(name) ? name : null;
  }

  /// The Genre menu's choices for [f]'s kind. [typing] leaves out Anime, which
  /// search results can't tell apart from other animation.
  List<String> genres(WatchFilter f, {bool typing = false}) {
    if (_catalog == null) {
      final seen = <String>{};
      return [
        for (final (_, c) in _genreLists)
          if (f.kind.types.contains(c.type))
            for (final o in _options(c))
              if (seen.add(o)) o,
      ];
    }
    bool offered(String type, String label) {
      final c = _vc(type, 'vc.popular');
      return c != null && _genreIn(c, label) != null;
    }

    return [
      for (final g in watchGenres)
        if (g.label == watchAnime ? !typing : f.kind.types.any((t) => offered(t, g.label))) g.label,
    ];
  }

  /// [f] with any choice the others no longer allow left out.
  WatchFilter fit(WatchFilter f) {
    final kinds = {
      for (final k in this.kinds)
        if (k != WatchKind.all) k.types.single,
    };
    var out = f.copy(types: f.types.where(kinds.contains).toSet());
    final services = {for (final s in this.services(out)) s.$1};
    out = out.copy(services: out.services.where(services.contains).toSet());
    if (_catalog == null) out = out.copy(holidays: const {}, year: '');
    final genres = this.genres(out).toSet();
    return out.copy(genres: out.genres.where(genres.contains).toSet());
  }

  /// The service's name, such as Netflix.
  String? serviceName(String? id) => watchServices.where((s) => s.$1 == id).firstOrNull?.$2;

  // [f]'s services' names and genres the menus offer, in the order picked.
  List<String> _serviceNames(WatchFilter f) => [for (final s in f.services) ?serviceName(s)];
  List<String> _genresOf(WatchFilter f) {
    final offered = genres(f).toSet();
    return [
      for (final g in f.genres)
        if (offered.contains(g)) g,
    ];
  }

  /// The Service pill: "Service", "Netflix", or "Netflix +1" for more than one.
  String serviceLabel(WatchFilter f) => _pill(_serviceNames(f), 'Service');

  /// The Genre pill, the same way.
  String genreLabel(WatchFilter f) => _pill(_genresOf(f), 'Genre');

  /// The Holiday pill, the same way, and Year: "Year" or "1990s". Both need Vesper Catalog.
  String holidayLabel(WatchFilter f) => _pill(_holidayNames(f), 'Holiday');
  String yearLabel(WatchFilter f) => f.year.isEmpty ? 'Year' : f.year;
  List<String> _holidayNames(WatchFilter f) => [
    for (final h in watchHolidays)
      if (f.holidays.contains(h.id)) h.label,
  ];

  static String _pill(List<String> n, String none) => n.isEmpty ? none : (n.length == 1 ? n.single : '${n.first} +${n.length - 1}');

  /// The lists the grid for [f] reads: movies first, then series. Vesper
  /// Catalog asks once a kind for every service and genre picked, except that
  /// Anime is a language as well as a genre, so it is a list of its own beside
  /// the others. Other addons take one genre a list, so each genre is its own.
  List<WatchGridSource> sources(WatchFilter f) {
    if (f.isEmpty) return const [];
    return [for (final type in f.kind.types) ...(_catalog != null ? _catalogSources(type, f) : _otherSources(type, f))];
  }

  List<WatchGridSource> _catalogSources(String type, WatchFilter f) {
    final services = [
      for (final s in watchServices)
        if (f.services.contains(s.$1) && _vc(type, 'vc.${s.$1}') != null) s.$1,
    ];
    if (f.services.isNotEmpty && services.isEmpty) return const [];
    final picked = [
      for (final g in watchGenres)
        if (f.genres.contains(g.label)) g.label,
    ];
    final others = [
      for (final g in picked)
        if (g != watchAnime) g,
    ];
    final groups = [
      if (picked.contains(watchAnime)) const [watchAnime],
      if (others.isNotEmpty) others,
    ];
    final out = <WatchGridSource>[];
    for (final group in groups.isEmpty ? const [<String>[]] : groups) {
      final anime = group.length == 1 && group.single == watchAnime;
      final id = services.isNotEmpty ? 'vc.${services.first}' : (anime ? 'vc.anime' : 'vc.popular');
      final c = _vc(type, id);
      if (c == null) continue;
      String? genre;
      if (group.isNotEmpty && id != 'vc.anime') {
        final names = {for (final g in group) ?_genreIn(c, g)};
        if (names.isEmpty) continue;
        genre = names.join('|');
      }
      final days = [
        for (final h in watchHolidays)
          if (f.holidays.contains(h.id)) h.id,
      ];
      out.add(
        WatchGridSource(
          addonId: _catalogId!,
          type: type,
          catalog: c.id,
          genre: genre,
          service: services.length > 1 ? services.join('|') : null,
          holiday: days.isEmpty ? null : days.join('|'),
          year: f.year.isEmpty ? null : f.year,
        ),
      );
    }
    return out;
  }

  List<WatchGridSource> _otherSources(String type, WatchFilter f) {
    WatchGridSource of((int, AddonCatalog) l, String? genre) => WatchGridSource(addonId: l.$1, type: type, catalog: l.$2.id, genre: genre, paged: l.$2.extra.any((e) => e.name == 'skip'));
    final lists = [
      for (final l in _genreLists)
        if (l.$2.type == type) l,
    ];
    if (f.genres.isEmpty) return [for (final l in lists.where((l) => !l.$2.needsExtra).take(1)) of(l, null)];
    return [
      for (final g in _genresOf(f))
        for (final l in lists.where((l) => _options(l.$2).contains(g)).take(1)) of(l, g),
    ];
  }

  /// The grid's heading in plain words: "Netflix and Max series", "Comedy and
  /// Action movies", "Comedy on Netflix and Max", "Series on 3 services", then
  /// "Christmas: Comedy movies" and "Movies, 1990s".
  String title(WatchFilter f) {
    final rest = f.copy(holidays: const {}, year: '');
    final days = _names(_holidayNames(f), 'holidays');
    final kind = f.kind == WatchKind.all ? '' : ' ${f.kind.label.toLowerCase()}';
    final base = days.isEmpty ? (rest.isEmpty ? '' : _title(rest)) : (rest.genres.isEmpty && rest.services.isEmpty ? '$days$kind' : '$days: ${_title(rest)}');
    if (base.isEmpty && f.year.isEmpty) return _title(rest);
    return [if (base.isNotEmpty) base, if (f.year.isNotEmpty) f.year].join(', ');
  }

  String _title(WatchFilter f) {
    final kind = switch (f.kind) {
      WatchKind.all => null,
      WatchKind.movies => 'movies',
      WatchKind.series => 'series',
    };
    final services = _serviceNames(f);
    final genres = _genresOf(f);
    if (genres.isEmpty && services.isEmpty) return f.kind.label;
    final on = services.isEmpty ? '' : ' on ${_names(services, 'services')}';
    String head(List<String> n, String many, String join) {
      if (n.length <= 2) return [_names(n, many), ?kind].join(' ');
      return kind == null ? _names(n, many) : '${f.kind.label} $join ${_names(n, many)}';
    }

    if (genres.isEmpty) return head(services, 'services', 'on');
    return '${head(genres, 'genres', 'in')}$on';
  }

  /// True when [m]'s own genres include any of [genres], for typed results.
  bool matches(MetaPreview m, Iterable<String> genres) {
    final names = {
      for (final genre in genres) ...((_catalog != null ? watchGenres.where((g) => g.label == genre).firstOrNull?.names : null) ?? {genre.toLowerCase()}),
    };
    return m.genres.any((g) => names.contains(g.toLowerCase()));
  }
}
