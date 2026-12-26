import '../db.dart';
import '../kids.dart';
import '../store.dart';
import 'channel_data.dart';
import 'explore_data.dart' show ExploreData;

/// Highest number a channel can be given. Number typing stops at six digits.
const maxChannelNumber = 999999;

/// What setting a number did to the channel that already had it.
class NumberSwap {
  const NumberSwap(this.name, this.number);
  final String name;
  final int? number;
}

// One list's order. The main lists sort on `place` inside a source, a My group
// sorts on its own `pos`. Either way a move writes one key, a value between two
// neighbours, so it never touches the rest of the list.
abstract class _Order {
  _Order(this.s, this.v);
  final Store s;
  final ChannelView v;

  double keyOf(String id);
  void put(String id, double key);

  /// Up to [n] channels of the view past [id], nearest first.
  List<String> around(String id, int dir, int n);
  String? first();

  /// Clears room around [near] when two keys have no gap left.
  void respace(double near);
}

class _SourceOrder extends _Order {
  _SourceOrder(super.s, super.v, this.source, this.category);
  final int source;
  final int? category;

  // The whole list shown group by group: a channel moves past those of its own group, the ones beside it on screen.
  // By place alone it went past others far from it, and looked as if it hadn't moved.
  String get _beside => v.group == null && wholeByGroups ? 'AND i.category_id IS ${category ?? 'NULL'} ' : '';

  @override
  double keyOf(String id) => (s.sql('SELECT $chanPlace AS k FROM item i WHERE i.id = ?', [id]).first['k'] as num).toDouble();

  @override
  void put(String id, double key) => s.db.execute('UPDATE item SET place = ? WHERE id = ?', [key, id]);

  @override
  List<String> around(String id, int dir, int n) {
    final (where, args) = channelClause(v);
    final (way, sort) = dir < 0 ? ('<', 'DESC') : ('>', 'ASC');
    final rows = s.sql(
      'SELECT i.id FROM item i ${channelScan(v)} WHERE $where AND i.source_id = ? ${_beside}AND ($chanPlace, i.id) $way (?, ?) ORDER BY $chanPlace $sort, i.id $sort LIMIT ?',
      [...args, source, keyOf(id), id, n],
    );
    return [for (final r in rows) r['id'] as String];
  }

  @override
  String? first() {
    final (where, args) = channelClause(v);
    return s.sql('SELECT i.id FROM item i ${channelScan(v)} WHERE $where AND i.source_id = ? ${_beside}ORDER BY $chanPlace, i.id LIMIT 1', [...args, source]).firstOrNull?['id'] as String?;
  }

  // Provider numbers are whole, so everything sharing a whole number spreads out
  // evenly inside it and the order around it stays as it was.
  @override
  void respace(double near) {
    final from = near.floorToDouble();
    final rows = s.sql("SELECT i.id FROM item i WHERE i.kind = 'live' AND i.source_id = ? AND $chanPlace >= ? AND $chanPlace < ? ORDER BY $chanPlace, i.id", [source, from, from + 1]);
    final step = 1 / (rows.length + 1);
    final set = s.db.prepare('UPDATE item SET place = ? WHERE id = ?');
    try {
      for (final (at, r) in rows.indexed) {
        set.execute([from + (at + 1) * step, r['id']]);
      }
    } finally {
      set.close();
    }
  }
}

class _GroupOrder extends _Order {
  _GroupOrder(super.s, super.v) : group = v.myGroup!;
  final int group;

  @override
  double keyOf(String id) => (s.sql('SELECT pos FROM my_group_item WHERE group_id = ? AND item_id = ?', [group, id]).first['pos'] as num).toDouble();

  @override
  void put(String id, double key) => s.db.execute('UPDATE my_group_item SET pos = ? WHERE group_id = ? AND item_id = ?', [key, group, id]);

  @override
  List<String> around(String id, int dir, int n) {
    final (where, args) = channelClause(v);
    final (way, sort) = dir < 0 ? ('<', 'DESC') : ('>', 'ASC');
    final rows = s.sql(
      'SELECT i.id FROM item i JOIN my_group_item g ON g.item_id = i.id AND g.group_id = ? WHERE $where AND (g.pos, i.id) $way (?, ?) ORDER BY g.pos $sort, i.id $sort LIMIT ?',
      [group, ...args, keyOf(id), id, n],
    );
    return [for (final r in rows) r['id'] as String];
  }

  @override
  String? first() {
    final (where, args) = channelClause(v);
    return s.sql('SELECT i.id FROM item i JOIN my_group_item g ON g.item_id = i.id AND g.group_id = ? WHERE $where ORDER BY g.pos, i.id LIMIT 1', [group, ...args]).firstOrNull?['id'] as String?;
  }

  @override
  void respace(double near) {
    final rows = s.sql('SELECT item_id FROM my_group_item WHERE group_id = ? ORDER BY pos, item_id', [group]);
    for (final (at, r) in rows.indexed) {
      put(r['item_id'] as String, at.toDouble());
    }
  }
}

/// Numbers, moves and group order. Everything here is the user's and is kept in
/// columns a refresh leaves alone. No move reads more than a few rows, so a list
/// of 60,000 channels costs the same as a list of ten.
extension ChannelEdit on Store {
  _Order _orderFor(String id, ChannelView v) => v.myGroup != null ? _GroupOrder(this, v) : _SourceOrder(this, v, _sourceOf(id), sql('SELECT category_id AS c FROM item WHERE id = ?', [id]).first['c'] as int?);

  int _sourceOf(String id) => sql('SELECT source_id FROM item WHERE id = ?', [id]).first['source_id'] as int;

  void _edit(void Function() work) {
    db.execute('BEGIN');
    try {
      work();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    changed();
  }

  void _between(_Order o, String id, String? lo, String? hi) {
    for (var tries = 0; tries < 2; tries++) {
      final a = lo == null ? null : o.keyOf(lo);
      final b = hi == null ? null : o.keyOf(hi);
      if (a == null && b == null) return;
      if (a == null) return o.put(id, b! - 1);
      if (b == null) return o.put(id, a + 1);
      final mid = (a + b) / 2;
      if (a < mid && mid < b) return o.put(id, mid);
      o.respace(a);
    }
  }

  /// [ids] in the order the view shows them.
  List<String> _inOrder(Iterable<String> ids, ChannelView v) {
    final list = ids.toList();
    if (list.length < 2) return list;
    final marks = List.filled(list.length, '?').join(',');
    if (v.myGroup != null) return [for (final r in sql('SELECT item_id FROM my_group_item WHERE group_id = ? AND item_id IN ($marks) ORDER BY pos, item_id', [v.myGroup, ...list])) r['item_id'] as String];
    return [for (final r in sql('SELECT i.id FROM item i WHERE i.id IN ($marks) ORDER BY $chanOrder', list)) r['id'] as String];
  }

  /// One step up (negative) or down, as a block: ticked channels side by side
  /// stay side by side, and one already at the end stays put.
  void moveChannels(Iterable<String> ids, ChannelView v, int step) {
    if (!v.canMove) return;
    final set = ids.toSet();
    _edit(() {
      final walk = _inOrder(set, v);
      for (final id in step < 0 ? walk : walk.reversed) {
        final o = _orderFor(id, v);
        final past = o.around(id, step, 2);
        if (past.isEmpty || set.contains(past.first)) continue;
        final near = past.first;
        final far = past.length > 1 ? past[1] : null;
        step < 0 ? _between(o, id, far, near) : _between(o, id, near, far);
      }
    });
  }

  /// To the top of the view, keeping their order among themselves. A channel
  /// stays in its source's block, so this is the top of that block.
  void moveChannelsToTop(Iterable<String> ids, ChannelView v) {
    if (!v.canMove) return;
    _edit(() {
      for (final id in _inOrder(ids, v).reversed) {
        final o = _orderFor(id, v);
        final top = o.first();
        if (top != null && top != id) _between(o, id, null, top);
      }
    });
  }

  /// A drag: lands between two neighbours in the list, either of which may be
  /// missing at an end. False when both are in another source's block.
  bool dropChannel(String id, ChannelView v, {String? after, String? before}) {
    if (!v.canMove) return false;
    if (v.myGroup == null) {
      final mine = _sourceOf(id);
      if (after != null && _sourceOf(after) != mine) after = null;
      if (before != null && _sourceOf(before) != mine) before = null;
    }
    if (after == null && before == null) return false;
    _edit(() => _between(_orderFor(id, v), id, after, before));
    return true;
  }

  /// Back to the provider's order and numbers for what is in the view. In a My
  /// group, back to channel order for that group alone.
  void resetOrder(ChannelView v) {
    final (where, args) = channelClause(v);
    _edit(() {
      if (v.myGroup == null) {
        db.execute('UPDATE item SET place = NULL, custom_number = NULL WHERE id IN (SELECT i.id FROM item i WHERE $where)', args);
      } else {
        final rows = sql('SELECT g.item_id FROM my_group_item g JOIN item i ON i.id = g.item_id WHERE g.group_id = ? ORDER BY $chanOrder', [v.myGroup]);
        for (final (at, r) in rows.indexed) {
          db.execute('UPDATE my_group_item SET pos = ? WHERE group_id = ? AND item_id = ?', [at.toDouble(), v.myGroup, r['item_id']]);
        }
      }
    });
  }

  /// Who answers to [number] already, if setting it on [id] would clash: a
  /// channel in the same source, or one in any source given it by hand. A
  /// provider's number in another source gives way, because yours wins.
  Row0? numberHolder(String id, int number) {
    final source = _sourceOf(id);
    return sql(
      'SELECT i.id, COALESCE(i.custom_name, i.title) AS label FROM item i '
      'WHERE $liveVisible AND $chanNumber = ? AND i.id <> ? AND (i.source_id = ? OR i.custom_number IS NOT NULL) ORDER BY i.source_id = ? DESC, i.id LIMIT 1',
      [number, id, source, source],
    ).firstOrNull;
  }

  /// Null goes back to the provider's number. A clash swaps the two numbers, so
  /// no channel ends up out of reach, and the channel taken from is returned.
  NumberSwap? setChannelNumber(String id, int? number) {
    final was = sql('SELECT $chanNumber AS n FROM item i WHERE i.id = ?', [id]).first['n'] as int?;
    final holder = number == null ? null : numberHolder(id, number);
    _edit(() {
      db.execute('UPDATE item SET custom_number = ?, place = NULL WHERE id = ?', [number, id]);
      if (holder != null) db.execute('UPDATE item SET custom_number = ?, place = NULL WHERE id = ?', [was, holder['id']]);
    });
    return holder == null ? null : NumberSwap(holder['label'] as String, was);
  }

  /// Saves the order of the groups in [ids]. Null goes back to the provider's.
  /// All channels follows the new order at once, ranked before anything redraws.
  void setGroupOrder(List<int>? ids) {
    db.execute('BEGIN');
    try {
      if (ids == null) {
        db.execute("UPDATE category SET my_pos = NULL WHERE kind = 'live'");
      } else {
        for (final (at, id) in ids.indexed) {
          db.execute('UPDATE category SET my_pos = ? WHERE id = ?', [at, id]);
        }
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    rankGroups(categories('live'));
    changed();
  }

  /// Every hidden channel and group comes back. A Kids profile changes nothing,
  /// or it could bring back what the owner hid.
  void showEverything() => _edit(() {
    db.execute("UPDATE item SET hidden = 0 WHERE kind = 'live' AND hidden = 1 AND $kidsOff");
    db.execute("UPDATE category SET hidden = 0 WHERE kind = 'live' AND hidden = 1 AND $kidsOff");
  });
}
