import 'package:sqlite3/sqlite3.dart';

import 'kids.dart';
import 'sources/titles.dart';

// How copies of one film become one title. A provider lists the same film across
// qualities and languages, each its own `item`. They share `title_key`, and every
// list asks for one row per key. Nothing about the group is stored, so hiding a
// copy or opening a Kids profile applies at once, through the same filters as
// any other list.

/// The languages kept in Movies and Series, as a JSON list of codes ("en", "es"; "" for no mark), empty for all
/// (the owner, 2026-12-23: keep only the films in English, Spanish… a source marks "EN", "FR" on them).
const vodLangsPref = 'ui.vod_langs';
const _keptLangs = "(SELECT value FROM pref WHERE name = '$vodLangsPref' AND value NOT IN ('', '[]'))";

/// A movie or series row under alias [a] that the open profile may see; in the languages kept, unless
/// [byLanguage] is false (the list of languages to pick from).
String mediaShownAs(String a, {bool byLanguage = true}) =>
    '$a.hidden = 0 AND ($a.category_id IS NULL OR $a.category_id NOT IN (SELECT id FROM category WHERE hidden = 1)) AND ${kidsSafeAs(a)}'
    '${byLanguage ? " AND ($_keptLangs IS NULL OR COALESCE($a.lang, '') IN (SELECT value FROM json_each($_keptLangs)))" : ''}';

/// [a] and [b] are copies of one title. Never true for a row with no key yet.
String sameTitle(String a, String b) => '$a.kind = $b.kind AND $a.title_key = $b.title_key';

// With no statistics to go on, SQLite can read a whole shelf here instead.
const _copies = 'item p INDEXED BY item_titles';

/// True for one copy per title: the first of those shown, by [column] with the
/// highest first and empty values last. Lists sort on the same column, so a title
/// sits where its newest or best-rated copy would.
String firstCopy(String column, {bool inCategory = false}) {
  String rank(String a) => column.isEmpty ? '0' : 'COALESCE($a.$column, -1)';
  return "NOT EXISTS (SELECT 1 FROM $_copies WHERE ${sameTitle('p', 'i')}${inCategory ? ' AND p.category_id = i.category_id' : ''} AND (${rank('p')}, i.id) > (${rank('i')}, p.id) AND ${mediaShownAs('p')})";
}

/// Extra columns for a tile: art, a year from any copy, how many copies this
/// profile may see, and 1 for a 4K copy or 2 for 4K HDR among them.
final tileColumns =
    "COALESCE(NULLIF(i.logo, ''), (SELECT p.logo FROM $_copies WHERE ${sameTitle('p', 'i')} AND NULLIF(p.logo, '') IS NOT NULL AND ${mediaShownAs('p')} LIMIT 1)) AS logo, "
    "COALESCE(i.year, NULLIF(CAST(substr(i.title_key, instr(i.title_key, '|') + 1) AS INTEGER), 0)) AS year, "
    "(SELECT count(*) FROM $_copies WHERE ${sameTitle('p', 'i')} AND ${mediaShownAs('p')}) AS copies, "
    "(SELECT max(CASE WHEN p.quality = 'uhd' THEN 1 + p.hdr ELSE 0 END) FROM $_copies WHERE ${sameTitle('p', 'i')} AND ${mediaShownAs('p')}) AS top";

/// One entry per title in a `GROUP BY`. A row with no key is its own title.
const oneTitle = 'COALESCE(i.title_key, i.id)';

/// "3 versions", or null for a single copy.
String? copiesLabel(Map<String, Object?> r) {
  final n = (r['copies'] as int?) ?? 0;
  return n > 1 ? '$n versions' : null;
}

/// "4K" or "4K HDR", or null when no copy is.
String? qualityBadge(Map<String, Object?> r) => switch (r['top']) {
  1 => '4K',
  2 => '4K HDR',
  _ => null,
};

const _settleBatch = 20000;

void _batched(Database db, String sql, List<List<Object?>> rows) {
  if (rows.isEmpty) return;
  final s = db.prepare(sql);
  try {
    for (var at = 0; at < rows.length; at += _settleBatch) {
      db.execute('BEGIN');
      try {
        for (final r in rows.skip(at).take(_settleBatch)) {
          s.execute(r);
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    }
  } finally {
    s.close();
  }
}

/// Reads rows that have no key yet, which came from before grouping.
void _fillTitles(Database db) {
  final rows = db.select("SELECT i.id, i.kind, i.name, i.year, c.name AS grp FROM item i LEFT JOIN category c ON c.id = i.category_id WHERE i.kind IN ('movie', 'series') AND i.title_key IS NULL");
  final out = <List<Object?>>[];
  for (final r in rows) {
    final t = readTitle(r['name'] as String, kind: r['kind'] as String, group: r['grp'] as String?, year: r['year'] as int?);
    out.add([t.label, t.key, t.year, t.quality, t.hdr ? 1 : 0, t.lang, r['id']]);
  }
  _batched(db, 'UPDATE item SET title = ?, title_key = ?, year = ?, quality = ?, hdr = ?, lang = ? WHERE id = ?', out);
}

/// Decides where copies with no year belong, across every source. One goes with
/// the only year its name has, and stays alone when the name has two, because
/// nothing says which film it is. `Devorador 2026` goes with `Devorador (2026)`.
/// Runs off the UI isolate: a big account has hundreds of thousands of rows.
void settleTitles(Database db) {
  _fillTitles(db);
  final rows = db.select("SELECT id, kind, year, title_key FROM item WHERE kind IN ('movie', 'series') AND title_key IS NOT NULL");
  final years = <String, Set<int>>{};
  for (final r in rows) {
    final key = r['title_key'] as String;
    final y = keyYear(key);
    if (r['year'] != null && y != null) (years['${r['kind']}/${keyBase(key)}'] ??= {}).add(y);
  }
  final moves = <List<Object?>>[];
  for (final r in rows) {
    if (r['year'] != null) continue;
    final key = r['title_key'] as String;
    final base = keyBase(key);
    final kind = r['kind'];
    final known = years['$kind/$base'];
    final ended = known == null ? trailingYear(base) : null;
    final String want;
    if (known?.length == 1) {
      want = '$base|${known!.single}';
    } else if (ended != null && (years['$kind/${ended.$1}']?.contains(ended.$2) ?? false)) {
      want = '${ended.$1}|${ended.$2}';
    } else {
      want = '$base|';
    }
    if (want != key) moves.add([want, r['id']]);
  }
  _batched(db, 'UPDATE item SET title_key = ? WHERE id = ?', moves);
}
