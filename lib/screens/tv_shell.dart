import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:window_manager/window_manager.dart';

import '../core/data/profile_data.dart';
import '../core/tv_box.dart';
import '../ui/logo.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'multi_layout.dart' show multiAlone;
import 'profiles.dart';
import 'source_page.dart' show askFirst;
import 'watch/watch_app_tile.dart';

/// The rail's width: each place with its icon and, under it, its name, always
/// (the owner's call, 2026-11-08). Slim, so the page keeps its room.
const tvRailW = 96.0;

/// The same width while focus is on it: the rail no longer widens, and the
/// page dims beside it so it is clear focus is on the rail.
const tvRailOpenW = tvRailW;

// Room around each key for the ring focus draws outside it, and its slight growth.
const _ringRoom = 6.0;

// Pages keep a desktop gutter inside the safe area. This takes it back on the
// right, so they use the width of the screen.
const _pageIn = 22.0;

/// The shell on a TV: a rail of places down the left, and the page beside it
/// with the screen's full height (the owner's call, 2026-11-06, replacing the
/// bar along the top), each place named (2026-11-08). Left from the page's left
/// edge reaches the rail; Right goes back to where focus left the page.
class TvShell extends StatefulWidget {
  const TvShell({super.key, required this.path, required this.nav, required this.backdrop, required this.child});
  final String path;
  final List<(String, List<(String, String, IconData, IconData)>)> nav;
  final Widget backdrop;
  final Widget child;
  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> {
  final _bar = FocusScopeNode(debugLabel: 'tv bar');
  final _main = FocusScopeNode(debugLabel: 'tv main');
  final _tabs = <String, FocusNode>{};
  bool _asking = false;
  String _last = '/home';

  // The rail widens while it holds focus.
  bool _open = false;
  void _railFocus() {
    if (_bar.hasFocus != _open && mounted) setState(() => _open = _bar.hasFocus);
  }

  @override
  void initState() {
    super.initState();
    _bar.addListener(_railFocus);
    tvNav
      ..toBar = _toBar
      ..toContent = _toMain
      ..back = _back;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _toMain();
    });
  }

  @override
  void dispose() {
    _reclaim?.cancel();
    _bar.removeListener(_railFocus);
    _bar.dispose();
    _main.dispose();
    for (final n in _tabs.values) {
      n.dispose();
    }
    // Only if still ours: Movies & Shows may already have set its own.
    if (tvNav.back == _back) {
      tvNav
        ..toBar = null
        ..toContent = null
        ..back = null;
    }
    super.dispose();
  }

  FocusNode _tab(String path) => _tabs[path] ??= FocusNode(debugLabel: 'tv tab $path');

  String get _current => [for (final g in widget.nav) ...g.$2.map((n) => n.$1), '/apps', '/settings', '/search'].where(widget.path.startsWith).firstOrNull ?? _last;

  // Before a source or a profile there is nowhere for the bar to go.
  bool get _bare {
    final s = context.storeOnce;
    return s.needsProfilePick || !s.hasSource;
  }

  void _toBar() {
    if (_bare) return;
    _tab(_last = _current).requestFocus();
  }

  // Set while focus has just been handed back from a part with its own frame.
  DateTime? _heldUntil;
  Timer? _reclaim;

  void _toMain() {
    // Coming back from a part with its own frame lands on its tab, once.
    final back = tvNav.returnTab;
    if (back != null && !_bare) {
      tvNav.returnTab = null;
      _heldUntil = DateTime.now().add(const Duration(milliseconds: 600));
      _tab(_last = back).requestFocus();
      // The new page's route takes focus as it settles in; the tab takes it back.
      _reclaim?.cancel();
      _reclaim = Timer(const Duration(milliseconds: 250), () {
        if (mounted && !_bar.hasFocus) _tab(back).requestFocus();
      });
      return;
    }
    // The frame that left lets go of its focus a moment later, and the page
    // asks for it then. The tab keeps it.
    final held = _heldUntil;
    if (held != null && DateTime.now().isBefore(held) && _bar.hasFocus) return;
    _main.requestFocus();
  }

  // Pages change on OK, not as focus passes, so crossing the bar loads nothing.
  void _go(String path) {
    context.go(path);
    // The next frame holds the new page, and focus moves into it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _toMain();
    });
  }

  void _back() {
    final at = FocusManager.instance.primaryFocus?.context;
    final router = at == null ? null : GoRouter.maybeOf(at);
    if (_bare) {
      _askToLeave();
    } else if (_bar.hasFocus) {
      // Home opens on its own first button, ready to use.
      _current == '/home' ? _askToLeave() : _go('/home');
    } else if (router != null && router.canPop()) {
      router.pop();
    } else {
      _toBar();
    }
  }

  Future<void> _askToLeave() async {
    if (_asking) return;
    _asking = true;
    final leave = await askFirst(context, 'Leave Vesper?', 'Anything recording stops when Vesper closes.', 'Leave');
    _asking = false;
    if (!leave) return;
    if (hasWindow) {
      await windowManager.close();
    } else {
      await SystemNavigator.pop();
    }
  }

  // Whatever a page can't move to, a scroll or the rail can.
  void _move(DirectionalFocusIntent i) {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || tvMove(node, i.direction)) return;
    final c = node.context;
    if (c != null && tvScrollOn(c, i.direction)) return;
    if (i.direction == TraversalDirection.left) _toBar();
  }

  void _moveBar(DirectionalFocusIntent i) {
    if (i.direction == TraversalDirection.right) return _main.requestFocus();
    if (i.direction != TraversalDirection.left) FocusManager.instance.primaryFocus?.focusInDirection(i.direction);
  }

  Widget _key(String path, String label, IconData icon, IconData lit) {
    final on = widget.path.startsWith(path);
    return TvRailKey(label: label, icon: Icon(on ? lit : icon, size: 22), node: _tab(path), on: on, open: true, onTap: () => _go(path));
  }

  Widget _rail() {
    final store = context.store;
    final stage = store.stage;
    return Actions(
      actions: {DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: (i) {
        _moveBar(i);
        return null;
      })},
      child: FocusScope(
        node: _bar,
        child: AnimatedContainer(
          key: const ValueKey('tv rail'),
          duration: motion(context, quick),
          curve: ease,
          width: _open ? tvRailOpenW : tvRailW,
          padding: EdgeInsets.fromLTRB(8, tvSafe.top, 8, tvSafe.bottom),
          decoration: BoxDecoration(
            color: _open ? const Color(0xF5070E18) : const Color(0xD9070E18),
            border: const Border(right: BorderSide(color: Color(0x12FFFFFF))),
            boxShadow: _open ? const [BoxShadow(color: Color(0x80000000), blurRadius: 32)] : null,
          ),
          // The width moves under the keys, so they never wrap mid-way.
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: 0,
            maxWidth: tvRailOpenW - 16,
            child: SizedBox(
              width: tvRailW - 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 2, 0, 14),
                    child: const Center(child: VesperLogo(height: 30, words: false)),
                  ),
                  // Movies & Shows is its own app, first in the rail. ADR 0016.
                  Padding(padding: const EdgeInsets.symmetric(horizontal: _ringRoom), child: WatchTvTile(node: _tab('/watch'), open: true, onTap: () => _go('/watch'))),
                  const SizedBox(height: 10),
                  // One list, Search first and Settings right after the last
                  // place, so neither is a long way down (the owner's call,
                  // 2026-11-06). Scrolls rather than overflows.
                  Expanded(
                    // Room inside the list for the gold ring around a lit key, which
                    // would be cut at the list's edge.
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: _ringRoom, vertical: _ringRoom),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _key('/search', 'Search', Icons.search_rounded, Icons.search_rounded),
                          for (final g in widget.nav)
                            for (final n in g.$2) _key(n.$1, n.$2, n.$3, n.$4),
                          // The box's other apps, while Vesper is its home screen.
                          ValueListenableBuilder(
                            valueListenable: tvBox.state,
                            builder: (_, b, _) => b?.home ?? false ? _key('/apps', 'Apps', Icons.apps_rounded, Icons.apps_rounded) : const SizedBox.shrink(),
                          ),
                          _key('/settings', 'Settings', Icons.settings_outlined, Icons.settings_rounded),
                        ],
                      ),
                    ),
                  ),
                  if (stage != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(stage, maxLines: 3, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: ts(11, c: Ink0.dim)),
                    ),
                  const Center(child: ProfileButton(compact: true)),
                  const Padding(padding: EdgeInsets.only(top: 10), child: Center(child: _Clock())),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final pick = store.needsProfilePick;
    final source = pick || !store.hasSource;
    // Multi in full screen has the whole screen: no rail, no margins.
    return ValueListenableBuilder(valueListenable: multiAlone, builder: (_, alone, _) {
    final bare = source || alone;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: widget.backdrop),
          Positioned.fill(
            left: alone ? 0 : (bare ? tvSafe.left - _pageIn : tvRailW),
            top: alone ? 0 : tvSafe.top,
            right: alone ? 0 : tvSafe.right - _pageIn,
            bottom: alone ? 0 : tvSafe.bottom,
            child: Actions(
              actions: {DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: (i) {
                _move(i);
                return null;
              })},
              child: FocusScope(node: _main, child: pick ? const ProfileGate() : widget.child),
            ),
          ),
          // What scrolls up past the page's top fades out at the screen's edge
          // rather than being cut.
          if (!bare)
            Positioned(
              left: tvRailW,
              right: 0,
              top: 0,
              height: tvSafe.top + 14,
              child: const IgnorePointer(
                child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF2040A12), Color(0x00040A12)]))),
              ),
            ),
          // The page dims behind the open rail.
          if (!bare)
            Positioned.fill(
              left: tvRailW,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _open ? 1 : 0,
                  duration: motion(context, quick),
                  child: const ColoredBox(color: Color(0x8C000000)),
                ),
              ),
            ),
          if (!bare) Positioned(left: 0, top: 0, bottom: 0, child: _rail()),
        ],
      ),
    );
    });
  }
}

/// One place in the rail: its icon, and its name under it while [open]. The
/// page you are on keeps a soft pill, and focus turns it white, the strongest
/// thing on a dark screen.
class TvRailKey extends StatefulWidget {
  const TvRailKey({super.key, required this.label, required this.icon, required this.node, required this.on, required this.open, required this.onTap});
  final String label;

  /// An [Icon] takes the key's color; anything else keeps its own.
  final Widget icon;
  final FocusNode node;
  final bool on;
  final bool open;
  final VoidCallback onTap;
  @override
  State<TvRailKey> createState() => _TvRailKeyState();
}

class _TvRailKeyState extends State<TvRailKey> {
  bool _focus = false;
  @override
  Widget build(BuildContext context) {
    final fg = _focus ? Ink0.bg : (widget.on ? Ink0.text : Ink0.dim);
    return Padding(
      // Tier 2: 2 between keys, so Apps fits above Settings at 1080 without scrolling.
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        label: widget.label,
        selected: widget.on,
        child: Card0(
          focusNode: widget.node,
          onFocus: (v) => setState(() => _focus = v),
          onTap: widget.onTap,
          radius: 14,
          color: _focus ? Ink0.text : (widget.on ? Ink0.raised : Colors.transparent),
          pad: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          // The icon, and its name under it, as TV home screens do.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconTheme.merge(data: IconThemeData(color: fg), child: SizedBox(width: 26, height: 22, child: Center(child: widget.icon))),
              if (widget.open) ...[
                const SizedBox(height: 4),
                Text(widget.label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: ts(11.5, w: FontWeight.w600, c: fg).copyWith(height: 1.15)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();
  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late final _tick = Timer.periodic(const Duration(seconds: 20), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(clock(DateTime.now().millisecondsSinceEpoch ~/ 1000), style: ts(13, c: Ink0.dim));
}
