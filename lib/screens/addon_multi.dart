import 'dart:async';

import 'package:flutter/material.dart';

import '../core/addons/streams.dart';
import '../core/addons/watch_streams.dart';
import '../core/brain/addon_events.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../core/engine.dart';
import '../core/store.dart';
import '../ui/look.dart';
import 'sports_days.dart' show dayOnly;

// Multi for the addons' games, as the phone's (the owner, 2026-12-06): Sports' round orange key opens it with two
// places saying + Add a game; one pressed lists the games on now, and the one picked plays its addon's best stream.
// Up to four; one has the sound (click), one fills it (double click), right click reloads or takes one out.

const _orange = Color(0xFFFF6A3D);
const _most = 4;
const _stackedPref = 'multi.stacked';

class _Tile {
  _Tile(this.label, this.url) : engine = Engine(muted: true, tile: true);
  final String label;
  final String url;
  final Engine engine;
}

/// The round orange key at the top of Sports.
class AddonMultiKey extends StatelessWidget {
  const AddonMultiKey({super.key, this.before});

  /// Told first, so a preview lets go of its stream.
  final VoidCallback? before;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Multi: several games at once',
    // as the other keys at rest, orange under the mouse (the owner, 2026-12-07: too strong)
    child: Material(
      color: Ink0.panel,
      shape: const CircleBorder(side: BorderSide(color: Color(0x33FFFFFF))),
      child: InkWell(
        customBorder: const CircleBorder(),
        hoverColor: _orange,
        onTap: () {
          before?.call();
          Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const AddonMultiScreen()));
        },
        child: const SizedBox(width: 38, height: 38, child: Icon(Icons.grid_view_rounded, size: 19, color: Colors.white)),
      ),
    ),
  );
}

class AddonMultiScreen extends StatefulWidget {
  const AddonMultiScreen({super.key});
  @override
  State<AddonMultiScreen> createState() => _AddonMultiScreenState();
}

class _AddonMultiScreenState extends State<AddonMultiScreen> {
  final _tiles = <_Tile>[];
  int _sound = 0;
  int? _big;
  String? _note;
  Timer? _noteOff;

  /// Edges, names and keys show after the mouse or a key, and go 3 s after the last one, as on the TV (the owner,
  /// 2026-12-07).
  bool _chrome = true;
  Timer? _chromeOff;

  @override
  void initState() {
    super.initState();
    _wake();
  }

  void _wake() {
    _chromeOff?.cancel();
    if (!_chrome && mounted) setState(() => _chrome = true);
    _chromeOff = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _chrome = false);
    });
  }

  @override
  void dispose() {
    _chromeOff?.cancel();
    _noteOff?.cancel();
    for (final t in _tiles) {
      unawaited(t.engine.dispose());
    }
    super.dispose();
  }

  void _say(String text) {
    _noteOff?.cancel();
    setState(() => _note = text);
    _noteOff = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _note = null);
    });
  }

  void _volumes() {
    for (final (k, t) in _tiles.indexed) {
      unawaited(t.engine.player.setVolume(k == _sound ? 100 : 0));
    }
  }

  /// The games on now; one picked: its addon's best stream not in yet plays here.
  Future<void> _add() async {
    final s = context.storeOnce;
    // a game in already isn't offered again (the owner, 2026-12-07)
    final live = [
      for (final x in s.dayBoard(dayOnly(DateTime.now())).live)
        if (!_tiles.any((t) => t.label == '${x['home'] ?? ''} v ${x['away'] ?? ''}')) x,
    ];
    final g = await showDialog<Row0>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Ink0.panel,
        title: Text('Add a game on now', style: ts(18, w: FontWeight.w800)),
        content: SizedBox(
          width: 460,
          child: live.isEmpty
              ? Text('No game on right now.', style: ts(14, c: Ink0.dim))
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final x in live)
                      ListTile(
                        title: Text('${x['home'] ?? ''} v ${x['away'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${x['league'] ?? ''}', style: ts(12.5, c: Ink0.dim)),
                        trailing: const Icon(Icons.add_rounded, color: _orange),
                        onTap: () => Navigator.pop(c, x),
                      ),
                  ],
                ),
        ),
      ),
    );
    if (g == null || !mounted) return;
    final name = '${g['home'] ?? ''} v ${g['away'] ?? ''}';
    _say('Finding $name in your addons…');
    final evs = await addonEventsFor(
      s,
      home: '${g['home'] ?? ''}',
      away: '${g['away'] ?? ''}',
      homeShort: '${g['home_short'] ?? ''}',
      awayShort: '${g['away_short'] ?? ''}',
    );
    String? url;
    for (final e in evs) {
      final got = <WatchStream>[];
      await s.loadStreams(e.meta.type, e.meta.id, (groups) {
        got
          ..clear()
          ..addAll([for (final gr in groups) ...gr.streams]);
      });
      for (final w in got) {
        if (w.playable && !w.needsTorrent && !w.junk && !_tiles.any((t) => t.url == w.url)) {
          url = w.url;
          break;
        }
      }
      if (url != null) break;
    }
    if (!mounted) return;
    if (url == null) return _say('Your addons have nothing for $name.');
    if (_tiles.any((t) => t.label == name) || _tiles.length >= _most) return;
    final t = _Tile(name, url);
    setState(() {
      _tiles.add(t);
      if (_tiles.length == 1) _sound = 0;
      _note = null;
    });
    _volumes();
    await t.engine.play(Playable(url, true, name));
  }

  Future<void> _menu(int k, Offset at) async {
    final pick = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      items: const [
        PopupMenuItem(value: 'reload', child: Text('Reload')),
        PopupMenuItem(value: 'out', child: Text('Take out of Multi')),
      ],
    );
    if (!mounted || k >= _tiles.length) return;
    final t = _tiles[k];
    if (pick == 'reload') unawaited(t.engine.play(Playable(t.url, true, t.label), fresh: true));
    if (pick == 'out') {
      setState(() {
        _tiles.removeAt(k);
        if (_sound >= _tiles.length) _sound = 0;
        _big = null;
      });
      _volumes();
      unawaited(t.engine.dispose());
    }
  }

  Widget _tile(int k) {
    final t = _tiles[k];
    final on = k == _sound;
    return GestureDetector(
      onTap: () {
        setState(() => _sound = k);
        _volumes();
      },
      onDoubleTap: () => setState(() => _big = _big == null ? k : null),
      onSecondaryTapDown: (d) => _menu(k, d.globalPosition),
      onLongPressStart: (d) => _menu(k, d.globalPosition),
      child: Container(
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.black,
          border: Border.all(color: _chrome && on && _tiles.length > 1 ? _orange : Colors.transparent, width: 3),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            t.engine.player.view(),
            if (_chrome)
              Positioned(
                left: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(8)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(on ? Icons.volume_up_rounded : Icons.volume_off_rounded, size: 14, color: on ? _orange : Colors.white70),
                      const SizedBox(width: 6),
                      Text(t.label, style: ts(12, w: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Two one above the other (kept); off where there's no store (a test).
  bool get _stacked {
    try {
      return context.storeOnce.pref(_stackedPref) == '1';
    } catch (_) {
      return false;
    }
  }

  Widget _key(IconData i, String text, VoidCallback tap) => Material(
    color: const Color(0xCC000000),
    shape: StadiumBorder(side: BorderSide(color: _orange.withValues(alpha: 0.7))),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: tap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(i, size: 16, color: _orange),
            const SizedBox(width: 6),
            Text(text, style: ts(13, w: FontWeight.w800)),
          ],
        ),
      ),
    ),
  );

  Widget _place() => _tiles.length >= _most
      ? const SizedBox.shrink()
      : GestureDetector(
          onTap: _add,
          child: Container(
            margin: const EdgeInsets.all(2),
            decoration: const BoxDecoration(color: Color(0xFF111114)),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.add_circle_outline_rounded, size: 44, color: _orange),
                  const SizedBox(height: 8),
                  Text('Add a game', style: ts(15, w: FontWeight.w800)),
                ],
              ),
            ),
          ),
        );

  Widget _row(List<Widget> two) => Expanded(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final w in two) Expanded(child: w)],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final n = _tiles.length;
    final Widget grid;
    if (_big != null && _big! < n) {
      grid = _tile(_big!);
    } else if (n <= 2) {
      // two places: side by side, or one above the other (the owner, 2026-12-07); a third from Add a game at the top
      final stacked = _stacked;
      grid = Flex(
        direction: stacked ? Axis.vertical : Axis.horizontal,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: n > 0 ? _tile(0) : _place()),
          Expanded(child: n > 1 ? _tile(1) : _place()),
        ],
      );
    } else {
      grid = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row([_tile(0), _tile(1)]),
          _row([n > 2 ? _tile(2) : _place(), n > 3 ? _tile(3) : _place()]),
        ],
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: (_, _) {
          _wake();
          return KeyEventResult.ignored;
        },
        child: Listener(
          onPointerHover: (_) => _wake(),
          onPointerDown: (_) => _wake(),
          child: Stack(
            children: [
              Positioned.fill(child: grid),
              if (_chrome)
                Positioned(
                  left: 12,
                  top: 12,
                  child: Material(
                    color: const Color(0xB3000000),
                    shape: const CircleBorder(),
                    child: IconButton(tooltip: 'Back', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_back_rounded)),
                  ),
                ),
              if (_chrome && _big == null)
                Positioned(
                  top: 12,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (n >= 2 && n < _most) _key(Icons.add_rounded, 'Add a game', _add),
                        if (n <= 2) ...[
                          const SizedBox(width: 8),
                          _key(_stacked ? Icons.view_column_rounded : Icons.view_agenda_rounded, _stacked ? 'Side by side' : 'One above the other', () {
                            context.storeOnce.setPref(_stackedPref, _stacked ? '0' : '1');
                            setState(() {});
                          }),
                        ],
                      ],
                    ),
                  ),
                ),
              if (_chrome)
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(18)),
                    child: Text(
                      _big != null ? 'Double click: back to all' : 'Click: its sound · Double click: big · Right click: reload or take out',
                      style: ts(12, c: Ink0.dim),
                    ),
                  ),
                ),
              if (_note != null)
                Positioned(
                  bottom: 24,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: Ink0.panel,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _orange.withValues(alpha: 0.5)),
                      ),
                      child: Text(_note!, style: ts(14, w: FontWeight.w600)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
