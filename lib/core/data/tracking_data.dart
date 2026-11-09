import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../log.dart';
import '../sources/mdblist.dart';
import '../sources/trakt.dart';
import '../store.dart';
import 'addon_watch.dart';

/// Keystore entries: the owner's Trakt app, the Trakt sign-in, and the
/// MDBList key. None of them ever goes in SQLite, logs or backups.
const traktAppKeyName = 'trakt-app';
const traktTokenKeyName = 'trakt-token';
const mdbListKeyName = 'mdblist-key';

// Not secret: who is signed in, and when Trakt was last read.
const _userPref = 'trakt.user';
const _syncedPref = 'trakt.synced';

// Trakt is read again when Movies or Series opens, at most this often.
const _syncEvery = Duration(minutes: 10);

// Ratings change slowly; kept a week each, and at most this many asks a day
// so the free key (1,000 a day) is never used up.
const _ratingsKeepS = 7 * 86400;
const _ratingsPerDay = 900;

Map<String, ({int at, List<Rating> list})>? _ratings;
final _ratingsGoing = <String, Future<List<Rating>>>{};
var _ratingsAsked = (day: '', count: 0);
Future<void>? _syncing;

extension TrackingData on Store {
  // ── Trakt ──────────────────────────────────────────────────────────────

  Future<TraktApp?> traktApp() async {
    try {
      final j = jsonDecode(await readSecret(traktAppKeyName) ?? '');
      return j is Map && j['id'] is String && j['secret'] is String ? (id: j['id'] as String, secret: j['secret'] as String) : null;
    } on Object {
      return null;
    }
  }

  /// Checks the app's client id with Trakt and keeps both parts. Null when it worked.
  Future<String?> saveTraktApp(String id, String secret) async {
    final app = (id: id.trim(), secret: secret.trim());
    if (app.id.length < 20 || app.secret.length < 20) return 'Paste the whole Client ID and Client Secret from your Trakt app.';
    try {
      await TraktClient(app).checkApp();
    } on TraktFailure catch (e) {
      return '$e';
    }
    await writeSecret(traktAppKeyName, jsonEncode({'id': app.id, 'secret': app.secret}));
    changed();
    return null;
  }

  Future<void> removeTraktApp() async {
    await traktUnlink();
    await writeSecret(traktAppKeyName, null);
    changed();
  }

  /// The Trakt account Vesper is linked to, or null.
  String? get traktUser => pref(_userPref)?.isEmpty ?? true ? null : pref(_userPref);
  bool get traktLinked => traktUser != null;

  Future<TraktCode> traktStartLink() async {
    final app = await traktApp();
    if (app == null) throw const TraktFailure('Add your Trakt app first.');
    return TraktClient(app).deviceCode();
  }

  /// Waits for the code to be typed at Trakt, asking at the pace Trakt set,
  /// until it runs out or [stop] says to give up. Null when linked.
  Future<String?> traktFinishLink(TraktCode code, {required bool Function() stop}) async {
    final app = await traktApp();
    if (app == null) return 'Add your Trakt app first.';
    final client = TraktClient(app);
    final until = DateTime.now().add(Duration(seconds: code.expiresIn));
    var every = Duration(seconds: code.interval.clamp(1, 30));
    while (DateTime.now().isBefore(until)) {
      await Future<void>.delayed(every);
      if (stop()) return 'Stopped.';
      try {
        final t = await client.pollDevice(code.device);
        if (t == null) continue;
        await _keepTokens(t);
        final me = await TraktClient(app, token: t.access).get('/users/settings');
        final user = me is Map && me['user'] is Map ? '${(me['user'] as Map)['username'] ?? 'Trakt'}' : 'Trakt';
        setPref(_userPref, user);
        vlog.info('trakt', 'Linked');
        unawaited(traktSync(force: true));
        return null;
      } on TraktFailure catch (e) {
        if (e.status == 429) {
          every += const Duration(seconds: 1);
          continue;
        }
        return '$e';
      }
    }
    return 'The code ran out. Start again.';
  }

  Future<void> _keepTokens(TraktTokens t) => writeSecret(traktTokenKeyName, jsonEncode({'a': t.access, 'r': t.refresh, 'e': t.expires}));

  Future<void> traktUnlink() async {
    final app = await traktApp();
    final t = await _tokens();
    if (app != null && t != null) await TraktClient(app).revoke(t.access);
    await writeSecret(traktTokenKeyName, null);
    setPref(_userPref, '');
  }

  Future<TraktTokens?> _tokens() async {
    try {
      final j = jsonDecode(await readSecret(traktTokenKeyName) ?? '');
      return j is Map && j['a'] is String ? (access: j['a'] as String, refresh: '${j['r'] ?? ''}', expires: (j['e'] as num?)?.toInt() ?? 0) : null;
    } on Object {
      return null;
    }
  }

  /// A client signed in as the owner, with the sign-in renewed when it is near its end.
  Future<TraktClient?> _trakt() async {
    if (!traktLinked) return null;
    final app = await traktApp();
    var t = await _tokens();
    if (app == null || t == null) return null;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (t.expires - now < 86400 && t.refresh.isNotEmpty) {
      try {
        t = await TraktClient(app).refresh(t.refresh);
        await _keepTokens(t);
      } on TraktFailure catch (e) {
        vlog.info('trakt', 'Could not renew the sign-in: $e');
        if (e.status == 401) setPref(_userPref, '');
        return null;
      }
    }
    return TraktClient(app, token: t.access);
  }

  // Sends one change to Trakt, after the local change is already made. A
  // failure is only logged: the next read from Trakt settles the difference.
  void _tell(String path, Object body) {
    unawaited(() async {
      try {
        await (await _trakt())?.post(path, body);
      } on TraktFailure catch (e) {
        vlog.now('trakt', 'Trakt did not take a change: $e');
      }
    }());
  }

  /// A film or series added to or taken off My List goes to the Trakt watchlist too.
  void traktWatchlist(String imdb, String kind, bool on) {
    if (!traktLinked || !imdb.startsWith('tt')) return;
    _tell(on ? '/sync/watchlist' : '/sync/watchlist/remove', traktItem(imdb, show: kind == 'series'));
  }

  /// A film, or an episode by its video id (tt…:season:episode), marked seen or not.
  void traktHistory(String id, bool seen) {
    if (!traktLinked || !id.startsWith('tt')) return;
    final parts = id.split(':');
    final at = seen ? DateTime.now().toUtc().toIso8601String() : null;
    final body = parts.length == 3 ? traktItem(parts[0], season: int.tryParse(parts[1]), episode: int.tryParse(parts[2]), watchedAt: at) : traktItem(id, watchedAt: at);
    _tell(seen ? '/sync/history' : '/sync/history/remove', body);
  }

  /// Tells Trakt what is playing: start, pause or stop, with how far in.
  /// Stopping past 80% marks it watched on Trakt.
  void traktScrobble(String action, String imdb, double percent, {int? season, int? episode}) {
    if (!traktLinked || !imdb.startsWith('tt')) return;
    final body = <String, Object?>{
      if (season == null) 'movie': {'ids': {'imdb': imdb}} else 'show': {'ids': {'imdb': imdb}},
      if (season != null) 'episode': {'season': season, 'number': episode},
      'progress': double.parse(percent.clamp(0, 100).toStringAsFixed(2)),
    };
    _tell('/scrobble/$action', body);
  }

  /// Reads My List, seen titles and unfinished ones from Trakt. Only when
  /// linked, and at most every ten minutes unless [force].
  Future<void> traktSync({bool force = false}) {
    if (!traktLinked) return Future.value();
    final last = int.tryParse(pref(_syncedPref) ?? '') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (!force && now - last < _syncEvery.inSeconds) return Future.value();
    return _syncing ??= _syncNow().whenComplete(() => _syncing = null);
  }

  Future<void> _syncNow() async {
    final c = await _trakt();
    if (c == null) return;
    try {
      final results = await Future.wait([
        c.get('/sync/watchlist/movies'),
        c.get('/sync/watchlist/shows'),
        c.get('/sync/watched/movies'),
        c.get('/sync/watched/shows'),
        c.get('/sync/playback'),
      ]);
      List<Object?> list(Object? j) => j is List ? j : const [];
      String? imdb(Object? x) => x is Map && x['ids'] is Map && (x['ids'] as Map)['imdb'] is String ? (x['ids'] as Map)['imdb'] as String : null;

      final watchlist = <Listed>[];
      for (final (i, kind, key) in [(0, 'movie', 'movie'), (1, 'series', 'show')]) {
        for (final r in list(results[i])) {
          final it = r is Map ? r[key] : null;
          final id = imdb(it);
          if (id != null) watchlist.add((id: id, type: kind, name: '${(it as Map)['title'] ?? ''}', poster: null));
        }
      }
      final seen = <String>{};
      for (final r in list(results[2])) {
        final id = imdb(r is Map ? r['movie'] : null);
        if (id != null) seen.add(id);
      }
      for (final r in list(results[3])) {
        if (r is! Map) continue;
        final id = imdb(r['show']);
        if (id == null) continue;
        for (final s in list(r['seasons'])) {
          if (s is! Map) continue;
          for (final e in list(s['episodes'])) {
            if (e is Map) seen.add('$id:${s['number']}:${e['number']}');
          }
        }
      }
      final going = <AddonWatched>[];
      for (final r in list(results[4])) {
        if (r is! Map) continue;
        final share = ((r['progress'] as num?)?.toDouble() ?? 0) / 100;
        final at = DateTime.tryParse('${r['paused_at']}')?.millisecondsSinceEpoch ?? 0;
        if (r['type'] == 'movie') {
          final m = r['movie'];
          final id = imdb(m);
          if (id != null) going.add(AddonWatched(id: id, type: 'movie', name: '${(m as Map)['title'] ?? ''}', position: 0, duration: 0, share: share, at: at ~/ 1000));
        } else if (r['type'] == 'episode' && r['episode'] is Map) {
          final sh = r['show'];
          final id = imdb(sh);
          final e = r['episode'] as Map;
          if (id != null) {
            going.add(AddonWatched(id: id, type: 'series', name: '${(sh as Map)['title'] ?? ''}', videoId: '$id:${e['season']}:${e['number']}', season: (e['season'] as num?)?.toInt(), episode: (e['number'] as num?)?.toInt(), position: 0, duration: 0, share: share, at: at ~/ 1000));
          }
        }
      }
      mergeFromTrakt(watchlist: watchlist, seen: seen, playback: going);
      setPref(_syncedPref, '${DateTime.now().millisecondsSinceEpoch ~/ 1000}');
      vlog.info('trakt', 'Read ${watchlist.length} on the watchlist, ${seen.length} seen, ${going.length} unfinished');
    } on TraktFailure catch (e) {
      vlog.now('trakt', 'Could not read Trakt: $e');
    }
  }

  /// The owner's own Trakt lists, with how many titles each has.
  Future<List<({int id, String name, int count})>> traktLists() async {
    final c = await _trakt();
    if (c == null) return const [];
    try {
      final j = await c.get('/users/me/lists');
      return [
        for (final l in j is List ? j : const [])
          if (l is Map && l['ids'] is Map && (l['ids'] as Map)['trakt'] is int) (id: (l['ids'] as Map)['trakt'] as int, name: '${l['name'] ?? 'List'}', count: (l['item_count'] as num?)?.toInt() ?? 0),
      ];
    } on TraktFailure catch (e) {
      vlog.now('trakt', 'Could not read the lists: $e');
      return const [];
    }
  }

  /// The films and series on one of the owner's Trakt lists, by IMDb id.
  Future<List<Listed>> traktListItems(int list) async {
    final c = await _trakt();
    if (c == null) return const [];
    try {
      final j = await c.get('/users/me/lists/$list/items/movie,show');
      final out = <Listed>[];
      for (final r in j is List ? j : const []) {
        if (r is! Map) continue;
        final show = r['type'] == 'show';
        final it = r[show ? 'show' : 'movie'];
        final ids = it is Map ? it['ids'] : null;
        final imdb = ids is Map ? ids['imdb'] : null;
        if (imdb is String) out.add((id: imdb, type: show ? 'series' : 'movie', name: '${(it as Map)['title'] ?? ''}', poster: null));
      }
      return out;
    } on TraktFailure catch (e) {
      vlog.now('trakt', 'Could not read a list: $e');
      return const [];
    }
  }

  /// Puts a film or series on one of the owner's Trakt lists, or takes it off.
  Future<String?> traktListChange(int list, String imdb, String kind, bool on) async {
    final c = await _trakt();
    if (c == null) return 'Connect Trakt first, in Settings, Tracking.';
    try {
      await c.post('/users/me/lists/$list/items${on ? '' : '/remove'}', traktItem(imdb, show: kind == 'series'));
      return null;
    } on TraktFailure catch (e) {
      return '$e';
    }
  }

  // ── MDBList ────────────────────────────────────────────────────────────

  Future<String?> mdbListKey() async {
    try {
      final k = (await readSecret(mdbListKeyName))?.trim();
      return k == null || k.isEmpty ? null : k;
    } on Object {
      return null;
    }
  }

  /// Checks [key] with MDBList and keeps it. Null when it worked.
  Future<String?> saveMdbListKey(String key) async {
    final k = key.trim();
    if (k.length < 10) return 'Paste the whole key from mdblist.com/preferences.';
    try {
      await MdbListClient(k).checkKey();
    } on MdbListFailure catch (e) {
      return '$e';
    }
    await writeSecret(mdbListKeyName, k);
    changed();
    return null;
  }

  Future<void> removeMdbListKey() async {
    await writeSecret(mdbListKeyName, null);
    changed();
  }

  File get _ratingsFile => File(p.join(supportDir, 'ratings.json'));

  Map<String, ({int at, List<Rating> list})> _readRatings() {
    if (_ratings != null) return _ratings!;
    final out = <String, ({int at, List<Rating> list})>{};
    try {
      final j = jsonDecode(_ratingsFile.readAsStringSync());
      if (j is Map) {
        j.forEach((k, v) {
          if (v is! Map) return;
          final list = [
            for (final r in v['r'] is List ? v['r'] as List : const [])
              if (r is Map && r['s'] is String) (source: r['s'] as String, value: (r['v'] as num?)?.toDouble(), score: (r['c'] as num?)?.toInt()),
          ];
          out['$k'] = (at: (v['at'] as num?)?.toInt() ?? 0, list: list);
        });
      }
    } on Object {
      // None kept yet.
    }
    return _ratings = out;
  }

  void _writeRatings() {
    try {
      _ratingsFile.writeAsStringSync(jsonEncode({
        for (final e in (_ratings ?? const {}).entries)
          e.key: {
            'at': e.value.at,
            'r': [for (final r in e.value.list) {'s': r.source, 'v': r.value, 'c': r.score}],
          },
      }));
    } on Object {
      // A full disk only means asking again.
    }
  }

  /// Ratings from several sites for an IMDb id, when an MDBList key is saved.
  /// Kept a week; empty without a key, for other ids, or past the day's asks.
  Future<List<Rating>> mdbRatings(String imdb, {required bool show}) {
    if (!imdb.startsWith('tt')) return Future.value(const []);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final kept = _readRatings()[imdb];
    if (kept != null && now - kept.at < _ratingsKeepS) return Future.value(kept.list);
    return _ratingsGoing[imdb] ??= () async {
      try {
        final key = await mdbListKey();
        if (key == null) return kept?.list ?? const <Rating>[];
        final day = DateTime.now().toIso8601String().substring(0, 10);
        if (_ratingsAsked.day != day) _ratingsAsked = (day: day, count: 0);
        if (_ratingsAsked.count >= _ratingsPerDay) return kept?.list ?? const <Rating>[];
        _ratingsAsked = (day: day, count: _ratingsAsked.count + 1);
        final list = await MdbListClient(key).ratings(imdb, show: show);
        _readRatings()[imdb] = (at: now, list: list);
        _writeRatings();
        return list;
      } on MdbListFailure catch (e) {
        vlog.now('mdblist', 'No ratings: $e');
        return kept?.list ?? const <Rating>[];
      } finally {
        unawaited(Future<void>.delayed(Duration.zero, () => _ratingsGoing.remove(imdb)));
      }
    }();
  }
}
