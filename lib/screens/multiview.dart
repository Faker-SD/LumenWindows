import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:window_manager/window_manager.dart';

import '../core/data/capture_data.dart';
import '../core/data/follow_action.dart';
import '../core/data/key_data.dart';
import '../core/data/play_data.dart';
import '../core/data/player_prefs.dart';
import '../core/data/settings_data.dart';
import '../core/data/sports_data.dart';
import '../core/engine.dart';
import '../core/store.dart';
import '../ui/controls.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'multi_follow.dart';
import 'multi_layout.dart';
import 'multi_picker.dart';
import 'multi_tile.dart';
import 'multi_try.dart';
import 'player_languages.dart' show playGame, takeHandedBack, takeQuietReturn;

export 'multi_layout.dart' show multiAlone;

// Each tile is a decoder, so a TV box is offered only what it can carry.
final _layouts = {for (final e in const {1: 1, 2: 2, 4: 2, 6: 3, 9: 3}.entries) if (e.key <= budget.multiTiles) e.key: e.value};
int get _maxTiles => budget.multiTiles;

class MultiviewScreen extends StatefulWidget {
  const MultiviewScreen({super.key});
  @override
  State<MultiviewScreen> createState() => _MultiviewScreenState();
}

class _MultiviewScreenState extends State<MultiviewScreen> with MultiFollow {
  late final Store _s = context.storeOnce;
  @override
  Store get store => _s;
  @override
  Map<int, MultiTile> get tiles => _tiles;
  @override
  int get soundSlot => _sound;
  @override
  bool get gone => _gone;
  @override
  void setSound(int slot) => _setSound(slot);
  @override
  void say(String text) => _say(text);
  final _tiles = <int, MultiTile>{};
  int _count = 2;
  int _sound = 0;
  bool _booted = false;
  String? _lastAdd;
  String? _note;
  Timer? _noteOff;
  bool _gone = false;
  late final MultiWatch _watch;
  late final Duration? _hideAfter = _s.playerPrefs.hideAfter;

  // The tile filling Multi, the full screen, and the sound tile's level.
  int? _big;
  bool _full = false;
  bool _wasFull = false;
  double _level = 100;
  double _heard = 100;
  Timer? _guideLook;

  // Adding tiles awaits a dialog and an engine, so requests run one at a time.
  Future<void> _queue = Future.value();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final add = _addQuery();
    if (!_booted) {
      _booted = true;
      _watch = MultiWatch(_s, () => [for (final t in _tiles.values.where((t) => !t.away)) (t.source, t.engine)], _say);
      _guideLook = Timer.periodic(const Duration(minutes: 1), (_) => _readNow());
      _lastAdd = add;
      _run(() async {
        await _restore();
        if (add != null) await _addList(add);
        if (mounted && _s.pref(followPref) == '1') startFollow();
      });
    } else if (add != _lastAdd) {
      _lastAdd = add;
      if (add != null) _run(() => _addList(add));
    }
  }

  /// The Multi route stays mounted between visits, so this also fires when only
  /// the query changes. Outside a router there is no query to read.
  String? _addQuery() {
    if (GoRouter.maybeOf(context) == null) return null;
    final add = GoRouterState.of(context).uri.queryParameters['add'];
    return add == null || add.isEmpty ? null : add;
  }

  void _run(Future<void> Function() job) => _queue = _queue.then((_) => _gone ? null : job()).catchError((Object _) {});

  Future<void> _restore() async {
    final m = _s.loadMulti();
    if (_layouts.containsKey(m.layout)) _count = m.layout!;
    _sound = m.sound;
    for (final t in m.tiles.entries) {
      if (t.key < _count && _s.item(t.value) != null) await _place(t.key, PickedChannel(t.value), save: false);
    }
    // The first tile takes the sound while it is alone, so the choice goes back here.
    if (mounted && _tiles.isNotEmpty) _setSound(_tiles.containsKey(m.sound) ? m.sound : _tiles.keys.first);
  }

  /// `?add=` holds channel ids and game ids. Both contain ':', so each is looked
  /// up rather than told apart by its shape.
  Future<void> _addList(String list) async {
    final picks = <PickedChannel>[];
    final missed = <String>[];
    for (final id in list.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty)) {
      if (_s.item(id) != null) {
        picks.add(PickedChannel(id));
        continue;
      }
      final g = _s.gameRow(id);
      if (g == null) continue;
      final feeds = _s.scout.feeds(g);
      if (feeds.isEmpty) {
        missed.add(gameTitle(g, short: true));
      } else {
        picks.add(PickedChannel(feeds.first.id, '${feeds.first.certainty}: ${feeds.first.why}'));
      }
    }
    final fresh = picks.where((p) => !_tiles.values.any((t) => t.id == p.id)).toList();
    if (missed.isNotEmpty) _say('No channel found for ${missed.join(', ')}');
    if (fresh.isEmpty) return _clearQuery();
    if (!await _withinLimit(fresh.map((p) => p.id).toList())) return _clearQuery();
    final room = _maxTiles - _tiles.length;
    if (fresh.length > room) _say('Multi holds $_maxTiles tiles, so ${fresh.length - room} were left out.');
    final take = fresh.take(room).toList();
    _grow(_tiles.length + take.length);
    for (final p in take) {
      final slot = _freeSlot();
      if (slot != null) await _place(slot, p);
    }
    _clearQuery();
  }

  void _clearQuery() {
    _lastAdd = null;
    if (mounted && GoRouter.maybeOf(context) != null) context.go('/multiview');
  }

  void _grow(int need) {
    if (need <= _count) return;
    final fit = _layouts.keys.where((n) => n >= need).firstOrNull ?? _maxTiles;
    if (mounted) setState(() => _count = fit);
  }

  int? _freeSlot() {
    for (var i = 0; i < _count; i++) {
      if (!_tiles.containsKey(i)) return i;
    }
    return null;
  }

  void _say(String text) {
    _noteOff?.cancel();
    if (mounted) setState(() => _note = text);
    _noteOff = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _note = null);
    });
  }

  /// Asks first when these channels would pass a source's stream limit. A
  /// running recording holds a connection too. `replacing` frees its slot. A
  /// limit of one, or one learned here, is offered as a try, not a warning.
  Future<bool> _withinLimit(List<String> ids, {int? replacing}) async {
    final want = <int, int>{};
    for (final id in ids) {
      final src = _s.item(id)?['source_id'] as int?;
      if (src != null) want[src] = (want[src] ?? 0) + 1;
    }
    for (final w in want.entries) {
      final limit = _s.multiLimit(w.key);
      if (limit == null || limit <= 0) continue;
      final used = _tiles.entries.where((t) => t.key != replacing && t.value.source == w.key).length + _s.recordingsOn(w.key);
      final total = used + w.value;
      if (total <= limit || !mounted) continue;
      final tryIt = !_s.limitByHand(w.key) && (limit == 1 || (_s.workedLimit(w.key) ?? 0) >= limit);
      if (!await askPastLimit(context, name: _s.sourceName(w.key), limit: limit, total: total, tryIt: tryIt)) return false;
    }
    return true;
  }

  Future<void> _pick(int slot) async {
    final near = _tiles[slot]?.id ?? _tiles[_sound]?.id ?? _tiles.values.firstOrNull?.id;
    final r = await showDialog<PickedChannel>(context: context, builder: (_) => ChannelPicker(store: _s, near: near));
    if (r == null || !mounted) return;
    _run(() async {
      if (await _withinLimit([r.id], replacing: slot)) await _place(slot, r);
    });
  }

  Future<void> _place(int slot, PickedChannel pick, {bool save = true}) async {
    final pl = await _s.playChannel(pick.id);
    final src = _s.item(pick.id)?['source_id'] as int?;
    if (pl == null || src == null || !mounted) return;
    final old = _tiles.remove(slot);
    final loud = slot == _sound || _tiles.isEmpty;
    final e = Engine(muted: !loud, tile: true);
    final t = MultiTile(e, pick.id, pl.title, src, pick.why)..now = _nowOn(pick.id);
    e.fallback = _fallback(t);
    setState(() {
      _tiles[slot] = t;
      if (loud) _sound = slot;
    });
    if (save) _save();
    if (loud && _level != 100) unawaited(e.player.setVolume(_level));
    await old?.engine.dispose();
    await e.play(pl);
  }

  /// Another feed when this one keeps failing, never one already tried.
  Future<Playable?> Function() _fallback(MultiTile t) {
    final tried = {t.id};
    return () async {
      final next = await _s.fallbackFeed(t.id, tried);
      if (next != null && mounted) {
        setState(() {
          t
            ..id = next.itemId!
            ..why = 'Switched feed: the last one stopped responding'
            ..now = _nowOn(next.itemId!)
            ..gameId = null
            ..mappedAt = null;
        });
      }
      return next;
    };
  }

  String? _nowOn(String id) => _s.channel(id)?['now_title'] as String?;

  void _readNow() {
    if (!mounted || _tiles.isEmpty) return;
    setState(() {
      for (final t in _tiles.values) {
        t.now = _nowOn(t.id);
      }
    });
  }

  void _setSound(int slot) {
    if (!_tiles.containsKey(slot)) return;
    setState(() => _sound = slot);
    _tiles.forEach((k, t) {
      if (!t.away) t.engine.player.setVolume(k == slot ? _level : 0);
    });
    _save();
  }

  /// The user's own choice of sound, which always outranks following.
  void _chooseSound(int slot) {
    if (follow != null && _tiles.containsKey(slot)) {
      follow!.manual(DateTime.now());
      _say('Following pauses for 2 minutes.');
    }
    _setSound(slot);
  }

  void _setLevel(double v) {
    setState(() => _level = v);
    if (v > 0) _heard = v;
    final t = _tiles[_sound];
    if (t != null && !t.away) t.engine.player.setVolume(v);
  }

  /// One tile fills Multi and the rest play on in a row under it. Null goes back
  /// to the grid. The sound follows the big tile, as a choice of its own.
  void _maximize(int? slot) {
    if (slot != null && !_tiles.containsKey(slot)) return;
    setState(() => _big = slot);
    if (slot != null && slot != _sound) _chooseSound(slot);
  }

  void _bigKey() => _maximize(_big != null ? null : (_tiles.containsKey(_sound) ? _sound : _tiles.keys.firstOrNull));

  /// Only the tiles, over the whole screen: no header, menu or window bar. On a
  /// TV the bar along the top goes too.
  Future<void> _setFull(bool on) async {
    if (on == _full) return;
    setState(() => _full = on);
    multiAlone.value = on;
    try {
      if (isTv || !hasWindow) return;
      if (on) _wasFull = await windowManager.isFullScreen();
      if (!_wasFull) await windowManager.setFullScreen(on);
    } catch (_) {
      // No window to change, as in a test. The tiles still fill the page.
    }
  }

  void _escape() => _big != null ? _maximize(null) : _setFull(false);

  void _reload(MultiTile t) {
    final p = t.engine.current;
    unawaited(p == null ? t.engine.retry() : t.engine.play(p, fresh: true));
  }

  /// The full player takes this tile's stream as it plays, so it opens with no
  /// new connection. The other tiles play on underneath, quiet, and the stream
  /// comes back to its tile when the player closes.
  Future<void> _toPlayer(int slot) async {
    final t = _tiles[slot];
    if (t == null || t.away) return;
    if (t.engine.current == null) return _say('This tile is not playing, so there is nothing to open. Reload it first.');
    setState(() => t.away = true);
    for (final o in _tiles.values) {
      if (o != t) unawaited(o.engine.player.setVolume(0));
    }
    final back = await playGame(context, t.id, t.title, const [], warm: t.engine);
    takeQuietReturn();
    final e = back == null ? null : takeHandedBack(back);
    if (!mounted || _tiles[slot] != t) return unawaited(e?.dispose());
    if (e == null) {
      // The player closed the stream, so the tile opens it again.
      _tiles.remove(slot);
      await _place(slot, PickedChannel(back ?? t.id, t.why));
    } else {
      setState(() {
        t.away = false;
        if (back != t.id) {
          t
            ..id = back!
            ..title = e.current?.title ?? t.title
            ..now = _nowOn(back)
            ..why = null;
        }
      });
      e.fallback = _fallback(t);
      _save();
    }
    if (mounted) _setSound(_sound);
  }

  Future<void> _clear(int slot) async {
    final t = _tiles.remove(slot);
    if (_big == slot) _big = null;
    if (slot == _sound && _tiles.isNotEmpty) {
      _setSound(_tiles.keys.first);
    }
    setState(() {});
    _save();
    if (t?.away == false) await t?.engine.dispose();
  }

  void _swap(int a, int b) {
    if (a == b) return;
    setState(() {
      final ta = _tiles.remove(a);
      final tb = _tiles.remove(b);
      if (ta != null) _tiles[b] = ta;
      if (tb != null) _tiles[a] = tb;
      if (_sound == a) {
        _sound = b;
      } else if (_sound == b) {
        _sound = a;
      }
    });
    _save();
  }

  /// Shrinking must not leave streams running out of sight: tiles slide into
  /// free slots first, and whatever still does not fit is closed.
  Future<void> _setLayout(int n) async {
    final kept = _tiles.keys.toList()..sort();
    final moved = <int, MultiTile>{};
    final gone = <MultiTile>[];
    var sound = 0;
    for (final (i, slot) in kept.indexed) {
      if (i < n) {
        moved[i] = _tiles[slot]!;
        if (slot == _sound) sound = i;
      } else {
        gone.add(_tiles[slot]!);
      }
    }
    setState(() {
      _count = n;
      _big = null;
      _tiles
        ..clear()
        ..addAll(moved);
      _sound = sound;
    });
    if (gone.isNotEmpty) _setSound(sound);
    _save();
    for (final t in gone.where((t) => !t.away)) {
      await t.engine.dispose();
    }
  }

  void _nextLayout() {
    final keys = _layouts.keys.toList();
    _setLayout(keys[(keys.indexOf(_count) + 1) % keys.length]);
  }

  void _save() => _s.saveMulti(_count, _sound, {for (final t in _tiles.entries) t.key: t.value.id});

  @override
  void dispose() {
    _gone = true;
    if (_booted) _watch.dispose();
    _noteOff?.cancel();
    stopFollowTimers();
    _guideLook?.cancel();
    if (_full) {
      multiAlone.value = false;
      if (!_wasFull) windowManager.setFullScreen(false).catchError((Object _) {});
    }
    // A stream in the full player is the player's to close.
    for (final t in _tiles.values.where((t) => !t.away)) {
      t.engine.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = _s.multiRoom();
    final hint = isTv ? 'OK picks the sound, Down reaches its keys. Hold OK for more.' : 'L changes layout, Ctrl+1-9 picks sound, M fills Multi, F full screen.';
    return TvBackScope(
      active: _big != null,
      onBack: () => _maximize(null),
      child: CallbackShortcuts(
        bindings: {
          ...keyBindings(_s.keys, {Cmd.layout: _nextLayout, Cmd.maximize: _bigKey, Cmd.fullscreen: () => _setFull(!_full), if (_big != null || _full) Cmd.back: _escape}),
          for (final (i, k) in _digits.indexed) SingleActivator(k, control: true): () => _chooseSound(i),
        },
        child: Focus(
          autofocus: !isTv,
          canRequestFocus: !isTv,
          child: ColoredBox(
            color: _full ? Colors.black : Colors.transparent,
            child: Padding(
              padding: _full ? EdgeInsets.zero : const EdgeInsets.fromLTRB(28, 8, 28, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!_full) ...[
                    MultiHeader(
                      layouts: _layouts.keys,
                      count: _count,
                      onLayout: _setLayout,
                      line: _note ?? (follow != null ? followLine : '${room.line(_count)} $hint'),
                      note: _note != null,
                      follow: follow != null,
                      offerFollow: _tiles.length > 1 && _s.sportsEnabled,
                      onFollow: toggleFollow,
                      onFull: _tiles.isEmpty ? null : () => _setFull(true),
                    ),
                    const SizedBox(height: 14),
                  ],
                  // A Samsung TV plays one tile, so there is nothing to try there.
                  if (!_full && room.worthTrying && _maxTiles > 1 && _tiles.length < 2) ...[const MultiTryNote(), const SizedBox(height: 12)],
                  Expanded(
                    child: MultiArea(count: _count, cols: _layouts[_count]!, big: _big, filled: _tiles.keys.toList()..sort(), gap: _full ? 4 : 10, slot: _slot),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _slot(int i, TileSize size, double w, double h) {
    final t = _tiles[i];
    if (t == null) return _empty(i);
    final tile = _tile(i, t, size);
    return size != TileSize.grid ? tile : MultiDragSlot(slot: i, title: t.title, width: w, onSwap: _swap, child: tile);
  }

  // The same widget wherever the tile is drawn, so moving it between the grid,
  // the big place and the row keeps its picture with no reconnect.
  Widget _tile(int i, MultiTile t, TileSize size) {
    if (t.away) return Card0(child: Center(child: Text('Playing in the full player', textAlign: TextAlign.center, style: ts(14, c: Ink0.dim))));
    return MultiTileView(
      key: GlobalObjectKey(t.engine),
      title: t.title,
      now: t.now,
      why: t.why,
      moment: t.moment,
      loud: i == _sound,
      level: _level,
      size: size,
      // In the grid the keys stay while the mouse is over a tile; full screen hides them like the player.
      hideAfter: _full ? _hideAfter : null,
      stopped: () => _watch.problemOf(t.engine) != null,
      picture: t.engine.player.view(),
      note: TileNote(t.engine, _watch, onRemove: () => _clear(i)),
      acts: TileActs(
        sound: () => _chooseSound(i),
        mute: () => _setLevel(_level > 0 ? 0 : _heard),
        level: _setLevel,
        change: () => _pick(i),
        close: () => _clear(i),
        reload: () => _reload(t),
        full: () => _setFull(!_full),
        isFull: _full,
        big: () => _maximize(size == TileSize.big ? null : i),
        move: _count > 1 ? () => _swap(i, (i + 1) % _count) : null,
        player: () => _toPlayer(i),
      ),
    );
  }

  Widget _empty(int i) => Card0(
    onTap: () => _pick(i),
    child: Center(child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.add_rounded, color: Ink0.dim), const SizedBox(width: 8), Text('Add a channel', style: ts(15, w: FontWeight.w500, c: Ink0.dim))])),
  );
}

const _digits = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];
