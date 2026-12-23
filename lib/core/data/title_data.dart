import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:sqlite3/sqlite3.dart';

import '../db.dart';
import '../library.dart';
import '../sources/normalize.dart';
import '../sources/tmdb.dart';
import '../store.dart';
import 'channel_data.dart';
import 'play_data.dart' show finishedAt;
import 'version_data.dart';

/// Keystore entry for the owner's TMDB key. Never in SQLite, logs or backups.
const tmdbKeyName = 'tmdb-key';

const titleInfoDays = 30;

const mediaSorts = {'added': 'Recently added', 'title': 'Title', 'year': 'Year', 'rating': 'Rating'};

const _sortSql = {
  'added': 'i.added_at DESC NULLS LAST, i.title COLLATE NOCASE',
  'title': 'i.title COLLATE NOCASE',
  'year': 'i.year DESC NULLS LAST, i.title COLLATE NOCASE',
  // Providers send 0 for "no rating", which should not sit above a real score of 3.
  'rating': 'NULLIF(i.rating, 0) DESC NULLS LAST, i.title COLLATE NOCASE',
};

// Which copy stands for a title under each sort. See `firstCopy`.
const _firstBy = {'added': 'added_at', 'title': '', 'year': 'year', 'rating': 'rating'};

final _visibleMedia = mediaShownAs('i');

// Under this, sorting the category beats walking a sorted index past everything else.
const _smallCategory = 5000;
const _countAwayFrom = 30000;

/// What the Movies and Series headers show.
class ShelfCounts {
  const ShelfCounts(this.total, this.groups);
  final int total;
  final List<Row0> groups;

  int of(int? category) => category == null ? total : (groups.where((g) => g['id'] == category).firstOrNull?['n'] as int?) ?? 0;
}

String _totalSql(String kind, {bool inCategory = false}) => "SELECT count(DISTINCT $oneTitle) n FROM item i WHERE i.kind = '$kind' AND $_visibleMedia ${inCategory ? 'AND i.category_id = ?' : ''}";

ShelfCounts _countShelf(Database db, String kind) => ShelfCounts(q(db, _totalSql(kind)).first['n'] as int, categoriesIn(db, kind));

Future<ShelfCounts> _countAway(String path, String kind) => Isolate.run(() {
  final db = openReader(path);
  try {
    return _countShelf(db, kind);
  } finally {
    db.close();
  }
});

class _Counted {
  _Counted(this.stamp, this.counts);
  final String stamp;
  final ShelfCounts counts;
}

class _CountBook {
  final kept = <String, _Counted>{};
  final running = <String>{};
}

final _countBooks = Expando<_CountBook>();

/// Details fetched for a title. A row with no [tmdbId] means TMDB had no match,
/// which is remembered so the page does not ask on every visit.
class TitleInfo {
  const TitleInfo({this.tmdbId, this.overview, this.rating, this.cast = const [], this.trailer, this.backdrop, this.similar = const [], required this.fetchedAt});
  final int? tmdbId;
  final String? overview;
  final double? rating;
  final List<String> cast;
  final String? trailer;
  final String? backdrop;
  final List<String> similar;
  final int fetchedAt;

  bool get stale => nowS() - fetchedAt > titleInfoDays * 86400;

  /// The YouTube link, if there is a trailer.
  String? get trailerUrl => trailerLink(trailer);
}

List<String> _names(Object? json) {
  if (json is! String) return const [];
  final list = jsonDecode(json);
  return list is List ? list.whereType<String>().toList() : const [];
}

/// How far through a title the viewer got. Finishing a title deletes its resume
/// row and stamps `watched`, so [done] carries that across.
class Progress {
  const Progress(this.posMs, this.lenMs, {this.done = false});
  final int posMs;
  final int lenMs;
  final bool done;

  static const startedMs = 10000;

  bool get known => lenMs > 0;
  bool get finished => done || (known && posMs >= lenMs * finishedAt);
  bool get started => posMs >= startedMs && !finished;
  int get secondsLeft => known ? ((lenMs - posMs) / 1000).ceil().clamp(0, 1 << 31) : 0;
  double get fraction => known ? (posMs / lenMs).clamp(0.0, 1.0) : 0;
}

Progress? progressFrom(Row0 r) {
  final done = r['done'] == 1;
  if (r['pos_ms'] == null && !done) return null;
  return Progress((r['pos_ms'] as int?) ?? 0, (r['len_ms'] as int?) ?? 0, done: done);
}

enum NextKind { first, resume, next, again }

class NextUp {
  const NextUp(this.kind, this.episode, this.progress);
  final NextKind kind;
  final Row0 episode;
  final Progress? progress;
}

/// Picks the episode for the main button. Takes rows from `episodeRows`, in
/// order. The episode opened last decides: unfinished resumes it, finished
/// moves on, and the end of the show offers to start again.
NextUp? pickNextUp(List<Row0> episodes) {
  if (episodes.isEmpty) return null;
  var latest = -1;
  for (var i = 0; i < episodes.length; i++) {
    final at = episodes[i]['at'] as int?;
    if (at != null && (latest < 0 || at >= (episodes[latest]['at'] as int))) latest = i;
  }
  if (latest < 0) return NextUp(NextKind.first, episodes.first, null);
  final last = progressFrom(episodes[latest]);
  if (last != null && !last.finished) return NextUp(NextKind.resume, episodes[latest], last);
  if (latest + 1 < episodes.length) return NextUp(NextKind.next, episodes[latest + 1], null);
  return NextUp(NextKind.again, episodes.first, null);
}

// Everything a channel search could show. One word of three letters or more
// also matches inside a name, so `fox` finds `20thCenturyFox`, after the rest.
(String, List<Object?>)? _channelHits(String text) {
  final terms = searchTerms(text);
  if (terms.isEmpty) return null;
  final words = norm(text).split(' ');
  final inside = words.length == 1 && words.single.length >= 3;
  return (
    // Only channels have a feed, and its index reads this without touching a row.
    "WITH best(id) AS (SELECT ref FROM find WHERE find MATCH ? AND kind = 'live'${inside ? ' UNION SELECT id FROM item WHERE source_id IN (SELECT id FROM source) AND feed IS NOT NULL AND feed LIKE ?' : ''}) ",
    [terms, if (inside) '%${words.single}%'],
  );
}

/// The ids of channels matching [text]. Starred ones lead, then watched ones,
/// then names that say it outright. Event feeds that only mention it come
/// last. On any connection, so a search can run away from the UI isolate.
List<String> searchChannelIdsOn(Database db, String text, {int limit = 12, int? group}) {
  final hits = _channelHits(text);
  if (hits == null) return const [];
  final said = norm(text);
  return [
    for (final r in q(
      db,
      '${hits.$1}SELECT i.id FROM best b JOIN item i ON i.id = b.id LEFT JOIN star s ON s.item_id = i.id LEFT JOIN watched w ON w.item_id = i.id '
      'WHERE $liveVisible ${group == null ? '' : 'AND i.category_id = ?'} '
      "ORDER BY s.item_id IS NULL, w.item_id IS NULL, i.no_guide, CASE WHEN i.feed = ? THEN 0 WHEN i.feed LIKE ? THEN 1 WHEN ' ' || i.feed || ' ' LIKE ? THEN 2 ELSE 3 END, length(i.feed), i.id LIMIT ?",
      [...hits.$2, ?group, said, '$said %', '% $said %', limit],
    ))
      r['id'] as String,
  ];
}

/// Sorting, resume state and search for Movies, Series and title pages.
const mediaFindMost = 400;

extension TitleData on Store {
  /// Rows from before grouping get their keys away from the UI isolate. Until
  /// then each one is its own title, and if this is cut short it runs next time.
  Future<void> settleOldTitles() async {
    final path = dbPath;
    try {
      await Isolate.run(() {
        final db = openDb(path, profile: false);
        try {
          settleTitles(db);
          db.execute('DELETE FROM pref WHERE name = ?', [titlesPendingPref]);
        } finally {
          db.close();
        }
      });
      if (!closed) changed();
    } catch (_) {
      // The preference is still set.
    }
  }

  String mediaSort(String kind) {
    final s = pref('${kind}_sort');
    return mediaSorts.containsKey(s) ? s! : 'added';
  }

  /// One tile per title, paged like channels: a large catalog never loads whole.
  /// A category shows a title once if any of its copies is there.
  List<Row0> mediaPage(String kind, {int? category, String? sort, int limit = 200, int offset = 0}) {
    final by = sort ?? mediaSort(kind);
    final order = _sortSql[by] ?? _sortSql['added']!;
    final first = firstCopy(_firstBy[by] ?? 'added_at', inCategory: category != null);
    final few = category != null && sql('SELECT count(*) n FROM item WHERE kind = ? AND category_id = ?', [kind, category]).first['n'] as int < _smallCategory;
    return sql(
      "SELECT i.id, i.title, $tileColumns, i.rating, i.title_key FROM item i ${few ? 'INDEXED BY item_shelf' : ''} WHERE i.kind = ? AND $_visibleMedia ${category == null ? '' : 'AND i.category_id = ?'} AND $first ORDER BY $order LIMIT ? OFFSET ?",
      [kind, ?category, limit, offset],
    );
  }

  /// How many titles, counting all the copies of one as one.
  int mediaTotal(String kind, {int? category}) => sql(_totalSql(kind, inCategory: category != null), [?category]).first['n'] as int;

  /// Moves when what Movies and Series show can have moved: an import, a group
  /// hidden or blocked, a Kids profile opening or keys arriving. It costs next to
  /// nothing, so a screen can ask on every rebuild and read the catalog only when
  /// this changes.
  String shelfStamp() {
    final r = sql(
      "SELECT (SELECT count(*) || '/' || coalesce(max(synced_at), 0) FROM source) AS a, (SELECT total(id * hidden) || '/' || total(id * kids_block) || '/' || total(id * adult) FROM category) AS b, "
      "(SELECT id FROM profile WHERE active = 1) || '/' || (SELECT count(*) FROM profile WHERE active = 1 AND kids = 1) AS c, (SELECT count(*) FROM pref WHERE name = '$titlesPendingPref') AS d, "
      "(SELECT value FROM pref WHERE name = '$vodLangsPref') AS e",
    ).first;
    return '${r['a']}|${r['b']}|${r['c']}|${r['d']}|${r['e']}|$stage';
  }

  /// The counts for a header, or null the first time on a large catalog, where
  /// counting runs on another isolate and listeners hear when it lands. Until
  /// then a changed catalog shows the last counts it had.
  ShelfCounts? shelfCounts(String kind, {int awayFrom = _countAwayFrom}) {
    final book = _countBooks[this] ??= _CountBook();
    final stamp = shelfStamp();
    final have = book.kept[kind];
    if (have?.stamp == stamp) return have!.counts;
    if (sql('SELECT 1 FROM item WHERE kind = ? LIMIT 1 OFFSET ?', [kind, awayFrom]).isEmpty) {
      final counts = _countShelf(db, kind);
      book.kept[kind] = _Counted(stamp, counts);
      return counts;
    }
    if (book.running.add('$kind/$stamp')) {
      _countAway(dbPath, kind).then((counts) {
        book.kept[kind] = _Counted(stamp, counts);
        if (!closed) changed();
      }).catchError((Object _) {
        // The header goes without until the catalog next moves.
      }).whenComplete(() => book.running.remove('$kind/$stamp'));
    }
    return have?.counts;
  }

  /// Every language the movies and series come in, with how many titles each, most first ("" for no mark).
  List<(String, int)> vodLanguages() => [
    for (final r in sql("SELECT COALESCE(i.lang, '') l, count(DISTINCT $oneTitle) n FROM item i WHERE i.kind IN ('movie', 'series') AND ${mediaShownAs('i', byLanguage: false)} GROUP BY l ORDER BY n DESC"))
      ('${r['l']}', r['n'] as int),
  ];

  /// The languages kept; empty for all.
  Set<String> get vodLangs {
    try {
      return {for (final x in jsonDecode(pref(vodLangsPref) ?? '[]') as List) '$x'};
    } catch (_) {
      return const {};
    }
  }

  void setVodLangs(Set<String> l) => setPref(vodLangsPref, jsonEncode(l.toList()..sort()));

  /// The place in a title, whichever of its copies was playing.
  Progress? progressOf(String id) => progressFrom(mergeProgress(const {}, resumeRow(id), watchedAt(id)));

  /// The player resumes from any saved position, so starting over clears it, in
  /// every copy.
  void clearResume(String id) {
    dropResume(id);
    changed();
  }

  /// Only episodes already on the device. `episodes()` fetches them first. A
  /// place saved in another copy of the show counts here.
  List<Row0> episodeRows(String showId) => withProgress(showId, sql('SELECT * FROM episode WHERE show_id = ? ORDER BY season, number', [showId]));

  /// The titles matching [text] on Movies or Series, shortest names first. Ids
  /// come first, so a common word never pays for artwork on every match.
  List<Row0> mediaFind(String kind, String text, {int? category, int limit = mediaFindMost}) {
    final terms = searchTerms(text);
    if (terms.isEmpty) return const [];
    final ids = [
      for (final r in sql(
        'SELECT i.id FROM find f JOIN item i ON i.id = f.ref WHERE find MATCH ? AND f.kind = ? AND $_visibleMedia ${category == null ? '' : 'AND i.category_id = ?'} GROUP BY $oneTitle ORDER BY length(i.title), i.title LIMIT ?',
        [terms, kind, ?category, limit],
      ))
        r['id'] as String,
    ];
    if (ids.isEmpty) return const [];
    final place = {for (final (n, id) in ids.indexed) id: n};
    final rows = sql('SELECT i.id, i.title, $tileColumns, i.rating, i.title_key FROM item i WHERE i.id IN (${List.filled(ids.length, '?').join(',')})', ids);
    return [...rows]..sort((a, b) => place[a['id']]!.compareTo(place[b['id']]!));
  }

  /// One kind of result, so a flood of channels cannot crowd out movies.
  List<Row0> searchKind(String text, String kind, {int limit = 12}) {
    final terms = searchTerms(text);
    if (terms.isEmpty) return const [];
    return sql(
      'SELECT i.id, i.kind, i.title, i.logo, i.year, min(f.rank) AS hit FROM find f JOIN item i ON i.id = f.ref '
      'WHERE find MATCH ? AND f.kind = ? AND $_visibleMedia GROUP BY $oneTitle ORDER BY hit LIMIT ?',
      [terms, kind, limit],
    );
  }

  /// How many titles [searchKind] could show in all.
  int searchCount(String text, String kind) {
    final terms = searchTerms(text);
    if (terms.isEmpty) return 0;
    return sql('SELECT count(DISTINCT $oneTitle) AS n FROM find f JOIN item i ON i.id = f.ref WHERE find MATCH ? AND f.kind = ? AND $_visibleMedia', [terms, kind]).first['n'] as int;
  }

  /// The groups holding matches for [text], largest first, each with its count.
  List<Row0> searchGroups(String text) {
    final hits = _channelHits(text);
    if (hits == null) return const [];
    return sql('${hits.$1}SELECT c.id, c.name, count(*) AS n FROM best b JOIN item i ON i.id = b.id LEFT JOIN category c ON c.id = i.category_id WHERE $liveVisible GROUP BY c.id ORDER BY n DESC, c.name', hits.$2);
  }

  /// Matching channels with what is on each one now. See [searchChannelIdsOn].
  /// After them, channels whose programme on now matches, as South Park finds Comedy Central.
  List<Row0> searchChannels(String text, {int limit = 12, int? group}) {
    final ids = [...searchChannelIdsOn(db, text, limit: limit, group: group)];
    final t = norm(text);
    if (ids.length < limit && t.length >= 3) {
      final now = nowS() - guideShiftS;
      final seen = {...ids};
      for (final r in sql(
        "SELECT min(i.id) AS id FROM listing l JOIN item i ON i.guide_id = l.guide_id WHERE l.start_at > ? AND l.start_at <= ? AND l.end_at > ? AND l.title LIKE ? AND $liveVisible ${group == null ? '' : 'AND i.category_id = ?'} GROUP BY l.guide_id LIMIT ?",
        [now - 43200, now, now, '%${t.replaceAll(' ', '%')}%', ?group, limit],
      )) {
        if (seen.add(r['id'] as String) && ids.length < limit) ids.add(r['id'] as String);
      }
    }
    return channelRows(ids);
  }

  /// What was fetched for a title, from whichever copy asked. Only copies the
  /// open profile may see count.
  TitleInfo? titleInfo(String id) {
    final ids = kin(id);
    final r = sql('SELECT * FROM title_info WHERE item_id IN (${ids.map((_) => '?').join(',')}) ORDER BY fetched_at DESC LIMIT 1', ids).firstOrNull;
    if (r == null) return null;
    return TitleInfo(
      tmdbId: r['tmdb_id'] as int?,
      overview: r['overview'] as String?,
      rating: (r['rating'] as num?)?.toDouble(),
      cast: _names(r['cast_names']),
      trailer: r['trailer'] as String?,
      backdrop: r['backdrop'] as String?,
      similar: _names(r['similar']),
      fetchedAt: r['fetched_at'] as int,
    );
  }

  /// A wide picture for Home, from the cache only. Home never fetches.
  String? backdropOf(String id) => titleInfo(id)?.backdrop;

  /// The saved key, or null. A keystore that cannot be read counts as no key.
  Future<String?> tmdbKey() async {
    try {
      return (await readSecret(tmdbKeyName))?.trim();
    } catch (_) {
      return null;
    }
  }

  /// Fetches details for one title, and only when its page opens. With no key
  /// or a fresh row, nothing is sent. A failed request leaves what was there,
  /// so a passing network fault is not remembered as "no match".
  Future<void> loadTitleInfo(String id, {http.Client? client, String? key}) async {
    final m = item(id);
    if (m == null || (m['kind'] != 'movie' && m['kind'] != 'series')) return;
    final have = titleInfo(id);
    if (have != null && !have.stale) return;
    final k = key?.trim() ?? await tmdbKey();
    if (k == null || k.isEmpty) return;
    final (title, year) = cleanTitle(m['title'] as String, year: m['year'] as int?);
    final tmdb = TmdbClient(k, client: client);
    try {
      final d = await tmdb.lookup(title, year, series: m['kind'] == 'series');
      if (item(id) == null) return;
      db.execute('INSERT OR REPLACE INTO title_info (item_id, tmdb_id, overview, rating, cast_names, trailer, backdrop, similar, fetched_at) VALUES (?,?,?,?,?,?,?,?,?)', [
        id, d?.id, d?.overview, d?.rating, jsonEncode(d?.cast ?? const []), d?.trailer, d?.backdrop, jsonEncode(d?.similar ?? const []), nowS(),
      ]);
      if (d != null) changed();
    } on TmdbFailure {
      // The page simply stays as it was.
    } finally {
      tmdb.close();
    }
  }

  /// Checks a key with TMDB, then keeps it in the keystore. The error text, if
  /// any, is safe to show.
  Future<String?> saveTmdbKey(String key, {http.Client? client}) async {
    final k = key.trim();
    if (k.isEmpty) return 'Paste your key first.';
    final tmdb = TmdbClient(k, client: client);
    try {
      if (!await tmdb.checkKey()) return 'TMDB did not accept this key.';
    } on TmdbFailure catch (e) {
      return e.message;
    } finally {
      tmdb.close();
    }
    await writeSecret(tmdbKeyName, k);
    changed();
    return null;
  }

  /// Also clears what was fetched, because its pictures load from TMDB and
  /// nothing should go there once the key is gone.
  Future<void> removeTmdbKey() async {
    await writeSecret(tmdbKeyName, null);
    db.execute('DELETE FROM title_info');
    changed();
  }

  /// Library titles among TMDB's suggestions, matched here by normalized title.
  /// Anything the user does not have stays out, and the filters that apply to
  /// every list apply here too.
  List<Row0> moreLikeThis(String id, TitleInfo info, {int limit = 12}) {
    final me = item(id);
    final kind = me?['kind'];
    final out = <Row0>[];
    final seen = <String>{};
    for (final name in info.similar) {
      if (out.length >= limit) break;
      final want = norm(cleanTitle(name).$1);
      if (want.isEmpty || !seen.add(want)) continue;
      final rows = sql(
        'SELECT i.id, i.title, i.logo, i.year, i.rating, i.title_key FROM find f JOIN item i ON i.id = f.ref WHERE find MATCH ? AND f.kind = ? AND i.id <> ? AND $_visibleMedia LIMIT 40',
        ['"$want"', kind, id],
      );
      final hit = rows.where((r) => norm(cleanTitle(r['title'] as String).$1) == want && (r['title_key'] == null || r['title_key'] != me?['title_key'])).firstOrNull;
      if (hit != null) out.add(hit);
    }
    return out;
  }
}
