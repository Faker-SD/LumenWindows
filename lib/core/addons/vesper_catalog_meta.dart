// Turns TMDB's replies into the Stremio shapes stremio.dart reads, for Vesper
// Catalog. Pure, so tests can feed it hand-written replies. TMDB's API is
// public: developer.themoviedb.org.

import 'vesper_catalog.dart' show CatalogList;
import 'vesper_catalog_anime.dart';

const _img = 'https://image.tmdb.org/t/p/';
const _castKept = 20;
const _writersKept = 6;

final _imagePath = RegExp(r'^/[A-Za-z0-9._-]+$');
final _videoId = RegExp(r'^[A-Za-z0-9_-]{6,20}$');

/// An IMDb title id, the only kind stream addons look up.
final imdbIdPattern = RegExp(r'^tt\d{5,10}$');

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

List<Map<String, Object?>> _maps(Object? holder, String key) {
  final list = holder is Map ? holder[key] : null;
  return list is List ? [for (final m in list) if (m is Map) m.cast<String, Object?>()] : const [];
}

/// A TMDB picture at [size], such as w500 or original. Null for anything that
/// is not a plain TMDB path.
String? tmdbImage(Object? path, String size) => path is String && _imagePath.hasMatch(path) ? '$_img$size$path' : null;

String? _year(Object? date) => _str(date) != null && RegExp(r'^\d{4}').hasMatch(date as String) ? date.substring(0, 4) : null;

/// A day as Stremio addons write it, from TMDB's `2024-05-01`.
String? _released(Object? date) => _str(date) != null && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date as String) ? '${date}T00:00:00.000Z' : null;

String? _rating(Map r) {
  final score = r['vote_average'];
  final votes = r['vote_count'];
  return score is num && score > 0 && votes is num && votes > 0 ? score.toStringAsFixed(1) : null;
}

/// One title in a list. [genres] names TMDB's genre ids.
Map<String, Object?> catalogItem(Map r, String type, String imdb, Map<int, String> genres) => {
  'id': imdb,
  'type': type,
  'name': _str(r['title']) ?? _str(r['name']) ?? '',
  'poster': ?tmdbImage(r['poster_path'], 'w500'),
  'background': ?tmdbImage(r['backdrop_path'], 'original'),
  'description': ?_str(r['overview']),
  'releaseInfo': ?_year(r['release_date'] ?? r['first_air_date']),
  'imdbRating': ?_rating(r),
  'genres': [
    if (r['genre_ids'] case final List ids)
      for (final g in ids) ?genres[g],
  ],
};

// The English logo people liked most, then one with no words. Flutter cannot
// draw SVG, so only PNGs count.
String? _logo(Map d) {
  final logos = [for (final l in _maps(d['images'], 'logos')) if ('${l['file_path']}'.toLowerCase().endsWith('.png')) l];
  double score(Map l) => (l['vote_average'] as num?)?.toDouble() ?? 0;
  for (final lang in ['en', null]) {
    final fit = logos.where((l) => l['iso_639_1'] == lang).toList()..sort((a, b) => score(b).compareTo(score(a)));
    if (fit.isNotEmpty) return tmdbImage(fit.first['file_path'], 'original');
  }
  return null;
}

// Official trailers first, then teasers, each YouTube id once.
List<Map<String, Object?>> _trailers(Map d) {
  final fit = [
    for (final v in _maps(d['videos'], 'results'))
      if (v['site'] == 'YouTube' && _videoId.hasMatch('${v['key']}') && (v['type'] == 'Trailer' || v['type'] == 'Teaser')) v,
  ];
  int rank(Map v) => (v['type'] == 'Trailer' ? 0 : 2) + (v['official'] == true ? 0 : 1);
  final ordered = [...fit.indexed]..sort((a, b) => rank(a.$2) != rank(b.$2) ? rank(a.$2) - rank(b.$2) : a.$1 - b.$1);
  final seen = <String>{};
  return [
    for (final (_, v) in ordered)
      if (seen.add('${v['key']}')) {'ytId': v['key'], 'title': ?_str(v['name']), 'kind': v['type']},
  ];
}

const _backdropsKept = 12;

// The title's other wide pictures, for the trailer cards: ones with no words
// on them first, then English ones, each the most liked first, never the main
// backdrop. w780 is plenty for a card 260 across.
List<String> _backdrops(Map d) {
  final main = d['backdrop_path'];
  final all = [for (final b in _maps(d['images'], 'backdrops')) if (b['file_path'] != main) b];
  double score(Map b) => (b['vote_average'] as num?)?.toDouble() ?? 0;
  final ordered = [
    for (final lang in [null, 'en']) ...(all.where((b) => b['iso_639_1'] == lang).toList()..sort((a, b) => score(b).compareTo(score(a)))),
  ];
  return {for (final b in ordered) ?tmdbImage(b['file_path'], 'w780')}.take(_backdropsKept).toList();
}

Map<String, Object?> _person(Map c, String? character) => {
  'name': _str(c['name']),
  'character': ?_str(character),
  'photo': ?tmdbImage(c['profile_path'], 'w185'),
};

List<String> _distinct(Iterable<String?> names, int most) => {...names.whereType<String>()}.take(most).toList();

String? _language(Map d) {
  final code = _str(d['original_language']);
  if (code == null) return null;
  final named = _maps(d, 'spoken_languages').where((l) => l['iso_639_1'] == code).firstOrNull;
  return _str(named?['english_name']) ?? code;
}

// What both kinds share.
Map<String, Object?> _common(String imdb, String type, Map d) => {
  'id': imdb,
  'type': type,
  'name': _str(d['title']) ?? _str(d['name']) ?? '',
  'poster': ?tmdbImage(d['poster_path'], 'w500'),
  'background': ?tmdbImage(d['backdrop_path'], 'original'),
  'logo': ?_logo(d),
  'description': ?_str(d['overview']),
  'imdbRating': ?_rating(d),
  'genres': [for (final g in _maps(d, 'genres')) ?_str(g['name'])],
  'country': [for (final c in _maps(d, 'production_countries')) ?_str(c['name'])],
  'language': ?_language(d),
  'trailerStreams': _trailers(d),
};

// The age rating where the person lives, else in the US.
String? _rated(List<Map<String, Object?>> byCountry, String region, String? Function(Map) read) {
  for (final c in {region, 'US'}) {
    for (final r in byCountry.where((r) => r['iso_3166_1'] == c)) {
      if (read(r) case final v?) return v;
    }
  }
  return null;
}

/// A film's page, from its details sent with credits, images, videos and
/// release dates.
Map<String, Object?> movieMeta(String imdb, Map d, String region) {
  final crew = _maps(d['credits'], 'crew');
  final runtime = d['runtime'];
  String? cinemaRating(Map r) {
    final dates = _maps(r, 'release_dates');
    final rated = [...dates.where((x) => x['type'] == 3), ...dates].map((x) => _str(x['certification'])).whereType<String>();
    return rated.firstOrNull;
  }

  return {
    ..._common(imdb, 'movie', d),
    'releaseInfo': ?_year(d['release_date']),
    'released': ?_released(d['release_date']),
    'runtime': ?(runtime is num && runtime > 0 ? '${runtime.round()} min' : null),
    'status': ?_str(d['status']),
    'app_extras': {
      'cast': [for (final c in _maps(d['credits'], 'cast').take(_castKept)) if (_str(c['name']) != null) _person(c, c['character'] as String?)],
      'directors': [for (final n in _distinct(crew.where((c) => c['job'] == 'Director').map((c) => _str(c['name'])), _writersKept)) {'name': n}],
      'writers': [for (final n in _distinct(crew.where((c) => c['department'] == 'Writing').map((c) => _str(c['name'])), _writersKept)) {'name': n}],
      'certification': ?_rated(_maps(d['release_dates'], 'results'), region, cinemaRating),
      'backdrops': _backdrops(d),
    },
  };
}

/// One episode of a series, from a season's reply.
Map<String, Object?> _episode(String imdb, Map e) {
  final s = e['season_number'] as int;
  final n = e['episode_number'] as int;
  final runtime = e['runtime'];
  return {
    'id': '$imdb:$s:$n',
    'title': _str(e['name']) ?? 'Episode $n',
    'name': _str(e['name']) ?? 'Episode $n',
    'season': s,
    'episode': n,
    'overview': ?_str(e['overview']),
    'thumbnail': ?tmdbImage(e['still_path'], 'w500'),
    'released': ?_released(e['air_date']),
    'runtime': ?(runtime is num && runtime > 0 ? '${runtime.round()} min' : null),
  };
}

/// A show's episodes with IMDb's count wherever IMDb has more in a season
/// than TMDB: TMDB folds two-part episodes into one (Friends' wedding, the
/// owner's ask, 2026-11-11), while stream addons, subtitles and skip times
/// all go by IMDb's numbers. Such a season takes IMDb's list whole, so every
/// number after a fold is right too, with TMDB's pictures, words and running
/// times where an episode matches by name or by air date. Seasons where TMDB
/// has as many or more (new episodes IMDb has yet to list) stay TMDB's.
List<Map<String, Object?>> _withImdbCounts(List<Map<String, Object?>> tmdb, List<Map<String, Object?>> imdb) {
  Map<int, List<Map<String, Object?>>> bySeason(List<Map<String, Object?>> l) {
    final out = <int, List<Map<String, Object?>>>{};
    for (final e in l) {
      (out[e['season'] as int] ??= []).add(e);
    }
    return out;
  }

  final t = bySeason(tmdb);
  final i = bySeason(imdb);
  String key(Object? name) => '${name ?? ''}'.toLowerCase().replaceAll(RegExp(r'\(\d\)|part \d|[^a-z0-9]'), '');
  String day(Object? when) => '${when ?? ''}'.length >= 10 ? '$when'.substring(0, 10) : '';
  final out = <Map<String, Object?>>[];
  for (final s in t.keys) {
    final mine = t[s]!;
    final theirs = i[s];
    if (s == 0 || theirs == null || theirs.length <= mine.length) {
      out.addAll(mine);
      continue;
    }
    for (final e in theirs) {
      final match = mine.where((m) => key(m['title']).isNotEmpty && key(m['title']) == key(e['title'])).firstOrNull ?? mine.where((m) => day(m['released']).isNotEmpty && day(m['released']) == day(e['released'])).firstOrNull;
      out.add({
        ...?match,
        ...e,
        'thumbnail': ?(match?['thumbnail'] ?? e['thumbnail']),
        'overview': ?(e['overview'] ?? match?['overview']),
        'runtime': ?match?['runtime'],
      });
    }
  }
  return out;
}

/// A series' page, from its details sent with content ratings, external ids,
/// aggregate credits, images and videos, and every season's own reply. For
/// anime, [cinemeta] is Cinemeta's reply for the same show, whose season
/// numbers the episodes take (see `vesper_catalog_anime.dart`).
///
/// For any other show, [imdbOrder] is Cinemeta's reply too: where TMDB counts
/// a season's last episodes as one (Friends' two-part wedding, 2026-11-11),
/// the ones IMDb counts beyond TMDB's last are added, so their streams can be found.
Map<String, Object?> seriesMeta(String imdb, Map d, List<Map> seasons, String region, {Object? cinemeta, Object? imdbOrder}) {
  final status = _str(d['status']);
  final ended = status == 'Ended' || status == 'Canceled';
  final start = _year(d['first_air_date']);
  final end = _year(d['last_air_date']);
  final runtimes = d['episode_run_time'];
  final runtime = runtimes is List && runtimes.isNotEmpty ? runtimes.first : (d['last_episode_to_air'] is Map ? (d['last_episode_to_air'] as Map)['runtime'] : null);
  final crew = _maps(d['aggregate_credits'], 'crew').where((c) => c['department'] == 'Writing').toList()
    ..sort((a, b) => ((b['total_episode_count'] as num?) ?? 0).compareTo((a['total_episode_count'] as num?) ?? 0));
  String? roleOf(Map c) => _maps(c, 'roles').map((r) => _str(r['character'])).whereType<String>().firstOrNull;
  final episodes = [
    for (final s in seasons)
      for (final e in _maps(s, 'episodes'))
        if (e['season_number'] is int && e['episode_number'] is int) _episode(imdb, e),
  ];
  final cEpisodes = cinemeta == null ? const <Map<String, Object?>>[] : cinemetaEpisodes(imdb, cinemeta);
  final renumbered = cinemeta == null ? null : renumberAnime(episodes, cEpisodes);
  final counted = cinemeta != null && renumbered == null && cEpisodes.isNotEmpty
      ? withCinemetaNames(episodes, cEpisodes)
      : renumbered != null || imdbOrder == null
      ? episodes
      : _withImdbCounts(episodes, cinemetaEpisodes(imdb, imdbOrder));

  return {
    ..._common(imdb, 'series', d),
    'releaseInfo': ?(start == null ? null : (ended && end != null && end != start ? '$start-$end' : start)),
    'released': ?_released(d['first_air_date']),
    'runtime': ?(runtime is num && runtime > 0 ? '${runtime.round()} min' : null),
    'status': ?(status == 'Returning Series' ? 'Continuing' : status),
    'videos': renumbered?.videos ?? counted,
    'app_extras': {
      'cast': [for (final c in _maps(d['aggregate_credits'], 'cast').take(_castKept)) if (_str(c['name']) != null) _person(c, roleOf(c))],
      'directors': [for (final n in _distinct(_maps(d, 'created_by').map((c) => _str(c['name'])), _writersKept)) {'name': n}],
      'writers': [for (final n in _distinct(crew.map((c) => _str(c['name'])), _writersKept)) {'name': n}],
      'certification': ?_rated(_maps(d['content_ratings'], 'results'), region, (r) => _str(r['rating'])),
      'seasonPosters': _seasonPosters(d, renumbered?.posterFrom),
      'backdrops': _backdrops(d),
    },
  };
}

// Indexed by season number, so slot 0 is Specials and season N is always at
// N; a season with no poster, Specials included, leaves its slot null. Each
// slot also names its season, for readers that go by name. When anime
// seasons were renumbered, [from] says which TMDB season's poster each new
// season may show, and the rest have none.
List<Map<String, Object?>?> _seasonPosters(Map d, [Map<int, int>? from]) {
  final tmdb = <int, String>{
    for (final s in _maps(d, 'seasons'))
      if (s['season_number'] case final int n when n >= 0 && n < 1000) n: ?tmdbImage(s['poster_path'], 'w500'),
  };
  final art = from == null ? tmdb : {for (final e in from.entries) e.key: ?tmdb[e.value]};
  if (art.isEmpty) return const [];
  final last = art.keys.reduce((a, b) => a > b ? a : b);
  return [
    for (var n = 0; n <= last; n++) art[n] == null ? null : {'season': n, 'poster': art[n]},
  ];
}


/// Days back the spotlight looks, and how many films it shows.
const spotlightDays = 60, spotlightCount = 10;

/// The spotlight, the same on the PC, the TV and the phone (the owner, 2026-12-22): the most watched films that
/// came out in the last [spotlightDays] days, by TMDB. Not one of Home's rows; Movies' spotlight asks for it.
CatalogList get spotlightList {
  String day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final now = DateTime.now();
  return CatalogList('vc.spotlight', 'movie', 'New movies', '/discover/movie', genres: false, params: {
    'sort_by': 'popularity.desc',
    'include_adult': 'false',
    'primary_release_date.gte': day(now.subtract(const Duration(days: spotlightDays))),
    'primary_release_date.lte': day(now),
    'vote_count.gte': '20',
  });
}
