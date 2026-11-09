import 'dart:async';

import '../log.dart';
import '../sources/tmdb.dart' show TmdbFailure;
import '../sources/tmdb_more.dart';
import '../sources/trakt.dart';
import '../store.dart';
import 'title_data.dart';
import 'tracking_data.dart';

/// One Trakt comment on a title.
typedef TitleComment = ({String user, String text, bool spoiler, int likes, DateTime? at});

// Asked once a session each, so pages opened again come at once.
final _extras = <String, Future<({int? tmdb, TmdbExtras? extras})>>{};
final _parts = <int, Future<List<TmdbTitle>>>{};
final _ratings = <String, Future<Map<int, double>>>{};
final _people = <String, Future<TmdbPerson?>>{};
final _imdb = <String, Future<String?>>{};
final _genres = <bool, Future<Map<int, String>>>{};
final _comments = <String, Future<List<TitleComment>>>{};
final _logos = <int, Future<String?>>{};

// The streaming services' networks on TMDB, for their logos on Platform Streaming.
const _networks = {'netflix': 213, 'max': 3186, 'hbo': 3186, 'prime': 1024, 'amazon': 1024, 'apple': 2552, 'disney': 2739, 'hulu': 453, 'paramount': 4330, 'peacock': 3353, 'crunchyroll': 1112, 'starz': 318, 'showtime': 67};

Future<T> _keep<K, T>(Map<K, Future<T>> cache, K key, Future<T> Function() ask, T empty) => cache[key] ??= ask().catchError((Object e) {
  vlog.now('tmdb', 'More for a title failed: $e');
  unawaited(Future<void>.delayed(Duration.zero, () => cache.remove(key)));
  return empty;
});

/// The parts of a title's page that come from TMDB (with the owner's key from
/// Settings, Movie details) and from Trakt (with the owner's Trakt app), and
/// the Discover and person pages. Nothing is asked without the key or app.
extension TitleMoreData on Store {
  Future<TmdbMore?> _tmdb() async {
    final k = await tmdbKey();
    return k == null || k.isEmpty ? null : TmdbMore(k);
  }

  /// A streaming service's logo from TMDB, by the word that names it, such as netflix.
  Future<String?> platformLogo(String platform) {
    final id = _networks[platform.toLowerCase()];
    if (id == null) return Future.value();
    return _keep(_logos, id, () async => await (await _tmdb())?.networkLogo(id), null);
  }

  /// Whether a TMDB key is saved, for pages that need one.
  Future<bool> hasTmdb() async => (await _tmdb()) != null;

  Future<({int? tmdb, TmdbExtras? extras})> titleExtras(String imdb, {required bool series}) => _keep(_extras, '$series$imdb', () async {
    final t = await _tmdb();
    if (t == null || !imdb.startsWith('tt')) return (tmdb: null, extras: null);
    final id = await t.findImdb(imdb, series: series);
    return (tmdb: id, extras: id == null ? null : await t.extras(id, series: series));
  }, (tmdb: null, extras: null));

  Future<List<TmdbTitle>> collectionParts(int id) => _keep(_parts, id, () async => await (await _tmdb())?.collection(id) ?? const <TmdbTitle>[], const <TmdbTitle>[]);

  Future<Map<int, double>> episodeStars(int tmdb, int season) => _keep(_ratings, '$tmdb:$season', () async => await (await _tmdb())?.seasonRatings(tmdb, season) ?? const <int, double>{}, const <int, double>{});

  Future<TmdbPerson?> personNamed(String name) => _keep(_people, name, () async => await (await _tmdb())?.personNamed(name), null);

  /// The IMDb id to open a TMDB title by.
  Future<String?> imdbOfTmdb(TmdbTitle t) => _keep(_imdb, '${t.series}${t.id}', () async => await (await _tmdb())?.imdbOf(t.id, series: t.series), null);

  Future<Map<int, String>> tmdbGenres({required bool series}) => _keep(_genres, series, () async => await (await _tmdb())?.genres(series: series) ?? const <int, String>{}, const <int, String>{});

  Future<List<TmdbTitle>> tmdbSearch({required bool series, required String query, int page = 1}) async {
    final t = await _tmdb();
    if (t == null) return const [];
    try {
      return await t.search(series: series, query: query, page: page);
    } on TmdbFailure catch (e) {
      vlog.now('tmdb', 'Search failed: $e');
      return const [];
    }
  }

  Future<List<TmdbTitle>> tmdbDiscover({required bool series, int? genre, int? year, required String sort, int page = 1}) async {
    final t = await _tmdb();
    if (t == null) return const [];
    try {
      return await t.discover(series: series, genre: genre, year: year, sort: sort, page: page);
    } on TmdbFailure catch (e) {
      vlog.now('tmdb', 'Discover failed: $e');
      return const [];
    }
  }

  /// The most liked Trakt comments on a film or series, with the owner's
  /// Trakt app (no sign-in needed). Empty without one.
  Future<List<TitleComment>> titleComments(String imdb, {required bool series}) => _keep(_comments, '$series$imdb', () async {
    final app = await traktApp();
    if (app == null || !imdb.startsWith('tt')) return const <TitleComment>[];
    final j = await TraktClient(app).get('/${series ? 'shows' : 'movies'}/$imdb/comments/likes?limit=12');
    return [
      for (final c in j is List ? j : const [])
        if (c is Map && c['comment'] is String)
          (
            user: '${c['user'] is Map ? (c['user'] as Map)['username'] ?? 'Someone' : 'Someone'}',
            text: (c['comment'] as String).trim(),
            spoiler: c['spoiler'] == true,
            likes: (c['likes'] as num?)?.toInt() ?? 0,
            at: DateTime.tryParse('${c['created_at']}'),
          ),
    ];
  }, const <TitleComment>[]);
}
