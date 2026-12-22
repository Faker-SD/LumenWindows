import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import '../db.dart';
import '../kids.dart';
import '../sources/normalize.dart';
import '../knobs.dart';
import '../store.dart';

/// A channel has guide data when at least one listing carries its guide id.
const hasGuide = 'EXISTS (SELECT 1 FROM listing l WHERE l.guide_id = i.guide_id)';

/// One list of channels: what the screen filters on, never the rows themselves.
class ChannelView {
  const ChannelView({this.group, this.myGroup, this.starred = false, this.recent = false, this.guidedOnly = false, this.filter = '', this.where, this.caredFirst = false, this.starsFirst = false});

  final int? group;

  /// A group the user made. See my_group_data.dart.
  final int? myGroup;
  final bool starred;
  final bool recent;
  final bool guidedOnly;
  final String filter;

  /// An extra SQL condition on `item i`, for lists such as match review.
  final String? where;

  /// Starred channels, then the most recently watched, come first.
  final bool caredFirst;

  /// Starred channels come first, and the list keeps its order otherwise.
  final bool starsFirst;

  bool get isAll => group == null && myGroup == null && !starred && !recent && where == null;

  /// A list sorted by anything but its place has no order to change.
  bool get canMove => !recent && !caredFirst && !starsFirst;

  ChannelView withFilter(String text) => ChannelView(group: group, myGroup: myGroup, starred: starred, recent: recent, guidedOnly: guidedOnly, filter: text, where: where, caredFirst: caredFirst, starsFirst: starsFirst);

  /// Tells two lists apart, for a screen that holds state for one of them.
  String get key => '$group/$myGroup/$starred/$recent/$guidedOnly/$filter/$where/$caredFirst/$starsFirst';
}

const _qualityOrder = "CASE o.quality WHEN '8K' THEN 5 WHEN '4K' THEN 4 WHEN 'UHD' THEN 4 WHEN 'FHD' THEN 3 WHEN 'HD' THEN 2 WHEN 'SD' THEN 1 ELSE 0 END";

/// True for the row to show out of all the copies of a channel. The player's
/// feed switching already reaches the others.
const bestCopy = "i.id = (SELECT o.id FROM item o WHERE o.source_id = i.source_id AND o.feed = i.feed AND o.kind = 'live' AND o.hidden = 0 ORDER BY $_qualityOrder DESC, o.number, o.id LIMIT 1)";

String _likeArg(String text) => '%${text.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}')}%';

/// The condition on `item i` for a list, with its arguments.
(String, List<Object?>) channelClause(ChannelView v) {
  final where = <String>[liveVisible];
  final args = <Object?>[];
  if (v.group != null) {
    where.add('i.category_id = ?');
    args.add(v.group);
  }
  if (v.myGroup != null) {
    where.add('i.id IN (SELECT item_id FROM my_group_item WHERE group_id = ?)');
    args.add(v.myGroup);
  }
  // Each channel once, on its best copy. A star or a search still finds the exact row,
  // and For You (My group -1) has already chosen its copy.
  if (groupVariants && !v.starred && !v.recent && v.filter.isEmpty && v.myGroup != -1) where.add(bestCopy);
  if (v.starred) where.add('i.id IN (SELECT item_id FROM star)');
  if (v.recent) where.add('i.id IN (SELECT item_id FROM watched)');
  if (v.guidedOnly) where.add(hasGuide);
  if (v.where != null) where.add(v.where!);
  if (v.filter.isNotEmpty) {
    // From three letters, what is on the channel now counts too: "south park"
    // finds the channel showing it.
    if (v.filter.length >= 3) {
      final t = nowS() - guideShiftS;
      where.add(r"(COALESCE(i.custom_name, i.title) LIKE ? ESCAPE '\' OR EXISTS (SELECT 1 FROM main.listing l WHERE l.guide_id = i.guide_id AND l.start_at <= ? AND l.start_at > ? - 86400 AND l.end_at > ? AND l.title LIKE ? ESCAPE '\'))");
      args.addAll([_likeArg(v.filter), t, t, t, _likeArg(v.filter)]);
    } else {
      where.add(r"COALESCE(i.custom_name, i.title) LIKE ? ESCAPE '\'");
      args.add(_likeArg(v.filter));
    }
  }
  return (where.join(' AND '), args);
}

/// A whole list reads `item_place` in order and stops at the page. Left alone the
/// planner sorts every channel, while a group is quicker through its own index.
String channelScan(ChannelView v) => v.group == null && v.myGroup == null && v.canMove && !wholeByGroups ? 'INDEXED BY item_place' : '';

/// Whether the whole list follows the sidebar's order of groups, set once Live has ranked them.
var wholeByGroups = false;
const _groupRank = 'COALESCE((SELECT r.at FROM group_rank r WHERE r.id = i.category_id), 1000000)';

// The whole list's order: by group as the sidebar has them, then by place.
String _whole(ChannelView v) => v.group == null && v.myGroup == null && wholeByGroups ? '$_groupRank, $chanOrder' : chanOrder;

String _order(ChannelView v) {
  if (v.recent) return '(SELECT at FROM watched w WHERE w.item_id = i.id) DESC, i.id';
  final place = v.myGroup == null ? _whole(v) : '(SELECT g.pos FROM my_group_item g WHERE g.group_id = ${v.myGroup} AND g.item_id = i.id), i.id';
  if (v.caredFirst) return '(i.id NOT IN (SELECT item_id FROM star)), COALESCE((SELECT at FROM watched w WHERE w.item_id = i.id), 0) DESC, $place';
  return v.starsFirst ? '(i.id NOT IN (SELECT item_id FROM star)), $place' : place;
}

/// Group name, read as a country or language prefix: `US | News`, `[DE] Filme`.
final _prefix = RegExp(r'^[^\p{L}\p{N}]*([A-Z]{2,3})\s*(?=[:|\-–—/\]\)•])', unicode: true);
const _notPrefix = {'HD', 'FHD', 'UHD', 'SD', 'VIP', 'PPV', 'VOD', 'TV', 'NBA', 'NFL', 'NHL', 'MLB', 'UFC', 'WWE'};

String? groupPrefix(String name) {
  final p = _prefix.firstMatch(name)?[1];
  return p == null || _notPrefix.contains(p) ? null : p;
}

// Checked in this order, so `Kids Movies` counts as Kids.
const _kinds = <String, List<String>>{
  'Adult': ['adult', 'adults', 'xxx', '18', 'porn'],
  'Kids': ['kids', 'kid', 'children', 'cartoon', 'cartoons', 'family'],
  'Sports': ['sport', 'sports', 'football', 'soccer', 'nba', 'nfl', 'nhl', 'mlb', 'ufc', 'wwe', 'golf', 'tennis', 'cricket', 'racing', 'boxing'],
  'News': ['news'],
  'Movies': ['movie', 'movies', 'cinema', 'film', 'films'],
  'Music': ['music'],
  'Documentary': ['documentary', 'documentaries', 'docs', 'nature', 'history'],
  'Religion': ['religion', 'religious', 'faith', 'christian', 'islam', 'islamic', 'quran'],
  'Events and 24/7': ['event', 'events', 'ppv', '24 7', '247', 'replay'],
  'Radio': ['radio'],
};

/// What a group mostly carries, from words in its name. Null when it doesn't say.
String? groupKind(String name) {
  final n = ' ${norm(name)} ';
  for (final e in _kinds.entries) {
    if (e.value.any((w) => n.contains(' $w '))) return e.key;
  }
  return null;
}

/// Groups sharing a prefix or a kind, offered for hiding together.
class GroupBucket {
  GroupBucket(this.label, this.groups);
  final String label;
  final List<Row0> groups;
  int get channels => groups.fold(0, (n, g) => n + (g['n'] as int));
  int get watched => groups.fold(0, (n, g) => n + (g['watched'] as int));
  Set<int> get ids => {for (final g in groups) g['id'] as int};
}

/// Largest first. [minGroups] keeps a prefix that only one group uses out of the list.
List<GroupBucket> bucketGroups(List<Row0> groups, String? Function(String name) keyOf, {int minGroups = 1}) {
  final map = <String, List<Row0>>{};
  for (final g in groups) {
    final k = keyOf(g['name'] as String);
    if (k != null) (map[k] ??= []).add(g);
  }
  final out = [
    for (final e in map.entries)
      if (e.value.length >= minGroups) GroupBucket(e.key, e.value),
  ];
  out.sort((a, b) => b.channels.compareTo(a.channels));
  return out;
}

/// The channels of [v] that may mark a part, as ###### UK ######, each with its
/// place in the list and the place after the last channel of its group, so a
/// part never runs into the next group. One pass, however long the list.
List<Row0> markRowsOn(Database db, ChannelView v) {
  final (where, args) = channelClause(v);
  const marks = "('#', '=', '*', '~', '-', '_', '|')";
  return q(
    db,
    'SELECT id, title, name, pos, last FROM ('
    'SELECT i.id, i.title, i.name, row_number() OVER (ORDER BY ${_order(v)}) - 1 AS pos, i.category_id AS cat FROM item i WHERE $where'
    ') x JOIN (SELECT cat AS c, max(pos) + 1 AS last FROM ('
    'SELECT row_number() OVER (ORDER BY ${_order(v)}) - 1 AS pos, i.category_id AS cat FROM item i WHERE $where'
    ') GROUP BY cat) y ON y.c IS x.cat '
    'WHERE substr(ltrim(title), 1, 1) IN $marks OR substr(ltrim(name), 1, 1) IN $marks ORDER BY pos',
    [...args, ...args],
  );
}

/// Channel lists, renames, hiding and restoring. Lists are always paged.
/// The ids of one page of [v], on any connection, so a screen can read a page
/// that is slow to sort from another isolate.
List<String> channelIdsOn(Database db, ChannelView v, {required int limit, int offset = 0}) {
  final (where, args) = channelClause(v);
  return [for (final r in db.select('SELECT i.id FROM item i ${channelScan(v)} WHERE $where ORDER BY ${_order(v)} LIMIT ? OFFSET ?', [...args, limit, offset])) r['id'] as String];
}

int channelTotalOn(Database db, ChannelView v) {
  final (where, args) = channelClause(v);
  return db.select('SELECT count(*) n FROM item i WHERE $where', args).first['n'] as int;
}

/// [ChannelData.channelRows] on any connection, so an isolate can read them too.
/// Settings → Sources: the lists switched off, to see Lumen with addons only (the owner, 2026-12-21). They stay
/// kept and synced; no channel row comes from them while off.
const listsOffPref = 'lumen.lists_off';

bool listsOffIn(Database db) => q(db, 'SELECT value FROM pref WHERE name = ?', [listsOffPref]).firstOrNull?['value'] == '1';

List<Row0> channelRowsOn(Database db, List<String> ids) {
  if (ids.isEmpty || listsOffIn(db)) return const [];
  final marks = List.filled(ids.length, '?').join(',');
  final rows = q(
    db,
    'SELECT c.*, m.custom_name, m.guide_how, m.category_id, m.custom_number, m.number AS provider_number, m.no_guide, COALESCE(m.custom_name, c.title) AS label, '
    '(SELECT name FROM category k WHERE k.id = m.category_id) AS group_name, '
    'EXISTS (SELECT 1 FROM listing l WHERE l.guide_id = c.guide_id) AS has_guide '
    'FROM (${channelSql(nowS())} WHERE i.id IN ($marks)) c JOIN item m ON m.id = c.id',
    ids,
  );
  final byId = {for (final r in rows) r['id']: r};
  return [
    for (final id in ids)
      if (byId[id] != null) byId[id]!,
  ];
}

Future<T> _reading<T>(String dbPath, T Function(Database db) work) => Isolate.run(() {
  final db = openReader(dbPath);
  try {
    return work(db);
  } finally {
    db.close();
  }
});

/// [channelIdsOn] off the UI isolate. A list that sorts on what you watch costs
/// a sort of every channel for each page.
Future<List<String>> channelIdsAway(String dbPath, ChannelView v, {required int limit, int offset = 0}) => _reading(dbPath, (db) => channelIdsOn(db, v, limit: limit, offset: offset));

Future<int> channelTotalAway(String dbPath, ChannelView v) => _reading(dbPath, (db) => channelTotalOn(db, v));

extension ChannelData on Store {
  int channelTotal(ChannelView v) => channelTotalOn(db, v);

  /// Picks the page by id first, because every full row costs several lookups.
  List<Row0> channelPage(ChannelView v, {required int limit, int offset = 0}) => channelRows(channelIdsOn(db, v, limit: limit, offset: offset));

  /// The `channelSql` row plus names and guide link details, in the order of [ids].
  List<Row0> channelRows(List<String> ids) => channelRowsOn(db, ids);

  Row0? channelRow(String id) => channelRows([id]).firstOrNull;

  bool isVisible(String id) => sql('SELECT 1 FROM item i WHERE i.id = ? AND $liveVisible', [id]).isNotEmpty;

  /// Where channel [number] sits in [v], for jumping a list to it. A number you
  /// set wins over a provider's, in any source.
  ({String id, int index})? channelJump(int number, ChannelView v) {
    if (!v.canMove) return null;
    final (where, args) = channelClause(v);
    final id = sql('SELECT i.id FROM item i WHERE $where AND $chanNumber = ? ORDER BY i.custom_number IS NULL, i.source_id, i.id LIMIT 1', [...args, number]).firstOrNull?['id'] as String?;
    return id == null ? null : (id: id, index: channelIndex(id, v));
  }

  /// How many channels come before [id] in [v], for a list that sorts by place.
  int channelIndex(String id, ChannelView v) {
    final (where, args) = channelClause(v);
    if (v.myGroup != null) {
      final at = sql('SELECT pos FROM my_group_item WHERE group_id = ? AND item_id = ?', [v.myGroup, id]).firstOrNull?['pos'];
      if (at == null) return 0;
      return sql('SELECT count(*) n FROM item i JOIN my_group_item g ON g.item_id = i.id AND g.group_id = ? WHERE $where AND (g.pos, i.id) < (?, ?)', [v.myGroup, ...args, at, id]).first['n'] as int;
    }
    if (v.group == null && wholeByGroups) {
      final me = sql('SELECT $_groupRank AS g, i.source_id, $chanPlace AS k FROM item i WHERE i.id = ?', [id]).firstOrNull;
      if (me == null) return 0;
      return sql('SELECT count(*) n FROM item i WHERE $where AND ($_groupRank, i.source_id, $chanPlace, i.id) < (?, ?, ?, ?)', [...args, me['g'], me['source_id'], me['k'], id]).first['n'] as int;
    }
    final me = sql('SELECT i.source_id, $chanPlace AS k FROM item i WHERE i.id = ?', [id]).firstOrNull;
    if (me == null) return 0;
    return sql('SELECT count(*) n FROM item i WHERE $where AND (i.source_id, $chanPlace, i.id) < (?, ?, ?)', [...args, me['source_id'], me['k'], id]).first['n'] as int;
  }

  /// Plays without counting as watched, so browsing doesn't fill Recently watched.
  /// A preview's stream of [id] going full screen counts as watching it, as
  /// [playChannel] would have recorded.
  Playable watching(String id, Playable p) {
    db.execute('INSERT OR REPLACE INTO watched (item_id, at) VALUES (?, ?)', [id, nowS()]);
    return p;
  }

  Future<Playable?> previewChannel(String id) async {
    final before = sql('SELECT at FROM watched WHERE item_id = ?', [id]).firstOrNull?['at'];
    final played = await playChannel(id);
    if (before == null) {
      db.execute('DELETE FROM watched WHERE item_id = ?', [id]);
    } else {
      db.execute('UPDATE watched SET at = ? WHERE item_id = ?', [before, id]);
    }
    return played;
  }

  /// An empty name, or the original one, goes back to the provider's name.
  void renameChannel(String id, String name) {
    final t = name.trim();
    db.execute('UPDATE item SET custom_name = CASE WHEN ? = \'\' OR ? = title THEN NULL ELSE ? END WHERE id = ?', [t, t, t, id]);
    // Search reads its own index, so a new name has to reach it now, not at the next refresh.
    db.execute('DELETE FROM find WHERE ref = ?', [id]);
    db.execute("INSERT INTO find (kind, ref, text) SELECT kind, id, COALESCE(custom_name, '') || ' ' || title || ' ' || name FROM item WHERE id = ?", [id]);
    changed();
  }

  void hideChannel(String id) => _setHidden(id, 1);
  void restoreChannel(String id) => _setHidden(id, 0);

  void _setHidden(String id, int hidden) {
    db.execute('UPDATE item SET hidden = ? WHERE id = ?', [hidden, id]);
    changed();
  }

  void hideGroups(Iterable<int> ids) => _setGroups(ids, 1);
  void restoreGroups(Iterable<int> ids) => _setGroups(ids, 0);

  void _setGroups(Iterable<int> ids, int hidden) {
    db.execute('BEGIN');
    try {
      for (final id in ids) {
        db.execute('UPDATE category SET hidden = ? WHERE id = ?', [hidden, id]);
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    changed();
  }

  /// Visible live groups, the ones you never watch first.
  List<Row0> cleanupGroups() => sql('''
    SELECT c.id, c.name, count(i.id) AS n, count(w.item_id) AS watched, count(s.item_id) AS starred
    FROM category c
    JOIN item i ON i.category_id = c.id AND i.hidden = 0
    LEFT JOIN watched w ON w.item_id = i.id
    LEFT JOIN star s ON s.item_id = i.id
    WHERE c.kind = 'live' AND c.hidden = 0 AND $kidsSafeGroup AND $kidsSafe
    GROUP BY c.id
    ORDER BY count(w.item_id) > 0, count(i.id) DESC
  ''');

  // A Kids profile gets nothing here, or it could restore what the owner hid.
  List<Row0> hiddenGroups() => sql('''
    SELECT c.id, c.name, count(i.id) AS n FROM category c LEFT JOIN item i ON i.category_id = c.id
    WHERE c.kind = 'live' AND c.hidden = 1 AND $kidsOff GROUP BY c.id ORDER BY c.name
  ''');

  int hiddenChannelCount() => sql("SELECT count(*) n FROM item WHERE kind = 'live' AND hidden = 1 AND $kidsOff").first['n'] as int;

  List<Row0> hiddenChannels({required int limit, int offset = 0}) => sql(
    "SELECT id, logo, COALESCE(custom_number, number) AS number, COALESCE(custom_name, title) AS label FROM item WHERE kind = 'live' AND hidden = 1 AND $kidsOff ORDER BY label, id LIMIT ? OFFSET ?",
    [limit, offset],
  );
}
