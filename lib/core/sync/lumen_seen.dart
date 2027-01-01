part of 'lumen_sync.dart';

/// Every film and episode finished, on every device of the account (the owner, 2026-12-22: Friends watched on the
/// TV showed nothing watched here). The row "seen", shared with the TV and the phone: {"v": {video id: [title id,
/// "movie" or "series", when, its name]}}, each device adding its own and taking the others', so a ✓ shows
/// everywhere and a show watched elsewhere comes to Continue watching with its next episode.
extension LumenSeen on LumenSync {
  static const _most = 6000;

  /// The Library's lists chosen by hand, on every device (the owner, 2027-01-01): the row "shelf", {"v": {title id:
  /// [list, when, type, name, poster]}}, the later word on each title.
  void _shelf(Map<String, Object?> remote, List<Map<String, Object?>> up) {
    final r = remote['shelf'];
    final theirs = ShelfMark.read(r is Map ? r['v'] : null), mine = s.shelfMarks();
    final all = joinMarks(mine, theirs);
    if (!sameMarks(all, mine)) s.putShelfMarks(all);
    if (!sameMarks(all, theirs)) {
      up.add({
        'key': 'shelf',
        'value': {'v': ShelfMark.write(all)},
      });
    }
  }

  void _seen(Map<String, Object?> remote, List<Map<String, Object?>> up) {
    final theirs = <String, List<Object?>>{};
    final r = remote['seen'];
    if (r is Map && r['v'] is Map) {
      for (final e in (r['v'] as Map).entries) {
        if (e.value is List && (e.value as List).length >= 3) theirs['${e.key}'] = List<Object?>.of(e.value as List);
      }
    }
    final mine = <String, List<Object?>>{};
    final names = <String, (String, String?)>{};
    for (final w in s.sql('SELECT type, id, video_id, name, poster, at, pos_ms, len_ms FROM me.watch_progress')) {
      names['${w['id']}'] = ('${w['name']}', w['poster'] as String?);
      final len = (w['len_ms'] as num).toInt();
      if (len > 0 && (w['pos_ms'] as num) >= len * 0.92) mine['${w['video_id']}'] = [w['id'], w['type'], w['at'], w['name']];
    }
    // the others' here: a ✓, and the show on Continue watching with its next episode (its name read when that's asked)
    var added = false;
    for (final e in theirs.entries) {
      if (mine.containsKey(e.key)) continue;
      final v = e.value, id = '${v[0]}', type = '${v[1]}' == 'movie' ? 'movie' : 'series';
      if (id.isEmpty) continue;
      final had = names[id];
      final name = had?.$1.isNotEmpty == true ? had!.$1 : (v.length > 3 && v[3] != null ? '${v[3]}' : '');
      s.db.execute(
        'INSERT OR IGNORE INTO me.watch_progress (type, id, video_id, pos_ms, len_ms, name, poster, background, label, pick, at) VALUES (?, ?, ?, 60000, 60000, ?, ?, NULL, NULL, NULL, ?)',
        [type, id, e.key, name, had?.$2, (v[2] as num?)?.toInt() ?? 1],
      );
      // begun here, finished later on another device: finished
      s.db.execute('UPDATE me.watch_progress SET pos_ms = len_ms WHERE id = ? AND video_id = ? AND pos_ms < len_ms * 0.92 AND at < ?', [id, e.key, (v[2] as num?)?.toInt() ?? 1]);
      added = true;
    }
    if (added) s.changed();
    // this PC's up, with the others', the newest kept
    final all = {...theirs};
    for (final e in mine.entries) {
      final was = all[e.key];
      if (was == null || ((was[2] as num?) ?? 0) < ((e.value[2] as num?) ?? 0)) all[e.key] = e.value;
    }
    if (all.length == theirs.length && mine.keys.every(theirs.containsKey)) return;
    final keep = all.entries.toList()..sort((a, b) => (((b.value[2] as num?) ?? 0)).compareTo((a.value[2] as num?) ?? 0));
    up.add({
      'key': 'seen',
      'value': {'v': {for (final e in keep.take(_most)) e.key: e.value}},
    });
  }
}
