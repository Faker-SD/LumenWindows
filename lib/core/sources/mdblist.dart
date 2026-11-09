import 'dart:convert';

import 'package:http/http.dart' as http;

const _host = 'api.mdblist.com';
const _wait = Duration(seconds: 12);

/// A failed request. Its text never quotes the key.
class MdbListFailure implements Exception {
  const MdbListFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One rating from one site, as MDBList gathers them: the site's own value
/// (6.8 on IMDb, 3.3 on Letterboxd) and the same out of 100.
typedef Rating = ({String source, double? value, int? score});

/// The sites shown, in this order, with the short names written beside them.
const ratingNames = {'imdb': 'IMDb', 'tmdb': 'TMDB', 'tomatoes': 'Rotten Tomatoes', 'popcorn': 'Audience', 'metacritic': 'Metacritic', 'letterboxd': 'Letterboxd', 'trakt': 'Trakt', 'mal': 'MAL'};

/// MDBList, with the owner's own key: ratings from several sites for one
/// IMDb id. The free key allows 1,000 requests a day.
class MdbListClient {
  MdbListClient(this.key, {http.Client? client}) : _http = client ?? http.Client();
  final String key;
  final http.Client _http;

  Future<Object?> _get(String path) async {
    final http.Response res;
    try {
      res = await _http.get(Uri.https(_host, path, {'apikey': key})).timeout(_wait);
    } on Object {
      throw const MdbListFailure('MDBList did not answer.');
    }
    if (res.statusCode == 401 || res.statusCode == 403) throw const MdbListFailure('MDBList refused the key.');
    if (res.statusCode == 429) throw const MdbListFailure('The key has used its requests for today.');
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw MdbListFailure('MDBList answered ${res.statusCode}.');
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw const MdbListFailure('MDBList sent something that is not JSON.');
    }
  }

  /// Checks the key, and gives the account's name when it has one.
  Future<String> checkKey() async {
    final j = await _get('/user');
    if (j is! Map) throw const MdbListFailure('MDBList refused the key.');
    return '${j['username'] ?? j['name'] ?? ''}';
  }

  /// The ratings for a film or series by its IMDb id, best known sites first.
  Future<List<Rating>> ratings(String imdb, {required bool show}) async {
    final j = await _get('/imdb/${show ? 'show' : 'movie'}/$imdb');
    final list = j is Map && j['ratings'] is List ? j['ratings'] as List : const [];
    final out = <Rating>[];
    for (final r in list) {
      if (r is! Map || r['source'] is! String) continue;
      final value = (r['value'] as num?)?.toDouble();
      final score = (r['score'] as num?)?.toInt();
      if (value == null && score == null) continue;
      out.add((source: r['source'] as String, value: value, score: score));
    }
    final order = ratingNames.keys.toList();
    out.removeWhere((r) => !order.contains(r.source));
    out.sort((a, b) => order.indexOf(a.source).compareTo(order.indexOf(b.source)));
    return out;
  }
}

/// How a rating reads: 6.8 for IMDb, 74% for Rotten Tomatoes, 68 for TMDB.
String ratingText(Rating r) => switch (r.source) {
  'imdb' || 'letterboxd' || 'mal' => r.value == null ? '${r.score}' : (r.value! % 1 == 0 ? r.value!.toStringAsFixed(1) : '${r.value}'),
  'tomatoes' || 'popcorn' => '${r.score ?? r.value?.round()}%',
  _ => '${r.score ?? r.value?.round()}',
};
