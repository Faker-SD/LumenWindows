import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;

import 'normalize.dart';

const tmdbBase = 'https://api.themoviedb.org/3';

/// A TMDB v3 key built into this copy of Vesper with
/// `--dart-define=VESPER_TMDB=...`, or empty. It is never written in the repo,
/// and log.dart hides it from every line. See docs/RUNBOOK.md.
const tmdbBuiltInKey = String.fromEnvironment('VESPER_TMDB');

/// TMDB's terms ask every app that uses it to say this.
const tmdbCredit = 'This product uses the TMDB API but is not endorsed or certified by TMDB.';

const _refusedKey = 'TMDB did not accept this key.';
const _imageBase = 'https://image.tmdb.org/t/p/w1280';
const _wait = Duration(seconds: 10);
const _parseAwayAt = 30000;
const _readAwayAt = 200 * 1024;
const _castShown = 8;
const _similarKept = 20;

/// A failed request. Its text never quotes the address, which can hold the key.
class TmdbFailure implements Exception {
  const TmdbFailure(this.message, {this.refused = false, this.unreachable = false});
  final String message;

  /// TMDB turned the key away.
  final bool refused;

  /// TMDB could not be reached at all.
  final bool unreachable;
  @override
  String toString() => message;
}

class TmdbDetails {
  const TmdbDetails({required this.id, this.overview, this.rating, this.cast = const [], this.trailer, this.backdrop, this.similar = const []});
  final int id;
  final String? overview;
  final double? rating;
  final List<String> cast;

  /// A YouTube video id, already checked. See [trailerLink].
  final String? trailer;

  /// A full image address.
  final String? backdrop;

  /// Titles only. Whether the library has them is decided on this device.
  final List<String> similar;
}

/// The only link Vesper opens from TMDB data. It is built here, so a reply can
/// never point the browser anywhere but a YouTube video.
String? trailerLink(String? id) => id != null && _videoId.hasMatch(id) ? 'https://www.youtube.com/watch?v=$id' : null;

final _videoId = RegExp(r'^[A-Za-z0-9_-]{6,20}$');
final _imagePath = RegExp(r'^/[A-Za-z0-9._-]+$');

final _boxedTag = RegExp(r'^\s*[|\[(]\s*[A-Z0-9+]{2,4}\s*[|\])]\s*[-:]?\s*');
final _plainTag = RegExp(r'^\s*[A-Z]{2,3}\s*[-:|]\s+');
final _yearInBrackets = RegExp(r'[(\[]((?:19|20)\d{2})[)\]]');
final _anyBrackets = RegExp(r'[\[(][^\])]*[\])]');
final _bareYear = RegExp(r'\b((?:19|20)\d{2})\s*$');
final _releaseTags = RegExp(r'\b(8k|4k|uhd|fhd|hd|sd|hevc|x26[45]|h26[45]|\d{3,4}p|web-?dl|webrip|bluray|brrip|dvdrip|multi|dubbed|subbed|vostfr)\b', caseSensitive: false);

/// What to search for: providers write `EN - The Matrix (1999) [4K]` or
/// `The.Matrix.1999.1080p`. A bare year is only trusted on a release-style name,
/// because `Blade Runner 2049` and `Space 1999` end in numbers too.
(String, int?) cleanTitle(String raw, {int? year}) {
  var s = raw.trim().replaceFirst(_boxedTag, '').replaceFirst(_plainTag, '');
  var found = year;
  final inside = _yearInBrackets.firstMatch(s);
  if (inside != null) found ??= int.parse(inside[1]!);
  final dotted = !s.contains(' ') && s.contains(RegExp(r'[._]'));
  if (dotted) s = s.replaceAll(RegExp(r'[._]+'), ' ');
  final tagged = _releaseTags.hasMatch(s);
  s = s.replaceAll(_anyBrackets, ' ');
  final tag = _releaseTags.firstMatch(s);
  if (tag != null) s = s.substring(0, tag.start);
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (dotted || tagged) {
    final bare = _bareYear.firstMatch(s);
    if (bare != null && bare.start > 0) {
      found ??= int.parse(bare[1]!);
      s = s.substring(0, bare.start).trim();
    }
  }
  s = s.replaceFirst(RegExp(r'[\s\-–:|]+$'), '');
  return (s.isEmpty ? raw.trim() : s, found);
}

String _compact(Object? text) => norm(text as String?).replaceAll(' ', '');

int? _yearOf(Object? date) => int.tryParse('$date'.split('-').first);

/// The result that really is this title, or null. TMDB answers fuzzily, and a
/// page showing the wrong film is worse than a plain page, so a result counts
/// only when its name matches and its year agrees to within one.
Map<String, Object?>? pickMatch(List<Object?> results, String title, int? year) {
  final want = _compact(title);
  if (want.isEmpty) return null;
  for (final r in results.whereType<Map>().take(10)) {
    final names = [r['title'], r['name'], r['original_title'], r['original_name']].whereType<String>().map(_compact);
    if (!names.contains(want)) continue;
    final at = _yearOf(r['release_date'] ?? r['first_air_date']);
    if (year != null && at != null && (at - year).abs() > 1) continue;
    return r.cast<String, Object?>();
  }
  return null;
}

String? _text(Object? v) {
  final t = v is String ? v.trim() : '';
  return t.isEmpty ? null : t;
}

List<Map<String, Object?>> _list(Object? holder, String key) {
  final list = holder is Map ? holder[key] : null;
  return list is List ? list.whereType<Map>().map((m) => m.cast<String, Object?>()).toList() : const [];
}

String? _pickTrailer(List<Map<String, Object?>> videos) {
  final fit = videos.where((v) => v['site'] == 'YouTube' && _videoId.hasMatch('${v['key']}')).toList();
  int rank(Map<String, Object?> v) => (v['type'] == 'Trailer' ? 0 : (v['type'] == 'Teaser' ? 2 : 4)) + (v['official'] == true ? 0 : 1);
  final ordered = fit.where((v) => v['type'] == 'Trailer' || v['type'] == 'Teaser').toList()..sort((a, b) => rank(a).compareTo(rank(b)));
  return ordered.isEmpty ? null : ordered.first['key'] as String;
}

/// Reads one details reply, sent with credits, videos and recommendations.
TmdbDetails parseDetails(String body) {
  final j = jsonDecode(body);
  if (j is! Map || j['id'] is! int) throw const TmdbFailure('TMDB sent a reply Vesper could not read.');
  final votes = (j['vote_count'] as num?) ?? 0;
  final score = j['vote_average'];
  final path = j['backdrop_path'];
  return TmdbDetails(
    id: j['id'] as int,
    overview: _text(j['overview']),
    rating: score is num && score > 0 && votes > 0 ? (score * 10).round() / 10 : null,
    cast: [for (final c in _list(j['credits'], 'cast').take(_castShown)) ?_text(c['name'])],
    trailer: _pickTrailer(_list(j['videos'], 'results')),
    backdrop: path is String && _imagePath.hasMatch(path) ? '$_imageBase$path' : null,
    similar: [for (final r in _list(j['recommendations'], 'results').take(_similarKept)) ?_text(r['title'] ?? r['name'])],
  );
}

/// Talks to TMDB with the owner's own key. Only a title and a year ever leave
/// in a request. The HTTP client is passed in so tests never reach the network.
class TmdbClient {
  TmdbClient(this.key, {http.Client? client}) : _client = client ?? http.Client(), _ownsClient = client == null;

  final String key;
  final http.Client _client;
  final bool _ownsClient;

  // TMDB gives every account both a short key and a long read token.
  bool get _isToken => key.startsWith('eyJ');

  Future<http.Response> _get(String path, [Map<String, String> params = const {}]) async {
    final uri = Uri.parse('$tmdbBase$path').replace(queryParameters: {...params, if (!_isToken) 'api_key': key});
    try {
      return await _client.get(uri, headers: {'Accept': 'application/json', if (_isToken) 'Authorization': 'Bearer $key'}).timeout(_wait);
    } catch (_) {
      // The error would quote the address, and the address holds the key.
      throw const TmdbFailure('Vesper could not reach TMDB.', unreachable: true);
    }
  }

  /// The reply at [path], read. A busy answer is tried once more after a moment.
  Future<Object?> getJson(String path, [Map<String, String> params = const {}]) async {
    var res = await _get(path, params);
    if (res.statusCode == 429) {
      final wait = int.tryParse(res.headers['retry-after'] ?? '') ?? 1;
      await Future<void>.delayed(Duration(seconds: wait.clamp(1, 5)));
      res = await _get(path, params);
    }
    if (res.statusCode == 401) throw const TmdbFailure(_refusedKey, refused: true);
    if (res.statusCode != 200) throw const TmdbFailure('TMDB could not answer right now.');
    final body = res.body;
    try {
      // A series' details with its seasons can run to megabytes, which would
      // hold up the screen while read.
      return body.length > _readAwayAt ? await Isolate.run(() => jsonDecode(body)) : jsonDecode(body);
    } catch (_) {
      throw const TmdbFailure('TMDB sent a reply Vesper could not read.');
    }
  }

  /// False when TMDB refuses the key. Sends nothing but the key.
  Future<bool> checkKey() async {
    final res = await _get('/configuration');
    if (res.statusCode == 200) return true;
    if (res.statusCode == 401) return false;
    throw const TmdbFailure('TMDB could not answer right now.');
  }

  Future<Map<String, Object?>?> _search(String title, int? askYear, int? year, bool series) async {
    final yearName = series ? 'first_air_date_year' : 'year';
    final found = await getJson(series ? '/search/tv' : '/search/movie', {'query': title, 'include_adult': 'false', if (askYear != null) yearName: '$askYear'});
    return pickMatch(found is Map && found['results'] is List ? found['results'] as List : const [], title, year);
  }

  /// Null when TMDB has nothing that really matches.
  Future<TmdbDetails?> lookup(String title, int? year, {required bool series}) async {
    // Providers' years are often a year off, and the search treats them strictly.
    final hit = await _search(title, year, year, series) ?? (year == null ? null : await _search(title, null, year, series));
    final id = hit?['id'];
    if (id is! int) return null;
    final res = await _get('${series ? '/tv' : '/movie'}/$id', {'append_to_response': 'credits,videos,recommendations'});
    if (res.statusCode == 401) throw const TmdbFailure(_refusedKey, refused: true);
    if (res.statusCode != 200) throw const TmdbFailure('TMDB could not answer right now.');
    final body = res.body;
    try {
      return body.length < _parseAwayAt ? parseDetails(body) : await Isolate.run(() => parseDetails(body));
    } on TmdbFailure {
      rethrow;
    } catch (_) {
      throw const TmdbFailure('TMDB sent a reply Vesper could not read.');
    }
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
