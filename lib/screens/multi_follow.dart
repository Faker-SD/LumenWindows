import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/data/follow_action.dart';
import '../core/data/play_data.dart';
import '../core/data/sports_data.dart';
import '../core/store.dart';
import 'multi_tile.dart';

// The score feed moves about once a minute, so looking more often finds nothing.
const _followLook = Duration(seconds: 15);
const _momentShows = Duration(seconds: 8);
const _followNote = 'Following moments after they happen. Scores update about once a minute, so the sound moves a little late.';

/// Follow the action: the sound moves to a tile when its game scores. Multi's
/// page gives it the tiles and the way to move the sound.
mixin MultiFollow<T extends StatefulWidget> on State<T> {
  Store get store;
  Map<int, MultiTile> get tiles;
  int get soundSlot;
  bool get gone;
  void setSound(int slot);
  void say(String text);

  /// Non-null while Follow the action is on.
  ActionFollow? follow;
  Timer? _followTimer;
  Timer? _momentOff;
  bool _mapping = false;

  void toggleFollow() {
    final on = follow == null;
    store.setPref(followPref, on ? '1' : '0');
    if (on) {
      startFollow();
    } else {
      _stopFollow();
    }
  }

  void startFollow() {
    setState(() => follow = ActionFollow());
    _followTimer = Timer.periodic(_followLook, (_) => _followStep());
    _followStep();
  }

  void _stopFollow() {
    stopFollowTimers();
    setState(() {
      follow = null;
      for (final t in tiles.values) {
        t
          ..gameId = null
          ..mappedAt = null
          ..moment = null;
      }
    });
  }

  void stopFollowTimers() {
    _followTimer?.cancel();
    _momentOff?.cancel();
  }

  /// Works out the game on any tile that is due. One look covers them all, off
  /// the UI isolate, and a tile is not looked at again for a few minutes.
  Future<void> _mapTiles(DateTime now) async {
    final due = tilesDue({for (final t in tiles.values) t.id: t.mappedAt}, now);
    if (due.isEmpty || _mapping) return;
    _mapping = true;
    try {
      final found = await gamesOnChannelsAway(store.dbPath, due);
      if (!mounted || follow == null) return;
      setState(() {
        for (final t in tiles.values.where((t) => due.contains(t.id))) {
          t
            ..gameId = found[t.id]
            ..mappedAt = now;
        }
      });
    } catch (_) {
      // A locked database costs one look. The tile stays due for the next.
    } finally {
      _mapping = false;
    }
  }

  Future<void> _followStep() async {
    final f = follow;
    if (f == null || gone) return;
    await _mapTiles(DateTime.now());
    if (!mounted || follow != f) return;
    final games = <int, Map<String, Object?>>{};
    tiles.forEach((slot, t) {
      final g = t.gameId == null ? null : store.gameRow(t.gameId!);
      if (g != null) games[slot] = g;
    });
    final m = f.step(games, soundSlot, DateTime.now());
    if (m == null) return;
    final hide = store.hideScores;
    if (m.slot != soundSlot) {
      setSound(m.slot);
    } else if (hide) {
      return;
    }
    _showMoment(m.slot, hide ? 'Sound moved here' : m.note);
  }

  String get followLine {
    final looked = tiles.isNotEmpty && tiles.values.every((t) => t.mappedAt != null);
    return looked && tiles.values.every((t) => t.gameId == null) ? 'Following, but no live game was found on these tiles yet.' : _followNote;
  }

  void _showMoment(int slot, String note) {
    _momentOff?.cancel();
    setState(() {
      for (final t in tiles.values) {
        t.moment = null;
      }
      tiles[slot]?.moment = note;
    });
    _momentOff = Timer(_momentShows, () {
      if (!mounted) return;
      setState(() {
        for (final t in tiles.values) {
          t.moment = null;
        }
      });
    });
  }
}
