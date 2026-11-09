// What Stremio addons send, read defensively: an addon is someone else's
// server, so anything missing or odd is skipped rather than thrown.
// The protocol is public: github.com/Stremio/stremio-addon-sdk/docs.

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

List<String> _strs(Object? v) => v is List ? [for (final x in v) ?_str(x)] : const [];

bool _yes(Object? v) => v == true;

/// One thing an addon offers, such as `stream` for some types and id prefixes.
/// Null fields fall back to the manifest's own.
class AddonResource {
  const AddonResource(this.name, {this.types, this.idPrefixes});
  final String name;
  final List<String>? types;
  final List<String>? idPrefixes;
}

/// An extra a catalog takes, such as `search`, `skip` or `genre`.
class CatalogExtra {
  const CatalogExtra(this.name, {this.isRequired = false, this.options = const []});
  final String name;
  final bool isRequired;
  final List<String> options;
}

/// One list an addon offers, such as Popular movies.
class AddonCatalog {
  const AddonCatalog({required this.type, required this.id, required this.name, this.extra = const []});
  final String type;
  final String id;
  final String name;
  final List<CatalogExtra> extra;

  bool get searchable => extra.any((e) => e.name == 'search');

  /// It can't be shown as a plain row: it must be given something first.
  bool get needsExtra => extra.any((e) => e.isRequired && e.name != 'search' && e.name != 'skip');
}

class AddonManifest {
  const AddonManifest({
    required this.id,
    required this.version,
    required this.name,
    required this.description,
    this.logo,
    this.types = const [],
    this.idPrefixes,
    this.catalogs = const [],
    this.resources = const [],
    this.configurable = false,
    this.configurationRequired = false,
  });
  final String id;
  final String version;
  final String name;
  final String description;
  final String? logo;
  final List<String> types;
  final List<String>? idPrefixes;
  final List<AddonCatalog> catalogs;
  final List<AddonResource> resources;
  final bool configurable;
  final bool configurationRequired;

  /// Null when [json] is not an addon's manifest.
  static AddonManifest? parse(Object? json) {
    if (json is! Map) return null;
    final id = _str(json['id']);
    final name = _str(json['name']);
    final res = json['resources'];
    if (id == null || name == null || res is! List) return null;
    final resources = <AddonResource>[
      for (final r in res)
        if (_str(r) case final n?)
          AddonResource(n)
        else if (r is Map && _str(r['name']) != null)
          AddonResource(_str(r['name'])!, types: r['types'] is List ? _strs(r['types']) : null, idPrefixes: r['idPrefixes'] is List ? _strs(r['idPrefixes']) : null),
    ];
    if (resources.isEmpty) return null;
    final hints = json['behaviorHints'];
    return AddonManifest(
      id: id,
      version: _str(json['version']) ?? '',
      name: name,
      description: _str(json['description']) ?? '',
      logo: _str(json['logo']),
      types: _strs(json['types']),
      idPrefixes: json['idPrefixes'] is List ? _strs(json['idPrefixes']) : null,
      catalogs: [
        if (json['catalogs'] case final List cs)
          for (final c in cs)
            if (c is Map && _str(c['type']) != null && _str(c['id']) != null)
              AddonCatalog(
                type: _str(c['type'])!,
                id: _str(c['id'])!,
                name: _str(c['name']) ?? _str(c['id'])!,
                extra: [
                  if (c['extra'] case final List ex)
                    for (final e in ex)
                      if (e is Map && _str(e['name']) != null) CatalogExtra(_str(e['name'])!, isRequired: _yes(e['isRequired']), options: _strs(e['options'])),
                ],
              ),
      ],
      resources: resources,
      configurable: hints is Map && _yes(hints['configurable']),
      configurationRequired: hints is Map && _yes(hints['configurationRequired']),
    );
  }

  /// True when this addon answers [resource] for something of [type] with [id].
  bool serves(String resource, String type, String id) {
    for (final r in resources) {
      if (r.name != resource) continue;
      if (!(r.types ?? types).contains(type)) continue;
      final prefixes = r.idPrefixes ?? idPrefixes;
      if (prefixes == null || prefixes.isEmpty || prefixes.any(id.startsWith)) return true;
    }
    return false;
  }
}

/// A title in a list: enough for a poster and a hover card.
class MetaPreview {
  const MetaPreview({
    required this.id,
    required this.type,
    required this.name,
    this.poster,
    this.background,
    this.logo,
    this.description,
    this.releaseInfo,
    this.imdbRating,
    this.genres = const [],
  });
  final String id;
  final String type;
  final String name;
  final String? poster;
  final String? background;
  final String? logo;
  final String? description;
  final String? releaseInfo;
  final String? imdbRating;
  final List<String> genres;
}

/// One episode, or the one video of a film.
class MetaVideo {
  const MetaVideo({required this.id, required this.title, this.season, this.episode, this.thumbnail, this.overview, this.released});
  final String id;
  final String title;
  final int? season;
  final int? episode;
  final String? thumbnail;
  final String? overview;
  final String? released;
}

/// Someone in the cast, with the part they play and a photo when the addon has them.
class CastMember {
  const CastMember(this.name, {this.character, this.photo});
  final String name;
  final String? character;
  final String? photo;
}

/// One trailer on YouTube, with the addon's name for it and its kind, such as
/// Trailer or Teaser, when it gives them.
class MetaTrailer {
  const MetaTrailer(this.ytId, {this.name, this.kind});
  final String ytId;
  final String? name;
  final String? kind;
}

/// Everything about one title, for its page.
class Meta extends MetaPreview {
  const Meta({
    required super.id,
    required super.type,
    required super.name,
    super.poster,
    super.background,
    super.logo,
    super.description,
    super.releaseInfo,
    super.imdbRating,
    super.genres,
    this.videos = const [],
    this.castMembers = const [],
    this.director = const [],
    this.writers = const [],
    this.runtime,
    this.trailerClips = const [],
    this.certification,
    this.status,
    this.released,
    this.country,
    this.language,
    this.awards,
    this.seasonPosters = const {},
    this.pictures = const [],
  });

  /// In order: season 1 up, then specials (season 0), each by episode.
  final List<MetaVideo> videos;
  final List<CastMember> castMembers;
  final List<String> director;
  final List<String> writers;

  /// As the addon words it, such as "93 min".
  final String? runtime;
  final List<MetaTrailer> trailerClips;

  /// The age rating, such as R or 15.
  final String? certification;

  /// Such as Released, Continuing or Ended.
  final String? status;

  /// An ISO date.
  final String? released;
  final String? country;

  /// A name or a two-letter code, as the addon gives it.
  final String? language;
  final String? awards;

  /// A poster for each season that has one, by its number.
  final Map<int, String> seasonPosters;

  /// More wide pictures from the title, besides [background], for cards such
  /// as the trailers'. Only addons that send app_extras' backdrops have them.
  final List<String> pictures;

  /// The cast's names alone.
  List<String> get cast => [for (final c in castMembers) c.name];

  /// YouTube ids.
  List<String> get trailers => [for (final t in trailerClips) t.ytId];

  /// The seasons with episodes, specials last.
  List<int> get seasons => {
    for (final v in videos)
      if (v.season != null) v.season!,
  }.toList();
}

int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : (v is String ? int.tryParse(v) : null));

MetaPreview? _preview(Object? m) {
  if (m is! Map) return null;
  final id = _str(m['id']);
  final type = _str(m['type']);
  final name = _str(m['name']);
  if (id == null || type == null || name == null) return null;
  return MetaPreview(
    id: id,
    type: type,
    name: name,
    poster: _str(m['poster']),
    background: _str(m['background']),
    logo: _str(m['logo']),
    description: _str(m['description']),
    releaseInfo: _str(m['releaseInfo']) ?? _str('${m['year'] ?? ''}'),
    imdbRating: _str(m['imdbRating']),
    genres: _strs(m['genres']),
  );
}

/// The titles in a catalog reply. Rows with no id, type or name are dropped.
List<MetaPreview> parseMetas(Object? json) {
  final list = json is Map ? json['metas'] : null;
  if (list is! List) return const [];
  return [for (final m in list) ?_preview(m)];
}

/// The title in a meta reply, or null.
Meta? parseMeta(Object? json) {
  final m = json is Map ? json['meta'] : null;
  final p = _preview(m);
  if (p == null || m is! Map) return null;
  final given = <MetaVideo>[
    if (m['videos'] case final List vs)
      for (final v in vs)
        if (v is Map && _str(v['id']) != null)
          MetaVideo(
            id: _str(v['id'])!,
            title: _str(v['title']) ?? _str(v['name']) ?? '',
            season: _int(v['season']),
            episode: _int(v['episode'] ?? v['number']),
            thumbnail: _str(v['thumbnail']),
            overview: _str(v['overview']) ?? _str(v['description']),
            released: _str(v['released']),
          ),
  ];
  // Specials sort after every real season.
  // Ties keep the addon's own order, since the sort alone may shuffle them.
  int seasonKey(MetaVideo v) => v.season == null ? 1 << 30 : (v.season == 0 ? 1 << 29 : v.season!);
  final order = [...given.indexed]..sort((a, b) {
    final s = seasonKey(a.$2).compareTo(seasonKey(b.$2));
    if (s != 0) return s;
    final e = (a.$2.episode ?? 0).compareTo(b.$2.episode ?? 0);
    return e != 0 ? e : a.$1.compareTo(b.$1);
  });
  final videos = [for (final (_, v) in order) v];
  final extras = m['app_extras'] is Map ? m['app_extras'] as Map : const {};
  final runtime = m['runtime'];
  return Meta(
    id: p.id,
    type: p.type,
    name: p.name,
    poster: p.poster,
    background: p.background,
    logo: p.logo,
    description: p.description,
    releaseInfo: p.releaseInfo,
    imdbRating: p.imdbRating,
    genres: p.genres.isNotEmpty ? p.genres : _linked(m, 'Genres') ?? const [],
    videos: videos,
    castMembers: _membersOf(extras['cast']) ?? [for (final n in _namesOf(m['cast']) ?? _linked(m, 'Cast') ?? const <String>[]) CastMember(n)],
    director: _membersOf(extras['directors'])?.names ?? _namesOf(m['director']) ?? _linked(m, 'Directors') ?? const [],
    writers: _membersOf(extras['writers'])?.names ?? _namesOf(m['writers'] ?? m['writer']) ?? _linked(m, 'Writers') ?? const [],
    runtime: _str(runtime) ?? (runtime is num && runtime > 0 ? '${runtime.round()} min' : null),
    trailerClips: _trailersOf(m),
    certification: _str(extras['certificationLocal']) ?? _str(extras['certification']),
    status: _str(m['status']),
    released: _str(m['released']),
    country: _joined(m['country']),
    language: _joined(m['language']),
    awards: _str(m['awards']),
    seasonPosters: _seasonPosters(extras['seasonPosters'], videos),
    pictures: [
      for (final u in _strs(extras['backdrops']))
        if (u.startsWith('https://') && u != p.background) u,
    ],
  );
}

// Names from a list of names or of {name} maps, or from a comma list. Null when none.
List<String>? _namesOf(Object? v) {
  final names = switch (v) {
    final List l => [
      for (final x in l)
        if (x is Map) ?_str(x['name']) else ?_str(x),
    ],
    final String s => [for (final n in s.split(',')) ?_str(n)],
    _ => const <String>[],
  };
  return names.isEmpty ? null : names;
}

// app_extras' people: maps with a name, and maybe a part and a photo. Null when none.
List<CastMember>? _membersOf(Object? v) {
  if (v is! List) return null;
  final out = [
    for (final x in v)
      if (x is Map && _str(x['name']) != null) CastMember(_str(x['name'])!, character: _str(x['character']), photo: _str(x['photo'])),
  ];
  return out.isEmpty ? null : out;
}

extension on List<CastMember> {
  List<String> get names => [for (final c in this) c.name];
}

// The names a meta's links file under [category], as Cinemeta sends them.
List<String>? _linked(Map m, String category) {
  final links = m['links'];
  if (links is! List) return null;
  final names = [
    for (final l in links)
      if (l is Map && l['category'] == category) ?_str(l['name']),
  ];
  return names.isEmpty ? null : names;
}

String? _joined(Object? v) => v is List ? _str(_strs(v).join(', ')) : _str(v);

// Named trailers first, then the rest named by their kind, each id once.
List<MetaTrailer> _trailersOf(Map m) {
  final seen = <String>{};
  return [
    if (m['trailerStreams'] case final List ts)
      for (final t in ts)
        if (t is Map) if (_str(t['ytId']) case final id? when seen.add(id)) MetaTrailer(id, name: _str(t['title']), kind: _str(t['kind'])),
    if (m['trailers'] case final List ts)
      for (final t in ts)
        if (t is Map) if (_str(t['source']) case final id? when seen.add(id)) MetaTrailer(id, name: _str(t['type']), kind: _str(t['type'])),
  ];
}

// app_extras' season posters. Objects that name their season say where they
// go. A plain list is read by place: as many as there are seasons go to them
// in order, one more with an empty first place has that place for specials,
// and otherwise the first is season 1.
Map<int, String> _seasonPosters(Object? v, List<MetaVideo> videos) {
  if (v is! List) return const {};
  String? art(Object? x) => x is Map ? _str(x['poster']) ?? _str(x['url']) ?? _str(x['image']) : _str(x);
  final named = <int, String>{
    for (final x in v)
      if (x is Map && _int(x['season'] ?? x['seasonNumber']) != null && art(x) != null) _int(x['season'] ?? x['seasonNumber'])!: art(x)!,
  };
  if (named.isNotEmpty) return named;
  final seasons = ({for (final e in videos) if ((e.season ?? 0) > 0) e.season!}.toList())..sort();
  final List<int> to;
  final List<Object?> list;
  if (v.length == seasons.length) {
    (to, list) = (seasons, v);
  } else if (v.length == seasons.length + 1 && art(v.first) == null) {
    (to, list) = (seasons, v.sublist(1));
  } else {
    (to, list) = ([for (var i = 1; i <= v.length; i++) i], v);
  }
  return {
    for (final (i, x) in list.indexed) to[i]: ?art(x),
  };
}
