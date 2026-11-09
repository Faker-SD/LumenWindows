import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import '../brain/finder.dart';
import '../brain/scores.dart';
import '../db.dart';
import 'alert_data.dart';
import 'sports_data.dart';

const followPref = 'multi.follow';

/// How long the sound stays after a move, whatever else happens.
const followHold = Duration(seconds: 60);

/// How long choosing a tile by hand stops following.
const followPause = Duration(minutes: 2);

/// A moment that waited out a hold is too old to go to after this.
const followWaitsAtMost = Duration(minutes: 2);

/// How often a tile's game is worked out again.
const followMapEvery = Duration(minutes: 3);

/// The tiles worth mapping now: new ones, and ones not looked at for a while.
List<String> tilesDue(Map<String, DateTime?> mappedAt, DateTime now) => [
  for (final e in mappedAt.entries)
    if (e.value == null || now.difference(e.value!) >= followMapEvery) e.key,
];

/// The live game each channel most likely shows. Guesses below "Likely" are
/// left out: a sound that jumps on a weak guess is worse than one that stays.
/// A channel counts when any quality of it is among a game's feeds.
Map<String, String> gamesOnChannels(Database db, List<String> ids) {
  if (ids.isEmpty) return const {};
  String key(Row0 r) => '${r['source_id']}|${r['feed']}';
  final marks = ids.map((_) => '?').join(',');
  final mine = {for (final r in q(db, 'SELECT id, source_id, feed FROM item WHERE id IN ($marks)', ids)) r['id'] as String: key(r)};
  final scout = Scout(db);
  final best = <String, (String, int)>{};
  for (final g in q(db, "SELECT * FROM game WHERE state = 'in' AND kind IN ('team', 'duel') ORDER BY start_at")) {
    final feeds = scout.feeds(g).where((f) => f.score >= Score.likely).toList();
    if (feeds.isEmpty) continue;
    final found = feeds.map((f) => f.id).toList();
    final kinds = {for (final r in q(db, 'SELECT id, source_id, feed FROM item WHERE id IN (${found.map((_) => '?').join(',')})', found)) r['id'] as String: key(r)};
    for (final id in ids) {
      for (final f in feeds) {
        if (f.id != id && kinds[f.id] != mine[id]) continue;
        final had = best[id];
        if (had == null || f.score > had.$2) best[id] = (g['id'] as String, f.score);
        break;
      }
    }
  }
  return {for (final e in best.entries) e.key: e.value.$1};
}

Map<String, String> _map(String path, List<String> ids) {
  final db = openReader(path);
  try {
    return gamesOnChannels(db, ids);
  } finally {
    db.close();
  }
}

/// Finding feeds scans every channel name, so it runs off the UI isolate.
Future<Map<String, String>> gamesOnChannelsAway(String dbPath, List<String> ids) => Isolate.run(() => _map(dbPath, ids));

/// A score change on a tile.
class Moment {
  const Moment(this.slot, this.game, this.note, this.at);
  final int slot;
  final Row0 game;

  /// Names what happened, score included.
  final String note;
  final DateTime at;
}

int _margin(Row0 g) {
  final a = int.tryParse('${g['away_score']}');
  final h = int.tryParse('${g['home_score']}');
  return a == null || h == null ? 1 << 30 : (a - h).abs();
}

/// Decides where the sound goes. Holds no timers and touches no tiles, so each
/// rule can be tested with a clock in hand. [step] reports a [Moment] to act on,
/// which is a move when its slot is not the sound's.
class ActionFollow {
  final _last = <String, Row0>{};
  final _fresh = <String>{};
  DateTime? _movedAt;
  DateTime? _pausedUntil;
  Moment? _waiting;

  /// Choosing a tile by hand always wins, so what was waiting goes too.
  void manual(DateTime now) {
    _pausedUntil = now.add(followPause);
    _waiting = null;
  }

  bool paused(DateTime now) => _pausedUntil != null && now.isBefore(_pausedUntil!);
  bool _holding(DateTime now) => _movedAt != null && now.difference(_movedAt!) < followHold;

  List<Moment> _read(Map<int, Row0> games, int sound, DateTime now) {
    final out = <Moment>[];
    final seen = <String>{};
    // The sound's own tile reads first, so a game on two tiles stays where it is heard.
    final slots = games.keys.toList()..sort((a, b) => a == sound ? -1 : (b == sound ? 1 : a.compareTo(b)));
    for (final slot in slots) {
      final g = games[slot]!;
      final id = g['id'] as String;
      if (!seen.add(id)) continue;
      final was = _last[id];
      _last[id] = g;
      if (was == null) continue;
      final c = gameChange(was, g);
      if (c?.event != GameEvent.scored || !_fresh.add(c!.mark)) continue;
      final note = gameNote(was, g, c, hidden: false)?.title ?? gameTitle(g, short: true);
      out.add(Moment(slot, g, note, now));
    }
    return out;
  }

  /// One look at the games on the tiles, keyed by slot. The first look at a
  /// game only learns its score, so old changes never count as new moments.
  Moment? step(Map<int, Row0> games, int sound, DateTime now) {
    final fresh = _read(games, sound, now);
    if (paused(now)) {
      _waiting = null;
      return null;
    }
    final here = fresh.where((m) => m.slot == sound).firstOrNull;
    final away = fresh.where((m) => m.slot != sound).toList()..sort((a, b) => _margin(a.game).compareTo(_margin(b.game)));
    if (away.isNotEmpty) _waiting = away.first;
    final next = _waiting;
    if (next != null && !_holding(now) && here == null) {
      _waiting = null;
      final slot = _slotOf(next, games);
      if (slot == null || now.difference(next.at) > followWaitsAtMost) return null;
      _movedAt = now;
      return slot == next.slot ? next : Moment(slot, next.game, next.note, next.at);
    }
    return here;
  }

  // Tiles can be dragged while a moment waits, so the game finds its tile again.
  int? _slotOf(Moment m, Map<int, Row0> games) {
    final id = m.game['id'];
    if (games[m.slot]?['id'] == id) return m.slot;
    return games.entries.where((e) => e.value['id'] == id).firstOrNull?.key;
  }
}
