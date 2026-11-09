import 'dart:io' show Platform;

import '../db.dart';
import '../device.dart';
import '../library.dart';
import '../sources/titles.dart';
import '../store.dart';

/// "4K HDR", "1080p", or a plain note when the provider's name says nothing.
String versionName(Row0 v) {
  final q = switch (v['quality']) {
    'uhd' => '4K',
    'fhd' => '1080p',
    'hd' => '720p',
    'sd' => 'SD',
    _ => null,
  };
  final hdr = v['hdr'] == 1;
  if (q == null) return hdr ? 'HDR' : 'Quality not listed';
  return hdr ? '$q HDR' : q;
}

/// The language a version lists, or null when it lists none.
String? versionLanguage(Row0 v) => languageNames[v['lang']];

// A TV box reports the panel it drives. Anything past 1080p gets 4K, so a 1440p
// monitor counts: it shows more of a 4K copy than of a 1080p one.
int _tallestRank(int? lines) => switch (lines) {
  null => isTv ? 3 : 4,
  > 1200 => 4,
  >= 1000 => 3,
  >= 700 => 2,
  _ => 1,
};

int _languageFit(Row0 v, String? mine) => v['lang'] == mine ? 2 : (v['lang'] == 'multi' ? 1 : 0);

int _byFit(Row0 a, Row0 b, int tallest, String? mine) {
  final ra = versionRank(a['quality'] as String?);
  final rb = versionRank(b['quality'] as String?);
  final fitA = ra <= tallest;
  final fitB = rb <= tallest;
  if (fitA != fitB) return fitA ? -1 : 1;
  // Past what the screen shows, the smaller copy is the safer one.
  if (ra != rb) return fitA ? rb - ra : ra - rb;
  if (a['hdr'] != b['hdr']) return (b['hdr'] as int) - (a['hdr'] as int);
  final lang = _languageFit(b, mine) - _languageFit(a, mine);
  if (lang != 0) return lang;
  final added = ((b['added_at'] as int?) ?? 0) - ((a['added_at'] as int?) ?? 0);
  return added != 0 ? added : '${a['id']}'.compareTo('${b['id']}');
}

/// [rows] best first for this screen: the sharpest copy it can show, HDR, the
/// system's language, then the newest. [lines] and [lang] are for tests.
List<Row0> rankVersions(List<Row0> rows, {int? lines, String? lang}) {
  final tallest = _tallestRank(lines ?? screenLines);
  final mine = lang ?? Platform.localeName.split(RegExp('[_-]')).first.toLowerCase();
  return rows.toList()..sort((a, b) => _byFit(a, b, tallest, mine));
}

/// Adds a place and the newest watched stamp to [onto], for `progressFrom`. A
/// resume row newer than the stamp means a rewatch is under way.
Row0 mergeProgress(Row0 onto, Row0? resume, int? watchedAt) {
  final at = resume?['at'] as int?;
  final done = watchedAt != null && (at == null || watchedAt > at);
  return {
    ...onto,
    'pos_ms': resume?['pos_ms'],
    'len_ms': resume?['len_ms'],
    'at': at == null ? watchedAt : (watchedAt == null || at > watchedAt ? at : watchedAt),
    'done': done ? 1 : 0,
  };
}

/// Copies of a title as one thing: which versions a person may see, which one to
/// open, and history and Saved that follow the title from copy to copy.
extension VersionData on Store {
  String _marks(List<Object?> list) => list.map((_) => '?').join(',');

  /// Every id that shares this one's place. For a movie or series, its copies.
  /// For an episode, the same season and number in other copies of the show.
  /// Anything else is on its own. With [everyone] false it keeps to what the open
  /// profile may see, so an adult copy can never answer for a title.
  List<String> kin(String id, {bool everyone = false}) {
    final shown = everyone ? '1 = 1' : mediaShownAs('i');
    final rows = sql(
      "SELECT i.id FROM item m JOIN item i ON ${sameTitle('i', 'm')} WHERE m.id = ? AND $shown "
      "UNION SELECT x.id FROM episode e JOIN item m ON m.id = e.show_id JOIN item i ON ${sameTitle('i', 'm')} "
      'JOIN episode x ON x.show_id = i.id AND x.season = e.season AND x.number = e.number WHERE e.id = ? AND $shown',
      [id, id],
    );
    return {id, for (final r in rows) r['id'] as String}.toList();
  }

  /// Every copy the open profile may see, best first for this screen. Empty for
  /// a title with no key, which is a single copy.
  List<Row0> versions(String id, {int? lines, String? lang}) => rankVersions(
    sql(
      'SELECT i.id, i.name, i.title, i.quality, i.hdr, i.lang, i.logo, i.plot, i.rating, i.added_at, i.source_id, c.name AS category, s.name AS source '
      "FROM item m JOIN item i ON ${sameTitle('i', 'm')} LEFT JOIN category c ON c.id = i.category_id LEFT JOIN source s ON s.id = i.source_id "
      'WHERE m.id = ? AND ${mediaShownAs('i')}',
      [id],
    ),
    lines: lines,
    lang: lang,
  );

  /// Which of [versions] was played last, or null if none has been. A series
  /// counts its episodes.
  String? lastVersion(List<Row0> versions) {
    if (versions.isEmpty) return null;
    final ids = [for (final v in versions) v['id']];
    final marks = _marks(ids);
    const history = '(SELECT item_id, at FROM resume UNION ALL SELECT item_id, at FROM watched)';
    final hit = sql(
      'SELECT h.item_id AS id, h.at FROM $history h WHERE h.item_id IN ($marks) '
      'UNION ALL SELECT e.show_id AS id, h.at FROM episode e JOIN $history h ON h.item_id = e.id WHERE e.show_id IN ($marks) ORDER BY at DESC LIMIT 1',
      [...ids, ...ids],
    );
    return hit.firstOrNull?['id'] as String?;
  }

  /// The version a title opens on: the one played last, otherwise the first of
  /// [versions], which come best first for this screen.
  Row0? openVersion(List<Row0> versions) {
    final last = lastVersion(versions);
    return versions.where((v) => v['id'] == last).firstOrNull ?? versions.firstOrNull;
  }

  /// The copy a press of Play on [id] should open, for a page with no versions list.
  String openCopy(String id) => (openVersion(versions(id))?['id'] as String?) ?? id;

  /// The newest place across copies. Saved under whichever copy was playing.
  Row0? resumeRow(String id) {
    final ids = kin(id);
    return sql('SELECT pos_ms, len_ms, at FROM resume WHERE item_id IN (${_marks(ids)}) ORDER BY at DESC LIMIT 1', ids).firstOrNull;
  }

  int? watchedAt(String id) {
    final ids = kin(id);
    return sql('SELECT max(at) AS at FROM watched WHERE item_id IN (${_marks(ids)})', ids).first['at'] as int?;
  }

  /// Forgets a place in every copy, so an older one cannot come back.
  void dropResume(String id) {
    final ids = kin(id, everyone: true);
    db.execute('DELETE FROM resume WHERE item_id IN (${_marks(ids)})', ids);
  }

  /// [rows] from one copy of a show, each with its place across every copy.
  List<Row0> withProgress(String showId, List<Row0> rows) {
    final ids = kin(showId);
    final marks = _marks(ids);
    final places = <String, Row0>{};
    for (final r in sql('SELECT e.season, e.number, r.pos_ms, r.len_ms, r.at FROM episode e JOIN resume r ON r.item_id = e.id WHERE e.show_id IN ($marks) ORDER BY r.at', ids)) {
      places['${r['season']}x${r['number']}'] = r;
    }
    final seen = {
      for (final r in sql('SELECT e.season, e.number, max(w.at) AS at FROM episode e JOIN watched w ON w.item_id = e.id WHERE e.show_id IN ($marks) GROUP BY e.season, e.number', ids))
        '${r['season']}x${r['number']}': r['at'] as int,
    };
    return [
      for (final e in rows) mergeProgress(e, places['${e['season']}x${e['number']}'], seen['${e['season']}x${e['number']}']),
    ];
  }

  /// Saved follows the title, whichever copy it was saved from.
  bool titleSaved(String id) {
    final ids = kin(id);
    return sql('SELECT 1 FROM star WHERE item_id IN (${_marks(ids)}) LIMIT 1', ids).isNotEmpty;
  }

  void toggleTitleSaved(String id) {
    final ids = kin(id);
    if (titleSaved(id)) {
      db.execute('DELETE FROM star WHERE item_id IN (${_marks(ids)})', ids);
      changed();
    } else {
      toggleStar(id);
    }
  }
}
