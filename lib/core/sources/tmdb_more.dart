import 'dart:convert';

import 'package:http/http.dart' as http;

import 'tmdb.dart' show TmdbFailure, tmdbBase;

const _wait = Duration(seconds: 10);
const _image = 'https://image.tmdb.org/t/p';

/// A TMDB image at a width, such as w342 for a poster or w1280 for a backdrop.
String? tmdbImage(Object? path, String size) => path is String && RegExp(r'^/[A-Za-z0-9._-]+$').hasMatch(path) ? '$_image/$size$path' : null;

/// A film or series as TMDB lists them, in More like this, a collection, a
/// person's credits or Discover. It opens through its IMDb id, found on a press.
class TmdbTitle {
  const TmdbTitle({required this.id, required this.series, required this.name, this.poster, this.backdrop, this.year, this.rating, this.role, this.popularity = 0, this.overview = ''});
  final int id;
  final bool series;
  final String name;
  final String? poster;
  final String? backdrop;
  final String? year;
  final double? rating;

  /// The part played, in a person's credits.
  final String? role;
  final double popularity;
  final String overview;

  static TmdbTitle? read(Object? j, {bool? series}) {
    if (j is! Map || j['id'] is! int) return null;
    final tv = series ?? (j['media_type'] == 'tv' || (j['media_type'] == null && j['first_air_date'] != null));
    if (j['media_type'] != null && j['media_type'] != 'tv' && j['media_type'] != 'movie') return null;
    final date = '${(tv ? j['first_air_date'] : j['release_date']) ?? ''}';
    final rating = (j['vote_average'] as num?)?.toDouble();
    return TmdbTitle(
      id: j['id'] as int,
      series: tv,
      name: '${(tv ? j['name'] : j['title']) ?? j['name'] ?? j['title'] ?? ''}',
      poster: tmdbImage(j['poster_path'], 'w342'),
      backdrop: tmdbImage(j['backdrop_path'], 'w780'),
      year: date.length >= 4 ? date.substring(0, 4) : null,
      rating: rating == null || rating == 0 ? null : rating,
      role: j['character'] is String && (j['character'] as String).isNotEmpty ? j['character'] as String : null,
      popularity: (j['popularity'] as num?)?.toDouble() ?? 0,
      overview: '${j['overview'] ?? ''}',
    );
  }
}

/// What TMDB adds to a title's page: the studios, the saga it belongs to,
/// More like this, and each episode's rating by season.
class TmdbExtras {
  const TmdbExtras({required this.id, this.companies = const [], this.collection, this.similar = const [], this.seasons = 0});
  final int id;
  final List<({String name, String? logo})> companies;
  final ({int id, String name})? collection;
  final List<TmdbTitle> similar;
  final int seasons;
}

/// Someone from the cast, with the films and series they were in.
class TmdbPerson {
  const TmdbPerson({required this.id, required this.name, this.photo, this.bio = '', this.born, this.place, this.department, this.credits = const []});
  final int id;
  final String name;
  final String? photo;
  final String bio;
  final String? born;
  final String? place;
  final String? department;
  final List<TmdbTitle> credits;
}

/// The owner's TMDB key, for the parts of a title's page Cinemeta and the
/// addons do not give. The same key as Settings, Movie details.
class TmdbMore {
  TmdbMore(this.key, {http.Client? client}) : _http = client ?? http.Client();
  final String key;
  final http.Client _http;

  bool get _isToken => key.startsWith('eyJ');

  Future<Object?> _get(String path, [Map<String, String> params = const {}]) async {
    final uri = Uri.parse('$tmdbBase$path').replace(queryParameters: {...params, if (!_isToken) 'api_key': key});
    final http.Response res;
    try {
      res = await _http.get(uri, headers: {'Accept': 'application/json', if (_isToken) 'Authorization': 'Bearer $key'}).timeout(_wait);
    } catch (_) {
      throw const TmdbFailure('Vesper could not reach TMDB.');
    }
    if (res.statusCode == 401) throw const TmdbFailure('TMDB did not accept this key.');
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw const TmdbFailure('TMDB could not answer right now.');
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw const TmdbFailure('TMDB sent a reply Vesper could not read.');
    }
  }

  static List<Object?> _list(Object? j, String k) => j is Map && j[k] is List ? j[k] as List : const [];

  /// TMDB's id for an IMDb id.
  Future<int?> findImdb(String imdb, {required bool series}) async {
    final j = await _get('/find/$imdb', {'external_source': 'imdb_id'});
    final hit = _list(j, series ? 'tv_results' : 'movie_results').firstOrNull ?? _list(j, series ? 'movie_results' : 'tv_results').firstOrNull;
    return hit is Map && hit['id'] is int ? hit['id'] as int : null;
  }

  /// The IMDb id of a TMDB title, to open it through the addons.
  Future<String?> imdbOf(int id, {required bool series}) async {
    final j = await _get('/${series ? 'tv' : 'movie'}/$id/external_ids');
    final v = j is Map ? j['imdb_id'] : null;
    return v is String && v.startsWith('tt') ? v : null;
  }

  Future<TmdbExtras?> extras(int id, {required bool series}) async {
    final j = await _get('/${series ? 'tv' : 'movie'}/$id', {'append_to_response': 'recommendations,similar'});
    if (j is! Map) return null;
    final companies = [
      for (final c in _list(j, series ? 'networks' : 'production_companies').take(6))
        if (c is Map && c['name'] is String) (name: c['name'] as String, logo: tmdbImage(c['logo_path'], 'w185')),
    ];
    final col = j['belongs_to_collection'];
    var similar = [for (final r in _list(j['recommendations'], 'results')) ?TmdbTitle.read(r, series: series)];
    if (similar.length < 6) similar = [...similar, for (final r in _list(j['similar'], 'results')) ?TmdbTitle.read(r, series: series)];
    final seen = <int>{};
    return TmdbExtras(
      id: id,
      companies: companies,
      collection: col is Map && col['id'] is int ? (id: col['id'] as int, name: '${col['name'] ?? 'Collection'}') : null,
      similar: [for (final s in similar) if (s.poster != null && seen.add(s.id)) s].take(20).toList(),
      seasons: (j['number_of_seasons'] as num?)?.toInt() ?? 0,
    );
  }

  /// A saga's films, oldest first.
  Future<List<TmdbTitle>> collection(int id) async {
    final parts = [for (final r in _list(await _get('/collection/$id'), 'parts')) ?TmdbTitle.read(r, series: false)];
    parts.sort((a, b) => (a.year ?? '9999').compareTo(b.year ?? '9999'));
    return parts;
  }

  /// Each episode's rating in one season, by episode number.
  Future<Map<int, double>> seasonRatings(int id, int season) async {
    final out = <int, double>{};
    for (final e in _list(await _get('/tv/$id/season/$season'), 'episodes')) {
      if (e is! Map) continue;
      final n = (e['episode_number'] as num?)?.toInt();
      final r = (e['vote_average'] as num?)?.toDouble();
      if (n != null && r != null && r > 0) out[n] = r;
    }
    return out;
  }

  /// The person by name, the best known first, with their films and series.
  Future<TmdbPerson?> personNamed(String name) async {
    final hit = _list(await _get('/search/person', {'query': name, 'include_adult': 'false'}), 'results').firstOrNull;
    return hit is Map && hit['id'] is int ? person(hit['id'] as int) : null;
  }

  Future<TmdbPerson?> person(int id) async {
    final j = await _get('/person/$id', {'append_to_response': 'combined_credits'});
    if (j is! Map) return null;
    final credits = j['combined_credits'] is Map ? j['combined_credits'] as Map : const {};
    final seen = <String>{};
    final list = [
      for (final c in [..._list(credits, 'cast'), ..._list(credits, 'crew')])
        if (TmdbTitle.read(c) case final t? when t.poster != null && seen.add('${t.series}${t.id}')) t,
    ]..sort((a, b) => b.popularity.compareTo(a.popularity));
    return TmdbPerson(
      id: id,
      name: '${j['name'] ?? ''}',
      photo: tmdbImage(j['profile_path'], 'h632'),
      bio: '${j['biography'] ?? ''}',
      born: j['birthday'] as String?,
      place: j['place_of_birth'] as String?,
      department: j['known_for_department'] as String?,
      credits: list,
    );
  }

  /// TMDB's genres for films or series, by id.
  Future<Map<int, String>> genres({required bool series}) async => {
    for (final g in _list(await _get('/genre/${series ? 'tv' : 'movie'}/list'), 'genres'))
      if (g is Map && g['id'] is int) g['id'] as int: '${g['name']}',
  };

  /// A TV network's logo, as an image address, such as Netflix's.
  Future<String?> networkLogo(int id) async {
    final j = await _get('/network/$id');
    final p = j is Map ? j['logo_path'] : null;
    return p is String && p.isNotEmpty ? 'https://image.tmdb.org/t/p/w500$p' : null;
  }

  /// One page of films or series whose name matches [query].
  Future<List<TmdbTitle>> search({required bool series, required String query, int page = 1}) async {
    final j = await _get('/search/${series ? 'tv' : 'movie'}', {'query': query, 'page': '$page', 'include_adult': 'false'});
    return [for (final r in _list(j, 'results')) ?TmdbTitle.read(r, series: series)];
  }

  /// One page of Discover: films or series by genre, year and order.
  Future<List<TmdbTitle>> discover({required bool series, int? genre, int? year, String sort = 'popularity.desc', int page = 1}) async {
    final j = await _get('/discover/${series ? 'tv' : 'movie'}', {
      'sort_by': sort,
      'page': '$page',
      'include_adult': 'false',
      if (genre != null) 'with_genres': '$genre',
      if (year != null) series ? 'first_air_date_year' : 'primary_release_year': '$year',
      // Top rated means rated by enough people to count.
      if (sort.startsWith('vote_average')) 'vote_count.gte': '300',
    });
    return [for (final r in _list(j, 'results')) ?TmdbTitle.read(r, series: series)];
  }
}
