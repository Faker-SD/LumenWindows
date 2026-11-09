import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import '../brain/guide_match.dart';
import '../brain/linker.dart';
import '../db.dart';
import '../store.dart';
import 'channel_data.dart';
import 'guide_data.dart';

// Match review. A suggestion takes a fuzzy search of the guide, far too slow to
// run per row on 60,000 channels, so the best one for each channel is worked out
// off the UI isolate after every import and kept in `guide_hint`. Everything on
// the screen is then plain SQL: the tabs, their counts and accepting in bulk.

enum MatchFilter { unmatched, suggestions, low, hand, noGuide, all }

/// Nobody expects a guide here: events, 24/7 and radio, or one the user cleared.
const _noNeed = "(i.no_guide = 1 OR (i.guide_id IS NULL AND COALESCE(i.guide_how, '') = 'manual'))";

/// Could use a suggestion: unmatched or low confidence, and not the user's call.
const _wantsHint = "(COALESCE(i.guide_how, '') <> 'manual' AND ((NOT $hasGuide AND NOT $_noNeed) OR (i.guide_how = 'token' AND $hasGuide)))";

/// The list condition behind each tab. Every channel is exactly one of matched,
/// unmatched or no guide needed. The others cut across those three.
String matchClause(MatchFilter f) => switch (f) {
  MatchFilter.unmatched => '(NOT $hasGuide AND NOT $_noNeed)',
  MatchFilter.suggestions => '($_wantsHint AND i.id IN (SELECT item_id FROM guide_hint))',
  MatchFilter.low => "(i.guide_how = 'token' AND $hasGuide)",
  MatchFilter.hand => "i.guide_how = 'manual'",
  MatchFilter.noGuide => '(NOT $hasGuide AND $_noNeed)',
  MatchFilter.all => '1 = 1',
};

/// The scores offered for accepting suggestions in bulk.
const acceptScores = [95, 90, 80, 70, 60];

class MatchCounts {
  const MatchCounts({this.total = 0, this.matched = 0, this.unmatched = 0, this.noGuide = 0, this.low = 0, this.hand = 0, this.suggestions = 0, this.atScore = const {}});
  final int total;
  final int matched;
  final int unmatched;
  final int noGuide;
  final int low;
  final int hand;
  final int suggestions;

  /// Suggestions scoring at least each of [acceptScores].
  final Map<int, int> atScore;

  /// Channels that ought to find a guide.
  int get needing => matched + unmatched;

  int of(MatchFilter f) => switch (f) {
    MatchFilter.unmatched => unmatched,
    MatchFilter.suggestions => suggestions,
    MatchFilter.low => low,
    MatchFilter.hand => hand,
    MatchFilter.noGuide => noGuide,
    MatchFilter.all => total,
  };
}

String _scope(int? sourceId) => sourceId == null ? '' : 'AND i.source_id = $sourceId';

/// All of the tab counts in one pass, so they cost one scan however many there are.
MatchCounts matchCounts(Database db, {int? sourceId}) {
  final scores = [for (final n in acceptScores) 'COALESCE(sum(wants AND hint >= $n), 0) AS at$n'].join(', ');
  final r = q(db, '''
    SELECT count(*) AS total, COALESCE(sum(has), 0) AS matched,
      COALESCE(sum(NOT has AND NOT none), 0) AS unmatched, COALESCE(sum(NOT has AND none), 0) AS no_guide,
      COALESCE(sum(has AND how = 'token'), 0) AS low, COALESCE(sum(how = 'manual'), 0) AS hand,
      COALESCE(sum(wants AND hint IS NOT NULL), 0) AS suggestions, $scores
    FROM (
      SELECT how, has, none, hint, COALESCE(how, '') <> 'manual' AND ((NOT has AND NOT none) OR (how = 'token' AND has)) AS wants
      FROM (
        SELECT i.guide_how AS how, $hasGuide AS has, $_noNeed AS none, h.score AS hint
        FROM item i LEFT JOIN guide_hint h ON h.item_id = i.id WHERE $liveVisible ${_scope(sourceId)}
      )
    )
  ''').first;
  int n(String c) => r[c] as int;
  return MatchCounts(
    total: n('total'),
    matched: n('matched'),
    unmatched: n('unmatched'),
    noGuide: n('no_guide'),
    low: n('low'),
    hand: n('hand'),
    suggestions: n('suggestions'),
    atScore: {for (final s in acceptScores) s: n('at$s')},
  );
}

/// The same on its own read connection, so a big library never drops a frame.
Future<MatchCounts> matchCountsAway(String dbPath, {int? sourceId}) => Isolate.run(() {
  final db = openReader(dbPath);
  try {
    return matchCounts(db, sourceId: sourceId);
  } finally {
    db.close();
  }
});

/// Works out the best suggestion for every channel that could use one. The guide
/// names go through [GuideIndex], so this costs one pass over each list.
int rebuildGuideHints(Database db) {
  final index = GuideIndex(db.select('SELECT g.name, g.guide_id FROM guide_name g WHERE EXISTS (SELECT 1 FROM listing l WHERE l.guide_id = g.guide_id) AND $usableGuide').map((r) => (r['name'] as String, r['guide_id'] as String)));
  final rows = db.select("SELECT i.id, i.name, i.feed, i.title, i.guide_id, c.name AS grp FROM item i LEFT JOIN category c ON c.id = i.category_id WHERE i.kind = 'live' AND $_wantsHint");
  final add = db.prepare('INSERT INTO guide_hint (item_id, guide_id, name, score) VALUES (?, ?, ?, ?)');
  var n = 0;
  db.execute('BEGIN');
  try {
    db.execute('DELETE FROM guide_hint');
    for (final r in rows) {
      final top = index.suggest((r['feed'] as String?) ?? '', limit: 1, except: r['guide_id'] as String?, country: channelCountry(r['grp'] as String?, r['name'] as String?), plus: '${r['title'] ?? ''}'.contains('+')).firstOrNull;
      if (top == null) continue;
      add.execute([r['id'], top.guideId, top.name, top.score]);
      n++;
    }
    db.execute('COMMIT');
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  } finally {
    add.close();
  }
  return n;
}

Future<void> rebuildGuideHintsAway(String dbPath) => Isolate.run(() {
  final db = openDb(dbPath, profile: false);
  try {
    rebuildGuideHints(db);
  } finally {
    db.close();
  }
});

/// What one bulk change did to a channel, for undoing it. [next] is null when
/// the change took a wrong guide off.
typedef AcceptedLink = ({String id, String? guide, String? how, String? next});

/// Links every suggestion at or above [minScore]. Only channels on the
/// Suggestions tab are touched, so a link the user set, and a channel they
/// cleared, stay as they are. These links are not locked: a later refresh can
/// still replace one with something better.
List<AcceptedLink> acceptHints(Database db, int minScore, {int? sourceId}) {
  final rows = q(db, 'SELECT i.id, i.guide_id, i.guide_how, h.guide_id AS next FROM item i JOIN guide_hint h ON h.item_id = i.id WHERE h.score >= ? AND $_wantsHint AND $liveVisible ${_scope(sourceId)}', [minScore]);
  final set = db.prepare("UPDATE item SET guide_id = ?, guide_how = 'auto' WHERE id = ?");
  db.execute('BEGIN');
  try {
    for (final r in rows) {
      set.execute([r['next'], r['id']]);
    }
    db.execute('COMMIT');
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  } finally {
    set.close();
  }
  return [for (final r in rows) (id: r['id'] as String, guide: r['guide_id'] as String?, how: r['guide_how'] as String?, next: r['next'] as String?)];
}

/// Everything Vesper is sure of, in one go: what the linker would link on a
/// refresh, then every suggestion at [guideSure] or above. Returns what changed.
List<AcceptedLink> matchAll(Database db, {int? sourceId}) {
  final scope = sourceId == null ? '' : 'AND source_id = $sourceId';
  Map<String, Row0> links() => {for (final r in q(db, "SELECT id, guide_id, guide_how FROM item WHERE kind = 'live' $scope")) r['id'] as String: r};
  final before = links();
  for (final r in q(db, 'SELECT id FROM source ${sourceId == null ? '' : 'WHERE id = $sourceId'}')) {
    linkGuide(db, r['id'] as int);
  }
  rebuildGuideHints(db);
  acceptHints(db, guideSure, sourceId: sourceId);
  rebuildGuideHints(db);
  final after = links();
  return [
    for (final e in after.entries)
      if (before[e.key] case final was? when was['guide_id'] != e.value['guide_id'] || was['guide_how'] != e.value['guide_how'])
        (id: e.key, guide: was['guide_id'] as String?, how: was['guide_how'] as String?, next: e.value['guide_id'] as String?),
  ];
}

/// Puts back what [done] changed, leaving any link the user has changed since.
void undoAccepted(Database db, List<AcceptedLink> done) {
  final set = db.prepare("UPDATE item SET guide_id = ?, guide_how = ? WHERE id = ? AND guide_id IS ? AND COALESCE(guide_how, '') <> 'manual'");
  db.execute('BEGIN');
  try {
    for (final r in done) {
      set.execute([r.guide, r.how, r.id, r.next]);
    }
    db.execute('COMMIT');
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  } finally {
    set.close();
  }
}

/// Runs [work] on its own isolate and connection, then has the screens catch up.
Future<T> _away<T>(Store s, T Function(Database db) work) async {
  final path = s.dbPath;
  final out = await Isolate.run(() {
    final db = openDb(path, profile: false);
    try {
      final result = work(db);
      rebuildGuideOffsets(db);
      return result;
    } finally {
      db.close();
    }
  });
  s.changed();
  return out;
}

extension GuideReview on Store {
  /// The suggestion behind each of [rows], by channel id.
  Map<String, Row0> hintsFor(List<Row0> rows) {
    if (rows.isEmpty) return const {};
    final ids = rows.map((r) => r['id']).toList();
    return {for (final r in sql('SELECT item_id, guide_id, name, score FROM guide_hint WHERE item_id IN (${List.filled(ids.length, '?').join(',')})', ids)) r['item_id'] as String: r};
  }

  bool get hasGuideHints => sql('SELECT 1 FROM guide_hint LIMIT 1').isNotEmpty;
  bool get hasGuideNames => sql('SELECT 1 FROM guide_name LIMIT 1').isNotEmpty;

  Future<List<AcceptedLink>> acceptSuggestions(int minScore, {int? sourceId}) => _away(this, (db) => acceptHints(db, minScore, sourceId: sourceId));

  Future<List<AcceptedLink>> matchAllGuides({int? sourceId}) => _away(this, (db) => matchAll(db, sourceId: sourceId));

  Future<void> undoSuggestions(List<AcceptedLink> done) => _away(this, (db) => undoAccepted(db, done));
}
