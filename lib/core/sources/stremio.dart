import 'dart:convert';

import 'package:http/http.dart' as http;

const _wait = Duration(seconds: 15);

/// Cinemeta, Stremio's own public catalog of films and series by IMDb id. It
/// gives a title's details and episodes when no added addon offers them.
const cinemeta = 'https://v3-cinemeta.strem.io';

/// A failed request. Its text never quotes the address, which can hold a key.
class AddonFailure implements Exception {
  const AddonFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// An addon's address without `manifest.json` or a trailing slash, with
/// `stremio://` read as `https://`. Null when it is not a web address.
String? addonBase(String raw) {
  var u = raw.trim();
  if (u.startsWith('stremio://')) u = 'https://${u.substring(10)}';
  if (!(u.startsWith('https://') || u.startsWith('http://'))) return null;
  final q = u.indexOf('?');
  if (q >= 0) u = u.substring(0, q);
  if (u.endsWith('/manifest.json')) u = u.substring(0, u.length - 14);
  while (u.endsWith('/')) {
    u = u.substring(0, u.length - 1);
  }
  final host = Uri.tryParse(u)?.host ?? '';
  return host.isEmpty ? null : u;
}

/// One list an addon offers, such as "Popular" or "AI picks".
class AddonCatalog {
  const AddonCatalog(this.type, this.id, this.name, {this.search = false, this.searchOnly = false, this.genres = const [], this.needsGenre = false});
  final String type;
  final String id;
  final String name;

  /// It can be searched; [searchOnly] when it shows nothing without words.
  final bool search;
  final bool searchOnly;
  final List<String> genres;
  final bool needsGenre;
}

/// What an addon says it is and offers.
class AddonManifest {
  const AddonManifest({required this.id, required this.name, required this.catalogs, required this.resources, this.logo, this.description = '', this.version = '', this.types = const [], this.configurable = false});
  final String id;
  final String version;
  final List<String> types;

  /// It has a page of its own to change its settings, at `/configure`.
  final bool configurable;
  final String name;
  final String? logo;
  final String description;
  final List<AddonCatalog> catalogs;

  /// By resource name: the types it covers (empty for all) and id prefixes (empty for all).
  final Map<String, ({List<String> types, List<String> prefixes})> resources;

  /// It answers [resource] for an item of [type] with [id].
  bool gives(String resource, String type, String id) {
    final r = resources[resource];
    if (r == null) return false;
    return (r.types.isEmpty || r.types.contains(type)) && (r.prefixes.isEmpty || r.prefixes.any(id.startsWith));
  }

  static AddonManifest read(Map<dynamic, dynamic> j) {
    final types = _strings(j['types']);
    final prefixes = _strings(j['idPrefixes']);
    final resources = <String, ({List<String> types, List<String> prefixes})>{};
    for (final r in j['resources'] is List ? j['resources'] as List : const []) {
      if (r is String) {
        resources[r] = (types: types, prefixes: prefixes);
      } else if (r is Map && r['name'] is String) {
        resources[r['name'] as String] = (types: r['types'] is List ? _strings(r['types']) : types, prefixes: r['idPrefixes'] is List ? _strings(r['idPrefixes']) : prefixes);
      }
    }
    final catalogs = <AddonCatalog>[];
    for (final c in j['catalogs'] is List ? j['catalogs'] as List : const []) {
      if (c is! Map || c['type'] is! String || c['id'] is! String) continue;
      var search = false, searchOnly = false, needsGenre = false;
      var genres = <String>[];
      for (final e in c['extra'] is List ? c['extra'] as List : const []) {
        if (e is! Map) continue;
        final required = e['isRequired'] == true;
        if (e['name'] == 'search') {
          search = true;
          searchOnly = required;
        } else if (e['name'] == 'genre') {
          genres = _strings(e['options']);
          needsGenre = required;
        } else if (required && e['name'] != 'skip') {
          searchOnly = true; // Asks for something Vesper cannot give, so it is left out of shelves.
        }
      }
      // Older manifests list extras by name only.
      final names = _strings(c['extraSupported']);
      if (names.contains('search')) search = true;
      if (_strings(c['extraRequired']).contains('search')) searchOnly = true;
      if (genres.isEmpty) genres = _strings(c['genres']);
      final type = c['type'] as String;
      catalogs.add(AddonCatalog(type, c['id'] as String, '${c['name'] ?? c['id']}', search: search, searchOnly: searchOnly, genres: genres, needsGenre: needsGenre));
    }
    if (catalogs.isNotEmpty && !resources.containsKey('catalog')) resources['catalog'] = (types: types, prefixes: const []);
    final hints = j['behaviorHints'];
    return AddonManifest(
      id: '${j['id'] ?? ''}',
      name: '${j['name'] ?? 'Addon'}',
      logo: j['logo'] is String ? j['logo'] as String : null,
      description: '${j['description'] ?? ''}',
      version: '${j['version'] ?? ''}',
      types: types,
      configurable: hints is Map && (hints['configurable'] == true || hints['configurationRequired'] == true),
      catalogs: catalogs,
      resources: resources,
    );
  }
}

List<String> _strings(Object? v) => v is List ? [for (final x in v) if (x is String) x] : const [];

/// A film or series as a catalog or details reply gives it.
/// A trailer on YouTube, by its video id.
typedef AddonTrailer = ({String id, String title});

/// Someone in the cast or crew, with a photo when the addon has one.
typedef AddonPerson = ({String name, String role, String? photo});

final _ytId = RegExp(r'^[A-Za-z0-9_-]{6,20}$');

class AddonItem {
  const AddonItem({
    required this.id,
    required this.type,
    required this.name,
    this.poster,
    this.background,
    this.logo,
    this.description = '',
    this.year,
    this.rating,
    this.genres = const [],
    this.runtime,
    this.videos = const [],
    this.cast = const [],
    this.people = const [],
    this.trailers = const [],
    this.directors = const [],
    this.writers = const [],
    this.country,
    this.language,
    this.released,
    this.awards,
    this.certification,
  });
  final String id;
  final String type;
  final String name;
  final String? poster;
  final String? background;
  final String? logo;
  final String description;
  final String? year;
  final String? rating;
  final List<String> genres;
  final String? runtime;
  final List<String> cast;

  /// The cast with their parts and photos, directors first, when the addon gives them.
  final List<AddonPerson> people;
  final List<AddonTrailer> trailers;
  final List<String> directors;
  final List<String> writers;
  final String? country;
  final String? language;
  final DateTime? released;
  final String? awards;

  /// An age rating such as R or TV-MA.
  final String? certification;

  /// A series' episodes, in season and episode order.
  final List<AddonVideo> videos;

  static AddonItem? read(Object? j, {String? type}) {
    if (j is! Map || j['id'] is! String) return null;
    String? text(String k, [Map<dynamic, dynamic>? from]) {
      final v = (from ?? j)[k];
      final s = v == null || v is Map || v is List ? '' : '$v'.trim();
      return s.isEmpty ? null : s;
    }

    final videos = [for (final v in j['videos'] is List ? j['videos'] as List : const []) ?AddonVideo.read(v)]
      ..sort((a, b) => a.season != b.season ? a.season.compareTo(b.season) : a.episode.compareTo(b.episode));

    // Trailers come as stream objects with a YouTube id, in either of two lists.
    final trailers = <AddonTrailer>[];
    for (final list in [j['trailerStreams'], j['trailers']]) {
      for (final t in list is List ? list : const []) {
        if (t is! Map) continue;
        final id = '${t['ytId'] ?? t['source'] ?? ''}';
        if (!_ytId.hasMatch(id) || trailers.any((x) => x.id == id)) continue;
        trailers.add((id: id, title: '${t['title'] ?? t['name'] ?? t['type'] ?? 'Trailer'}'.trim()));
      }
    }

    // Links group people by what they did; older addons list plain names.
    final links = [for (final l in j['links'] is List ? j['links'] as List : const []) if (l is Map && l['name'] is String) l];
    List<String> linked(String category) => [for (final l in links) if ('${l['category']}'.toLowerCase() == category) l['name'] as String];
    final directors = {..._strings(j['director']), ...linked('directors')}.toList();
    final writers = {..._strings(j['writer']), ...linked('writers')}.toList();
    final names = {..._strings(j['cast']), ...linked('cast')}.toList();

    // Photos come from app_extras (AIOMetadata, Cinemeta) or credits lists with TMDB paths.
    final extras = j['app_extras'] is Map ? j['app_extras'] as Map : const {};
    final people = <AddonPerson>[];
    String? photo(Object? v) {
      final s = v is String ? v.trim() : '';
      if (s.startsWith('http')) return s;
      return s.startsWith('/') ? 'https://image.tmdb.org/t/p/w185$s' : null;
    }

    void add(Object? list, {String? role}) {
      for (final c in list is List ? list : const []) {
        if (c is! Map || c['name'] is! String) continue;
        final name = (c['name'] as String).trim();
        if (name.isEmpty || people.any((x) => x.name == name)) continue;
        people.add((name: name, role: role ?? '${c['character'] ?? c['job'] ?? ''}'.trim(), photo: photo(c['photo'] ?? c['profile_path'] ?? c['image'])));
      }
    }

    add(extras['directors'], role: 'Director');
    final crew = j['credits_crew'];
    add([for (final c in crew is List ? crew : const []) if (c is Map && c['job'] == 'Director') c], role: 'Director');
    add(extras['cast']);
    add(j['credits_cast']);
    for (final d in directors) {
      if (!people.any((x) => x.name == d)) people.insert(0, (name: d, role: 'Director', photo: null));
    }
    for (final n in names) {
      if (!people.any((x) => x.name == n)) people.add((name: n, role: '', photo: null));
    }

    final released = text('released');
    return AddonItem(
      id: j['id'] as String,
      type: text('type') ?? type ?? 'movie',
      name: text('name') ?? text('title') ?? '',
      poster: text('poster'),
      background: text('background'),
      logo: text('logo'),
      description: text('description') ?? '',
      year: text('releaseInfo') ?? text('year'),
      rating: text('imdbRating'),
      genres: {..._strings(j['genres'] ?? j['genre']), ...linked('genres')}.toList(),
      runtime: text('runtime'),
      cast: names,
      people: people,
      trailers: trailers,
      directors: directors,
      writers: writers,
      country: text('country'),
      language: text('language'),
      released: released == null ? null : DateTime.tryParse(released),
      awards: text('awards'),
      certification: text('certification', extras) ?? text('certification') ?? text('mpaa'),
      videos: videos,
    );
  }
}

/// One episode of a series.
class AddonVideo {
  const AddonVideo(this.id, this.title, this.season, this.episode, {this.thumbnail, this.overview = '', this.released});
  final String id;
  final String title;
  final int season;
  final int episode;
  final String? thumbnail;
  final String overview;
  final DateTime? released;

  static AddonVideo? read(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    int n(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
    final released = j['released'] is String ? DateTime.tryParse(j['released'] as String) : null;
    return AddonVideo(j['id'] as String, '${j['name'] ?? j['title'] ?? ''}'.trim(), n(j['season']), n(j['episode'] ?? j['number']), thumbnail: j['thumbnail'] is String ? j['thumbnail'] as String : null, overview: '${j['overview'] ?? j['description'] ?? ''}', released: released);
  }
}

/// A playable source for a film or episode. Torrents with no web address are left out.
class AddonStream {
  const AddonStream(this.url, this.name, this.title, {this.addon = '', this.binge, this.subtitles = const [], this.fileHints = const {}});
  final String url;

  /// The file's hash, size and name, when the addon names them, so subtitle
  /// addons such as OpenSubtitles can send the ones timed to this very file.
  final Map<String, String> fileHints;

  /// Streams of one kind across episodes (same source, quality, release
  /// group), so the next episode can keep to it.
  final String? binge;

  /// Subtitles the stream itself names.
  final List<AddonSubtitle> subtitles;

  /// The addon's short label, often quality and service, such as "AIO 4K".
  final String name;

  /// The longer description: file name, size, language.
  final String title;
  final String addon;

  static AddonStream? read(Object? j, String addon) {
    if (j is! Map) return null;
    final url = j['url'];
    if (url is! String || !(url.startsWith('http://') || url.startsWith('https://'))) return null;
    final title = '${j['description'] ?? j['title'] ?? ''}'.trim();
    final hints = j['behaviorHints'];
    final binge = hints is Map && hints['bingeGroup'] is String ? hints['bingeGroup'] as String : null;
    final subs = [for (final x in j['subtitles'] is List ? j['subtitles'] as List : const []) ?AddonSubtitle.read(x)];
    final file = {
      if (hints is Map)
        for (final k in const ['videoHash', 'videoSize', 'filename'])
          if (hints[k] != null && '${hints[k]}'.isNotEmpty) k: '${hints[k]}',
    };
    return AddonStream(url, '${j['name'] ?? addon}'.trim(), title, addon: addon, binge: binge, subtitles: subs, fileHints: file);
  }
}

/// A subtitle file an addon offers, such as one from OpenSubtitles.
class AddonSubtitle {
  const AddonSubtitle(this.url, this.lang, {this.label = ''});
  final String url;

  /// Usually a three-letter code, such as eng or spa.
  final String lang;
  final String label;

  static AddonSubtitle? read(Object? j) {
    if (j is! Map || j['url'] is! String) return null;
    final url = j['url'] as String;
    if (!(url.startsWith('http://') || url.startsWith('https://'))) return null;
    return AddonSubtitle(url, '${j['lang'] ?? ''}'.trim(), label: '${j['label'] ?? j['id'] ?? ''}'.trim());
  }
}

/// Speaks the Stremio addon protocol with one addon: plain JSON over HTTPS.
class StremioClient {
  StremioClient(this.base, {http.Client? client}) : _http = client ?? http.Client();
  final String base;
  final http.Client _http;

  Future<Map<dynamic, dynamic>> _get(String path) async {
    final http.Response res;
    try {
      res = await _http.get(Uri.parse('$base/$path'), headers: const {'Accept': 'application/json'}).timeout(_wait);
    } on Object {
      throw const AddonFailure('The addon did not answer.');
    }
    if (res.statusCode != 200) throw AddonFailure('The addon answered ${res.statusCode}.');
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw const AddonFailure('The addon sent something that is not JSON.');
    }
    if (j is! Map) throw const AddonFailure('The addon sent something unexpected.');
    return j;
  }

  static String _part(String s) => Uri.encodeComponent(s);

  Future<AddonManifest> manifest() async => AddonManifest.read(await _get('manifest.json'));

  /// One page of [c], from [skip], narrowed by [search] or [genre].
  Future<List<AddonItem>> catalog(AddonCatalog c, {int skip = 0, String? search, String? genre}) async {
    final extra = [
      if (search != null && search.isNotEmpty) 'search=${_part(search)}',
      if (genre != null) 'genre=${_part(genre)}',
      if (skip > 0) 'skip=$skip',
    ].join('&');
    final j = await _get('catalog/${_part(c.type)}/${_part(c.id)}${extra.isEmpty ? '' : '/$extra'}.json');
    return [for (final m in j['metas'] is List ? j['metas'] as List : const []) ?AddonItem.read(m, type: c.type)];
  }

  Future<AddonItem?> meta(String type, String id) async => AddonItem.read((await _get('meta/${_part(type)}/${_part(id)}.json'))['meta'], type: type);

  /// [file] adds the stream's hash, size and name, as Stremio sends them, for subtitles timed to that file.
  Future<List<AddonSubtitle>> subtitles(String type, String id, {Map<String, String> file = const {}}) async {
    final extra = file.isEmpty ? '' : '/${[for (final e in file.entries) '${e.key}=${_part(e.value)}'].join('&')}';
    final j = await _get('subtitles/${_part(type)}/${_part(id)}$extra.json');
    return [for (final s in j['subtitles'] is List ? j['subtitles'] as List : const []) ?AddonSubtitle.read(s)];
  }

  Future<List<AddonStream>> streams(String type, String id, String addon) async {
    final j = await _get('stream/${_part(type)}/${_part(id)}.json');
    return [for (final s in j['streams'] is List ? j['streams'] as List : const []) ?AddonStream.read(s, addon)];
  }
}
