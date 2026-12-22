import '../brain/lumen_picks.dart' show byName;
import '../db.dart';
import '../store.dart';

/// Live TV's shared things as this PC has them, and the others' put here (core/sync/lumen_live.dart):
/// favourites and hidden channels by their name key ("fav:n:espn", "hid:n:espn"), hidden folders by
/// their name ("grp:UK Sports").
extension LiveShareData on Store {
  Map<String, Object> liveShareHere() => {
    for (final r in sql("SELECT DISTINCT i.name FROM star t JOIN item i ON i.id = t.item_id WHERE i.kind = 'live'")) 'fav:${byName('${r['name']}')}': true,
    for (final r in sql("SELECT DISTINCT name FROM item WHERE kind = 'live' AND hidden = 1")) 'hid:${byName('${r['name']}')}': true,
    for (final r in sql("SELECT DISTINCT name FROM category WHERE kind = 'live' AND hidden = 1"))
      if ('${r['name']}'.isNotEmpty) 'grp:${r['name']}': true,
  };

  /// Every live channel's name key here.
  Set<String> liveShareNames() => {for (final r in sql("SELECT DISTINCT name FROM item WHERE kind = 'live'")) byName('${r['name']}')};

  /// [on] switched on here and [off] off, every copy of a channel by its name key.
  void liveSharePut(Set<String> on, Set<String> off) {
    final byKey = <String, List<String>>{};
    if ([...on, ...off].any((k) => !k.startsWith('grp:'))) {
      for (final r in sql("SELECT id, name FROM item WHERE kind = 'live'")) {
        (byKey[byName('${r['name']}')] ??= []).add('${r['id']}');
      }
    }
    db.execute('BEGIN');
    try {
      for (final (keys, v) in [(on, 1), (off, 0)]) {
        for (final k in keys) {
          final rest = k.substring(4);
          if (k.startsWith('grp:')) {
            db.execute("UPDATE category SET hidden = ? WHERE kind = 'live' AND name = ?", [v, rest]);
            continue;
          }
          for (final id in byKey[rest] ?? const <String>[]) {
            if (k.startsWith('hid:')) {
              db.execute('UPDATE item SET hidden = ? WHERE id = ?', [v, id]);
            } else if (v == 1) {
              db.execute('INSERT OR IGNORE INTO star (item_id, at) VALUES (?, ?)', [id, nowS()]);
            } else {
              db.execute('DELETE FROM star WHERE item_id = ?', [id]);
            }
          }
        }
      }
      db.execute('COMMIT');
    } on Object {
      db.execute('ROLLBACK');
      rethrow;
    }
    changed();
  }
}
