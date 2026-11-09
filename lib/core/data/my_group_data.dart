import '../brain/finder.dart' show Feed;
import '../db.dart';
import '../store.dart';
import 'alert_data.dart' show FeedSearch, feedsAway;
import 'channel_data.dart';
import 'guide_data.dart' show GuideData;
import 'sports_data.dart' show SportsData, gameKeys;

const _nameLimit = 40;

/// The group Live keeps at the top: the channels showing games that are on.
const liveSportsGroup = 'Live sports now';

// Words in a group's name that make it a sports group, in the languages
// providers use, and words in a channel's own name that make it a sports one.
const _sportGroups = ['sport', 'soccer', 'football', 'futbol', 'fútbol', 'deport', 'calcio', 'fussball'];
const _sportNames = ['sport', 'soccer', 'espn', 'dazn', 'bein', 'eurosport', 'tsn', 'nba', 'nfl', 'nhl', 'mlb', 'ufc', 'golf', 'tennis', 'f1 '];

/// Groups a person makes for themselves. They live in the profile's file, like
/// stars, and hold channel ids, so a refresh leaves them alone and a channel
/// that comes back returns to its place.
extension MyGroupData on Store {
  /// Counts only what this profile can see right now. For You (id -1) is not
  /// one of them: it has its own place in Live.
  List<Row0> myGroups() => sql('''
    SELECT g.id, g.name, (SELECT count(*) FROM my_group_item x JOIN item i ON i.id = x.item_id WHERE x.group_id = g.id AND $liveVisible) AS n
    FROM my_group g WHERE g.id >= 0 ORDER BY g.pos, g.id
  ''');

  /// Null for an empty name. A name in use hands back that group.
  int? newMyGroup(String name) {
    final t = name.trim();
    if (t.isEmpty) return null;
    final clean = t.length > _nameLimit ? t.substring(0, _nameLimit) : t;
    final had = sql('SELECT id FROM my_group WHERE name = ? COLLATE NOCASE AND id >= 0', [clean]).firstOrNull?['id'] as int?;
    if (had != null) return had;
    // A new group goes to the top of the list. For You (id -1) has its own
    // place in Live, so its position is left out.
    final at = sql('SELECT COALESCE(min(pos), 1) - 1 AS p FROM my_group WHERE id >= 0').first['p'];
    db.execute('INSERT INTO my_group (name, pos) VALUES (?, ?)', [clean, at]);
    final id = db.lastInsertRowId;
    changed();
    return id;
  }

  void renameMyGroup(int id, String name) {
    final t = name.trim();
    if (t.isEmpty) return;
    db.execute('UPDATE my_group SET name = ? WHERE id = ?', [t.length > _nameLimit ? t.substring(0, _nameLimit) : t, id]);
    changed();
  }

  void deleteMyGroup(int id) {
    db.execute('DELETE FROM my_group_item WHERE group_id = ?', [id]);
    db.execute('DELETE FROM my_group WHERE id = ?', [id]);
    changed();
  }

  void setMyGroupOrder(List<int> ids) {
    for (final (at, id) in ids.indexed) {
      db.execute('UPDATE my_group SET pos = ? WHERE id = ?', [at.toDouble(), id]);
    }
    changed();
  }

  Set<int> groupsOf(String id) => {for (final r in sql('SELECT group_id FROM my_group_item WHERE item_id = ?', [id])) r['group_id'] as int};

  void _addOne(String id, int group) => db.execute(
    'INSERT OR IGNORE INTO my_group_item (group_id, item_id, pos) VALUES (?, ?, (SELECT COALESCE(max(pos), -1) + 1 FROM my_group_item WHERE group_id = ?))',
    [group, id, group],
  );

  /// Puts one channel in exactly these groups.
  void setChannelGroups(String id, Set<int> groups) {
    final had = groupsOf(id);
    for (final g in had.difference(groups)) {
      db.execute('DELETE FROM my_group_item WHERE group_id = ? AND item_id = ?', [g, id]);
    }
    groups.difference(had).forEach((g) => _addOne(id, g));
    changed();
  }

  /// Adds to whatever the groups hold already.
  void addToGroups(Iterable<String> ids, Set<int> groups) {
    db.execute('BEGIN');
    try {
      for (final g in groups) {
        for (final id in ids) {
          _addOne(id, g);
        }
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    changed();
  }

  /// A Sports group: every channel in a group named for sport, soccer or
  /// football, and every channel whose own name says it is sport, such as
  /// ESPN or DAZN. Run again, it adds what is new. Returns the group.
  int makeSportsGroup() {
    final id = newMyGroup('Sports')!;
    String any(String column, List<String> words) => words.map((_) => 'lower($column) LIKE ?').join(' OR ');
    final args = [for (final w in [..._sportGroups, ..._sportNames]) '%$w%'];
    db.execute(
      'INSERT OR IGNORE INTO my_group_item (group_id, item_id, pos) '
      'SELECT ?, i.id, (SELECT COALESCE(max(pos), -1) FROM my_group_item WHERE group_id = ?) + row_number() OVER (ORDER BY $chanOrder) '
      'FROM item i LEFT JOIN category c ON c.id = i.category_id '
      'WHERE $liveVisible AND ((${any('c.name', _sportGroups)}) OR (${any('i.name', _sportNames)}))',
      [id, id, ...args],
    );
    changed();
    return id;
  }

  /// Empties a group and fills it with [ids], in order.
  void refillMyGroup(int id, List<String> ids) {
    db.execute('DELETE FROM my_group_item WHERE group_id = ?', [id]);
    addToGroups(ids, {id});
  }

  /// Fills the Live sports now group with the best two feeds of each game on
  /// now, at most [games] of them, as `refreshLiveSports` does, but with the
  /// feeds found on another isolate: they read every channel, too slow for a
  /// click. The group opens at once with what it held, and [search] stands in
  /// for tests.
  Future<void> refillLiveSportsAway(int id, {int games = 20, FeedSearch search = feedsAway}) async {
    final live = [for (final g in board().live.take(games)) (g, gameKeys(g))];
    final found = live.isEmpty ? const <String, List<Feed>>{} : await search(dbPath, live, guideShift);
    if (closed) return;
    final ids = <String>[];
    for (final (g, _) in live) {
      for (final f in (found[g['id']] ?? const <Feed>[]).take(2)) {
        if (!ids.contains(f.id)) ids.add(f.id);
      }
    }
    refillMyGroup(id, ids);
  }

  /// Adds a whole list in its order, in one statement, without loading it.
  void addViewToGroups(ChannelView v, Set<int> groups) {
    final (where, args) = channelClause(v);
    db.execute('BEGIN');
    try {
      for (final g in groups) {
        db.execute(
          'INSERT OR IGNORE INTO my_group_item (group_id, item_id, pos) '
          'SELECT ?, i.id, (SELECT COALESCE(max(pos), -1) FROM my_group_item WHERE group_id = ?) + row_number() OVER (ORDER BY $chanOrder) FROM item i WHERE $where',
          [g, g, ...args],
        );
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    changed();
  }
}
