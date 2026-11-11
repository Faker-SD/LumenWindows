import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;

import '../sources/failure.dart';
import '../sources/tmdb.dart';
import 'addon_client.dart';
import 'vesper_catalog_anime.dart';
import 'vesper_catalog_meta.dart';

/// Remembered IMDb ids for TMDB ids of one kind, `movie` or `tv`. An empty
/// string means TMDB had none.
typedef ImdbRecall = Map<int, String> Function(String media, List<int> tmdbIds);
typedef ImdbRemember = void Function(String media, Map<int, String> ids);

/// The TMDB id remembered for an IMDb id of one kind, or null.
typedef TmdbRecall = int? Function(String media, String imdb);

const _perPage = 20;
const _lastPage = 500;
const _busyAtOnce = 20;
const _second = Duration(seconds: 1);
const _perSecond = 36;
const _perSecondLater = 30;
// One details call carries at most 20 extra replies.
const _seasonsPerCall = 20;
const _seasonsFresh = Duration(days: 1);
const _searchFresh = Duration(minutes: 2);
// Cinemeta's episode list for an anime series. Someone is waiting on the page,
// so it gets a short wait, and without it the page keeps TMDB's numbers.
const _cinemetaWait = Duration(seconds: 4);
// Above this, reading Cinemeta's reply would hold up the screen.
const _bigReply = 200 * 1024;

/// The streaming services that get their own rows, with TMDB's number for each.
const catalogServices = [
  ('netflix', 'Netflix', 8),
  ('disney', 'Disney+', 337),
  ('max', 'Max', 1899),
  ('prime', 'Prime Video', 9),
  ('apple', 'Apple TV+', 350),
  ('hulu', 'Hulu', 15),
  ('paramount', 'Paramount+', 531),
  ('peacock', 'Peacock', 386),
];

// Crunchyroll has series only, so it has no row among movies.
const _crunchyroll = 283;

// TMDB's number for a service id, such as 8 for `netflix`.
int? _provider(String id) => id == 'crunchyroll' ? _crunchyroll : catalogServices.where((s) => s.$1 == id).firstOrNull?.$3;

/// The genre name Vesper Catalog reads as Japanese animation. TMDB has no such
/// genre, so it asks for Animation made in Japanese.
const catalogAnime = 'Anime';

// TMDB's Animation, the same number for films and series.
const _animation = 16;

// Languages a film in International movies may be in. TMDB can't ask for
// "not English", so this names the ones most made.
const _notEnglish = 'fr|es|ko|ja|hi|it|de|zh|cn|pt|da|sv|no|fi|nl|pl|tr|th|ta|te|ml|id|fa|ar|ru|he';

/// One list Vesper Catalog offers. [params] may hold `{region}`.
class CatalogList {
  const CatalogList(this.id, this.type, this.name, this.path, {this.params = const {}, this.genres = true, this.search = false, this.rated = false, this.query = false});
  final String id;
  final String type;
  final String name;
  final String path;
  final Map<String, String> params;

  /// It can narrow to one genre.
  final bool genres;
  final bool search;

  /// A genre-narrowed copy sorts by score, as the list does.
  final bool rated;

  /// It takes TMDB's own discover settings, `q`, and is nothing without them:
  /// collections made in Nuvio ask TMDB this way (decades, genres by language).
  final bool query;

  String get media => type == 'movie' ? 'movie' : 'tv';

  // The address and settings for one page, narrowed to any of [genres] and
  // any of [providers] when given: TMDB reads a pipe as or, a comma as and.
  // [anime] narrows to Japanese animation too, for the Genre menu's Anime.
  (String, Map<String, String>) request(String region, int page, {List<int> genres = const [], bool anime = false, List<int> providers = const []}) {
    var path = this.path;
    var params = {for (final e in this.params.entries) e.key: e.value.replaceAll('{region}', region)};
    if (genres.isNotEmpty || providers.isNotEmpty) {
      if (!path.startsWith('/discover/')) {
        path = '/discover/$media';
        params = rated ? {'sort_by': 'vote_average.desc', 'vote_count.gte': '300'} : {'sort_by': 'popularity.desc'};
      }
      if (genres.isNotEmpty) params['with_genres'] = [?params['with_genres'], genres.join('|')].join(',');
      if (anime) params['with_original_language'] = 'ja';
      if (providers.isNotEmpty) params.addAll({'with_watch_providers': providers.join('|'), 'watch_region': region});
    }
    return (path, {...params, 'page': '$page'});
  }
}

/// TMDB discover settings from a collection's query string, only the plain
/// ones TMDB reads (a key of letters, dots and underscores; a value of
/// letters, digits and , | . - :), with `{region}` filled in.
Map<String, String> discoverQuery(String q, String region) {
  final Map<String, String> got;
  try {
    got = Uri.splitQueryString(q);
  } on FormatException {
    return const {};
  }
  final key = RegExp(r'^[a-z_.]{3,40}$');
  final value = RegExp(r'^[\w.,|:{}-]{1,200}$');
  return {
    for (final e in got.entries)
      if (key.hasMatch(e.key) && value.hasMatch(e.value) && e.key != 'page' && e.key != 'api_key') e.key: e.value.replaceAll('{region}', region),
  };
}

Map<String, String> _discover(Map<String, String> more) => {'sort_by': 'popularity.desc', 'include_adult': 'false', ...more};

/// Every list, in the order Home shows them at first.
final catalogLists = <CatalogList>[
  const CatalogList('vc.trending', 'movie', 'Trending movies', '/trending/movie/week'),
  const CatalogList('vc.trending', 'series', 'Trending series', '/trending/tv/week'),
  const CatalogList('vc.popular', 'movie', 'Popular movies', '/movie/popular', search: true),
  const CatalogList('vc.popular', 'series', 'Popular series', '/tv/popular', search: true),
  const CatalogList('vc.cinemas', 'movie', 'Movies in cinemas now', '/movie/now_playing', params: {'region': '{region}'}, genres: false),
  const CatalogList('vc.soon', 'movie', 'Movies coming soon', '/movie/upcoming', params: {'region': '{region}'}, genres: false),
  const CatalogList('vc.today', 'series', 'Series airing today', '/tv/airing_today', genres: false),
  const CatalogList('vc.week', 'series', 'Series with new episodes', '/tv/on_the_air', genres: false),
  const CatalogList('vc.top', 'movie', 'Top rated movies', '/movie/top_rated', rated: true),
  const CatalogList('vc.top', 'series', 'Top rated series', '/tv/top_rated', rated: true),
  for (final (id, name, n) in catalogServices) ...[
    CatalogList('vc.$id', 'movie', '$name movies', '/discover/movie', params: _discover({'with_watch_providers': '$n', 'watch_region': '{region}'})),
    CatalogList('vc.$id', 'series', '$name series', '/discover/tv', params: _discover({'with_watch_providers': '$n', 'watch_region': '{region}'})),
  ],
  CatalogList('vc.crunchyroll', 'series', 'Crunchyroll series', '/discover/tv', params: _discover({'with_watch_providers': '$_crunchyroll', 'watch_region': '{region}'})),
  CatalogList('vc.anime', 'series', 'Anime series', '/discover/tv', params: _discover({'with_genres': '16', 'with_original_language': 'ja'})),
  CatalogList('vc.anime', 'movie', 'Anime movies', '/discover/movie', params: _discover({'with_genres': '16', 'with_original_language': 'ja'})),
  CatalogList('vc.docs', 'movie', 'Documentary movies', '/discover/movie', params: _discover({'with_genres': '99'})),
  CatalogList('vc.docs', 'series', 'Documentary series', '/discover/tv', params: _discover({'with_genres': '99'})),
  CatalogList('vc.family', 'movie', 'Family movies', '/discover/movie', params: _discover({'with_genres': '10751'})),
  CatalogList('vc.family', 'series', 'Family series', '/discover/tv', params: _discover({'with_genres': '10751'})),
  CatalogList('vc.acclaimed', 'movie', 'Critically acclaimed movies', '/discover/movie', params: _discover({'sort_by': 'vote_average.desc', 'vote_count.gte': '1000'})),
  CatalogList('vc.acclaimed', 'series', 'Critically acclaimed series', '/discover/tv', params: _discover({'sort_by': 'vote_average.desc', 'vote_count.gte': '1000'})),
  CatalogList('vc.discover', 'movie', 'TMDB discover, movies', '/discover/movie', params: _discover({}), genres: false, query: true),
  CatalogList('vc.discover', 'series', 'TMDB discover, series', '/discover/tv', params: _discover({}), genres: false, query: true),
  CatalogList('vc.world', 'movie', 'International movies', '/discover/movie', params: _discover({'with_original_language': _notEnglish})),
];

// Keeps Vesper under TMDB's limit of about 40 requests a second, so a full
// Home on a first start is never turned away, and lets 20 go at once. A request
// counts from when it is sent until a second after its answer, so however late
// it reaches TMDB, no second there sees more than the limit. What a person is
// waiting on, a title they opened or a page they scrolled to, goes ahead of
// rows filling in the background, and those leave a few places free for it.
class _Gate {
  final _clock = Stopwatch()..start();
  var _busy = 0;
  final _soon = Queue<Completer<void>>();
  final _later = Queue<Completer<void>>();
  final _ended = Queue<Duration>();
  Timer? _wake;

  Future<T> run<T>(Future<T> Function() f, {required bool soon}) async {
    final turn = Completer<void>();
    (soon ? _soon : _later).add(turn);
    _next();
    await turn.future;
    try {
      return await f();
    } finally {
      _busy--;
      _ended.add(_clock.elapsed);
      _next();
    }
  }

  void _next() {
    while (_busy < _busyAtOnce && (_soon.isNotEmpty || _later.isNotEmpty)) {
      final now = _clock.elapsed;
      while (_ended.isNotEmpty && now - _ended.first >= _second) {
        _ended.removeFirst();
      }
      final soon = _soon.isNotEmpty;
      if (_busy + _ended.length >= (soon ? _perSecond : _perSecondLater)) {
        if (_ended.isNotEmpty) {
          _wake ??= Timer(_ended.first + _second - now, () {
            _wake = null;
            _next();
          });
        }
        return;
      }
      _busy++;
      (soon ? _soon : _later).removeFirst().complete();
    }
  }
}

// Shared by every client this run, since one is made for each request.
final _gate = _Gate();
final _genreNames = <String, Future<Map<int, String>>>{};
final _seasons = <String, (DateTime, Future<Map>)>{};
final _searches = <String, (DateTime, Future<List<Map>>)>{};

/// Forgets what this run kept from TMDB, for tests and a changed key.
void forgetCatalogMemory() {
  _genreNames.clear();
  _seasons.clear();
  _searches.clear();
}

void _keepFew<T>(Map<String, T> m, int most) {
  while (m.length > most) {
    m.remove(m.keys.first);
  }
}

List<Map> _results(Object? j) => j is Map && j['results'] is List
    ? [
        for (final r in j['results'] as List)
          if (r is Map && r['id'] is int) r,
      ]
    : const [];

/// Vesper Catalog: answers the Stremio addon paths from TMDB on this device,
/// so the cache, rows, ordering and Settings treat it like any addon. Every
/// title carries its IMDb id, which stream addons look up.
class VesperCatalogClient extends AddonClient {
  VesperCatalogClient(String key, {required http.Client client, this.region = 'US', ImdbRecall? recall, ImdbRemember? remember, TmdbRecall? recallTmdb})
    : _tmdb = TmdbClient(key, client: client),
      _web = client,
      _recall = recall ?? ((_, _) => const {}),
      _recallTmdb = recallTmdb ?? ((_, _) => null),
      _remember = remember ?? ((_, _) {}),
      super(vesperCatalogLink, client: client);

  /// Where the person lives, as TMDB writes it, for services and age ratings.
  final String region;
  final TmdbClient _tmdb;
  final http.Client _web;
  final ImdbRecall _recall;
  final ImdbRemember _remember;
  final TmdbRecall _recallTmdb;

  @override
  String get configureUrl => '';

  // [soon] when a person is waiting on the answer, see _Gate.
  Future<Object?> _get(String path, Map<String, String> params, {required bool soon}) => _gate.run(() => _tmdb.getJson(path, params), soon: soon);

  /// One TMDB reply through the same gate as every list, for the rest of
  /// Movies & Shows, such as who is in an episode (`watch_cast.dart`).
  Future<Object?> tmdb(String path, {Map<String, String> params = const {}, bool soon = false}) => _get(path, params, soon: soon);

  /// TMDB's id for IMDb id [imdb] of [media], `movie` or `tv`, or null when
  /// TMDB has none. A title seen in a row already has it remembered, which
  /// saves one round trip.
  Future<int?> tmdbIdFor(String media, String imdb, {bool soon = true}) async {
    if (_recallTmdb(media, imdb) case final known?) return known;
    final found = await _get('/find/$imdb', {'external_source': 'imdb_id'}, soon: soon);
    final hits = found is Map ? found['${media}_results'] : null;
    final first = hits is List && hits.isNotEmpty && hits.first is Map ? (hits.first as Map)['id'] : null;
    if (first is! int) return null;
    _remember(media, {first: imdb});
    return first;
  }

  @override
  Future<(Object?, String)> fetchText(String path, {bool soon = false}) async {
    final json = await _answer(path, soon);
    return (json, jsonEncode(json));
  }

  Future<Object?> _answer(String path, bool soon) async {
    final parts = path.endsWith('.json') ? path.substring(0, path.length - '.json'.length).split('/') : const <String>[];
    try {
      if (path == 'manifest.json') return await _manifest();
      if (parts.length >= 3 && parts.length <= 4 && parts[0] == 'catalog') {
        return await _catalog(Uri.decodeComponent(parts[1]), Uri.decodeComponent(parts[2]), parts.length == 4 ? _extras(parts[3]) : const {}, asked: soon);
      }
      if (parts.length == 3 && parts[0] == 'meta') return await _meta(Uri.decodeComponent(parts[1]), Uri.decodeComponent(parts[2]));
    } on TmdbFailure catch (e) {
      throw AddonFailure(e.refused ? AddonProblem.refused : (e.unreachable ? AddonProblem.unreachable : AddonProblem.badReply));
    }
    throw const AddonFailure(AddonProblem.notAddon);
  }

  static Map<String, String> _extras(String s) => {
    for (final pair in s.split('&'))
      if (pair.indexOf('=') case final at when at > 0) pair.substring(0, at): Uri.decodeComponent(pair.substring(at + 1)),
  };

  // TMDB's genres for [media], by id. Asked once a run.
  Future<Map<int, String>> _genres(String media, {required bool soon}) {
    return _genreNames.putIfAbsent(media, () {
      final f = _get('/genre/$media/list', const {}, soon: soon).then(
        (j) => {
          for (final g in j is Map && j['genres'] is List ? j['genres'] as List : const [])
            if (g is Map && g['id'] is int && g['name'] is String) g['id'] as int: g['name'] as String,
        },
      );
      f.then(
        (_) {},
        onError: (Object _) {
          _genreNames.remove(media);
        },
      );
      return f;
    });
  }

  Future<Map<String, Object?>> _manifest() async {
    // Both are asked at once. A refused key fails here, so it is never added.
    final asking = [_genres('movie', soon: true), _genres('tv', soon: true)];
    final movie = await asking[0];
    final tv = await asking[1];
    List<String> names(String type) => ({...(type == 'movie' ? movie : tv).values}.toList()..sort());
    return {
      'id': 'vesper.catalog',
      'version': '1.0.0',
      'name': 'Vesper Catalog',
      'description': 'Lists, details and pictures from TMDB, built into Vesper.',
      'types': ['movie', 'series'],
      'idPrefixes': ['tt'],
      'resources': ['catalog', 'meta'],
      'catalogs': [
        // A discover list is only for collections, never a row of its own.
        for (final l in catalogLists.where((l) => !l.query))
          {
            'type': l.type,
            'id': l.id,
            'name': l.name,
            'extra': [
              if (l.search) {'name': 'search'},
              {'name': 'skip'},
              if (l.genres) {'name': 'genre', 'options': names(l.type)},
            ],
          },
      ],
      'behaviorHints': {'configurable': false},
    };
  }

  Future<Object?> _catalog(String type, String id, Map<String, String> extra, {bool asked = false}) async {
    final list = catalogLists.where((l) => l.type == type && l.id == id).firstOrNull;
    if (list == null) throw const AddonFailure(AddonProblem.notAddon);
    // A title with no IMDb id is left out, so a page can hold fewer than 20.
    // Rounding up still finds the next page after a few such gaps.
    final skip = int.tryParse(extra['skip'] ?? '') ?? 0;
    final page = (skip + _perPage - 1) ~/ _perPage + 1;
    if (page > _lastPage) return {'metas': const []};
    final words = extra['search']?.trim() ?? '';
    // Home's first pages fill in the background. A further page, a genre or a
    // search is someone scrolling, picking or typing, so it goes first, as
    // does anything a page [asked] for while someone looks at it.
    final soon = asked || skip > 0 || words.isNotEmpty || extra['genre'] != null || extra['service'] != null;
    final genres = _genres(list.media, soon: soon).then((g) => g, onError: (Object _) => const <int, String>{});
    final List<Map> found;
    if (words.isNotEmpty) {
      found = [
        for (final r in await _search(words, page))
          if (r['media_type'] == list.media) r,
      ];
    } else {
      // The filter menus may ask for several genres, or several services, at
      // once, joined by `|`, any of which may match.
      final picked = [
        for (final n in (extra['genre'] ?? '').split('|'))
          if (n.isNotEmpty) n,
      ];
      final anime = picked.length == 1 && picked.single == catalogAnime;
      var ids = <int>[];
      if (anime) {
        ids = [_animation];
      } else if (picked.isNotEmpty) {
        final known = {for (final e in (await genres).entries) e.value: e.key};
        ids = {for (final n in picked) ?known[n]}.toList();
        if (ids.isEmpty) return {'metas': const []};
      }
      final providers = {for (final s in (extra['service'] ?? '').split('|')) ?_provider(s)}.toList();
      final (path, params) = list.request(region, page, genres: ids, anime: anime, providers: providers);
      found = _results(await _get(path, list.query ? {...params, ...discoverQuery(extra['q'] ?? '', region)} : params, soon: soon));
    }
    final ids = await _imdbIds(list.media, [for (final r in found) r['id'] as int], soon: soon);
    final names = await genres;
    return {
      'metas': [
        for (final r in found)
          if (ids[r['id']] case final imdb? when imdb.isNotEmpty) catalogItem(r, type, imdb, names),
      ],
    };
  }

  // One search serves both the movie and the series row.
  Future<List<Map>> _search(String words, int page) {
    final key = '${words.toLowerCase()}|$page';
    final kept = _searches[key];
    if (kept != null && DateTime.now().difference(kept.$1) < _searchFresh) return kept.$2;
    final f = _get('/search/multi', {'query': words, 'include_adult': 'false', 'page': '$page'}, soon: true).then(_results);
    _searches[key] = (DateTime.now(), f);
    f.then(
      (_) {},
      onError: (Object _) {
        _searches.remove(key);
      },
    );
    _keepFew(_searches, 40);
    return f;
  }

  // IMDb ids for [tmdbIds]: remembered ones at once, the rest asked in parallel
  // and remembered, so a page costs these calls only once.
  Future<Map<int, String>> _imdbIds(String media, List<int> tmdbIds, {required bool soon}) async {
    final known = _recall(media, tmdbIds);
    final asked = <int, String>{};
    await Future.wait([
      for (final id in {...tmdbIds})
        if (!known.containsKey(id))
          _get('/$media/$id/external_ids', const {}, soon: soon).then((j) {
            final imdb = j is Map ? j['imdb_id'] : null;
            asked[id] = imdb is String && imdbIdPattern.hasMatch(imdb) ? imdb : '';
          }, onError: (Object _) {}),
    ]);
    if (asked.isNotEmpty) _remember(media, asked);
    return {...known, ...asked};
  }

  Future<Object?> _meta(String type, String rawId) async {
    final imdb = rawId.split(':').first;
    if (!imdbIdPattern.hasMatch(imdb) || (type != 'movie' && type != 'series')) return {'meta': null};
    final media = type == 'movie' ? 'movie' : 'tv';
    final tmdbId = await tmdbIdFor(media, imdb);
    if (tmdbId == null) return {'meta': null};
    final d = await _get('/$media/$tmdbId', {
      'append_to_response': media == 'movie' ? 'credits,images,videos,release_dates' : 'content_ratings,external_ids,aggregate_credits,images,videos',
      'include_image_language': 'en,null',
    }, soon: true);
    if (d is! Map) throw const TmdbFailure('TMDB sent a reply Vesper could not read.');
    if (media == 'movie') return {'meta': movieMeta(imdb, d, region)};
    final numbers = [
      for (final s in d['seasons'] is List ? d['seasons'] as List : const [])
        if (s is Map && s['season_number'] is int) s['season_number'] as int,
    ];
    // Cinemeta's episodes are asked alongside the seasons: for anime its
    // numbering, for any other show the episodes TMDB folds into one.
    final anime = tmdbIsAnime(d);
    final imdbList = _cinemeta(imdb, wait: anime ? _cinemetaWait : const Duration(milliseconds: 2500));
    final seasons = await _seasonsOf(tmdbId, numbers);
    final cin = await imdbList;
    return {'meta': seriesMeta(imdb, d, seasons, region, cinemeta: anime ? cin : null, imdbOrder: anime ? null : cin)};
  }

  // Cinemeta's details for series [imdb], or null on any failure. Only the
  // IMDb id goes with it. Not through the gate, which is TMDB's limit.
  Future<Object?> _cinemeta(String imdb, {Duration wait = _cinemetaWait}) async {
    try {
      final res = await _web.get(Uri.parse(cinemetaSeriesUrl(imdb))).timeout(wait);
      if (res.statusCode != 200) return null;
      final body = res.body;
      return body.length > _bigReply ? await Isolate.run(() => jsonDecode(body)) : jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  // Every season's episodes, in [numbers]' order, each kept a day. Seasons not
  // kept come 20 to a call, appended to the series' details, rather than one
  // call each. A season a reply leaves out is asked on its own.
  Future<List<Map>> _seasonsOf(int show, List<int> numbers) {
    final now = DateTime.now();
    final asking = <int, Future<Map>>{};
    final missing = <int>[];
    for (final n in {...numbers}) {
      final kept = _seasons['$show:$n'];
      if (kept != null && now.difference(kept.$1) < _seasonsFresh) {
        asking[n] = kept.$2;
      } else {
        missing.add(n);
      }
    }
    for (var i = 0; i < missing.length; i += _seasonsPerCall) {
      final group = missing.sublist(i, (i + _seasonsPerCall).clamp(0, missing.length));
      final reply = _get('/tv/$show', {
        'append_to_response': [for (final n in group) 'season/$n'].join(','),
      }, soon: true);
      for (final n in group) {
        asking[n] = _keepSeason(
          show,
          n,
          reply.then((j) {
            final s = j is Map ? j['season/$n'] : null;
            return s is Map ? s : _get('/tv/$show/season/$n', const {}, soon: true).then((j) => j is Map ? j : const {});
          }),
        );
      }
    }
    return Future.wait([for (final n in numbers) asking[n]!]);
  }

  Future<Map> _keepSeason(int show, int number, Future<Map> f) {
    final key = '$show:$number';
    _seasons[key] = (DateTime.now(), f);
    f.then(
      (_) {},
      onError: (Object _) {
        _seasons.remove(key);
      },
    );
    _keepFew(_seasons, 300);
    return f;
  }
}
