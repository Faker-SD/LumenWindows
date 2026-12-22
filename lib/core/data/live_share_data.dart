import '../brain/lumen_picks.dart' show byName;
import '../db.dart';
import '../store.dart';
import 'channel_edit_data.dart';
import 'explore_data.dart' show foldGroups;

/// A folder's country as the phone and the TV name it: the tag its name starts with (FR| France: "FR").
String? shareCountryOf(String group) {
  final m = RegExp(r'^\s*(LATAM|[A-Za-z]{2,4})\s*[|:\-–]').firstMatch(group);
  return m?.group(1)?.toUpperCase();
}

/// The TV's name for a country whose folders use another tag (USA| is the TV's US).
const _sameCountry = {
  'GB': 'UK', 'EN': 'UK', 'USA': 'US', 'SP': 'ES', 'GER': 'DE', 'ITA': 'IT', 'POR': 'PT', 'BRA': 'BR', 'NED': 'NL', 'TUR': 'TR',
  'ARA': 'AR', 'KSA': 'SA', 'CARIB': 'CRB', 'CAR': 'CRB', 'MENA': 'AR', 'AFR': 'AF', 'YU': 'EXYU', 'LA': 'LAT', 'LATAM': 'LAT',
  'COL': 'CO', 'CHI': 'CL', 'PER': 'PE', 'VEN': 'VE', 'ECU': 'EC', 'URU': 'UY', 'PAR': 'PY', 'BOL': 'BO', 'CRC': 'CR', 'DOM': 'DO',
  'MEX': 'MX', 'FRA': 'FR', 'ESP': 'ES', 'JPN': 'JP', 'KOR': 'KR',
};

/// Live TV's shared things as this PC has them, and the others' put here (core/sync/lumen_live.dart):
/// favourites and hidden channels by their name key ("fav:n:espn", "hid:n:espn"), hidden folders by
/// their name ("grp:UK Sports").
extension LiveShareData on Store {
  Map<String, Object> liveShareHere() => {
    for (final r in sql("SELECT DISTINCT i.name FROM star t JOIN item i ON i.id = t.item_id WHERE i.kind = 'live'")) 'fav:${byName('${r['name']}')}': true,
    for (final r in sql("SELECT DISTINCT name FROM item WHERE kind = 'live' AND hidden = 1")) 'hid:${byName('${r['name']}')}': true,
    for (final r in sql("SELECT DISTINCT name FROM category WHERE kind = 'live' AND hidden = 1"))
      if ('${r['name']}'.isNotEmpty) 'grp:${r['name']}': true,
    // the countries in the order Live TV's side has them (the owner, 2026-12-22: the same order everywhere)
    if (liveShareOrder() case final o when o.isNotEmpty) 'order': o,
  };

  // The folders in the side's order, without counting their channels (that's a scan of every one).
  List<Row0> _groupsInOrder() => sql("SELECT id, name FROM category WHERE kind = 'live' AND hidden = 0 ORDER BY my_pos IS NULL, my_pos, source_id, pos");

  /// The countries in the side's order, each once, by the phone's names.
  List<String> liveShareOrder() {
    final out = <String>[];
    for (final (_, list) in foldGroups(_groupsInOrder())) {
      for (final g in list) {
        final c = shareCountryOf('${g['name']}');
        if (c != null && !out.contains(c)) out.add(c);
      }
    }
    return out;
  }

  /// The folders put in the countries' [order]: a country's folders where it stands, the rest after, as they were.
  void liveSharePutOrder(List<String> order) {
    final groups = _groupsInOrder();
    final rank = <String, int>{};
    for (final (i, c) in order.indexed) {
      rank.putIfAbsent(c, () => i);
      rank.putIfAbsent(_sameCountry[c] ?? c, () => i);
    }
    final at = {for (final (i, g) in groups.indexed) g['id'] as int: i};
    final sorted = [...groups]..sort((a, b) {
      final ra = _rankOf(rank, a), rb = _rankOf(rank, b);
      return ra != rb ? ra - rb : at[a['id']]! - at[b['id']]!;
    });
    setGroupOrder([for (final g in sorted) g['id'] as int]);
  }

  int _rankOf(Map<String, int> rank, Row0 g) {
    final c = shareCountryOf('${g['name']}');
    return c == null ? 1 << 20 : rank[c] ?? rank[_sameCountry[c] ?? c] ?? 1 << 20;
  }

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
