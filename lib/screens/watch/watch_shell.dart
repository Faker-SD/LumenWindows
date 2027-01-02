
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/addons/watch_filter.dart';
import '../../core/data/look_data.dart' show LookData;
import '../../core/data/profile_data.dart';
import '../../core/data/watch_look_data.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import '../profiles.dart';
import '../window_keys.dart';
import 'watch_app_tile.dart';
import 'watch_filters.dart';
import 'watch_panel.dart';

/// The places in Movies & Shows. Library and Settings arrive in later phases.
const watchPlaces = [
  ('/watch', 'Home', Icons.home_outlined, Icons.home_rounded),
  ('/watch/search', 'Search', Icons.search_rounded, Icons.search_rounded),
  ('/watch/library', 'Library', Icons.bookmark_outline_rounded, Icons.bookmark_rounded),
  ('/watch/calendar', 'Calendar', Icons.calendar_month_outlined, Icons.calendar_month_rounded),
  ('/watch/sagas', 'Sagas', Icons.route_outlined, Icons.route_rounded),
  // Downloads keep files on a PC, so a TV leaves them out (ADR 0019).
  ('/watch/downloads', 'Downloads', Icons.download_outlined, Icons.download_rounded),
  ('/watch/settings', 'Settings', Icons.settings_outlined, Icons.settings_rounded),
];

/// Movies' tabs on a PC, along the top inside Lumen's frame. Its settings are in
/// Lumen's own Settings, under Movies (the owner's ask, 2026-12-02).
const watchPcTabs = [
  ('/watch', 'Home', Icons.home_outlined, Icons.home_rounded),
  ('/watch/search', 'Search', Icons.search_rounded, Icons.search_rounded),
  ('/watch/library', 'Library', Icons.bookmark_outline_rounded, Icons.bookmark_rounded),
  ('/watch/calendar', 'Calendar', Icons.calendar_month_outlined, Icons.calendar_month_rounded),
  ('/watch/sagas', 'Sagas', Icons.route_outlined, Icons.route_rounded),
  ('/watch/downloads', 'Downloads', Icons.download_outlined, Icons.download_rounded),
];

/// Where Back and Live TV lead: the rest of Vesper.
const watchLeaveTo = '/home';

String _placeOf(String path) {
  if (path.startsWith('/watch/addons')) return '/watch/settings';
  // a TV's rail has no room for it
  if (path.startsWith('/watch/saga')) return isTv ? '/watch' : '/watch/sagas';
  for (final p in watchPlaces.reversed) {
    if (p.$1 != '/watch' && path.startsWith(p.$1)) return p.$1;
  }
  return '/watch';
}

/// Movies & Shows' own frame. Opening it fades Vesper's look away: a left panel
/// that widens on hover on a PC, a slim rail on the left on a TV. Kids profiles are
/// sent back to Vesper's Home.
class WatchShell extends StatefulWidget {
  const WatchShell({super.key, required this.path, required this.child});
  final String path;
  final Widget child;
  @override
  State<WatchShell> createState() => _WatchShellState();
}

class _WatchShellState extends State<WatchShell> {
  final _rail = FocusScopeNode(debugLabel: 'watch rail');
  final _main = FocusScopeNode(debugLabel: 'watch main');
  final _tabs = <String, FocusNode>{};
  VoidCallback? _oldBack, _oldBar, _oldContent;
  // Home's and Search's filter choices last while this frame is open.
  final _homeFilter = ValueNotifier(WatchFilter.none);
  final _searchFilter = ValueNotifier(WatchFilter.none);

  @override
  void initState() {
    super.initState();
    if (isTv) {
      _oldBack = tvNav.back;
      _oldBar = tvNav.toBar;
      _oldContent = tvNav.toContent;
      tvNav
        ..back = _back
        ..toBar = _toRail
        ..toContent = _toMain;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _toMain();
      });
    }
  }

  @override
  void dispose() {
    // Only if they are still ours: the frame that replaces this one may already
    // have set its own.
    if (isTv && tvNav.back == _back) {
      tvNav
        ..back = _oldBack
        ..toBar = _oldBar
        ..toContent = _oldContent;
    }
    _rail.dispose();
    _main.dispose();
    _homeFilter.dispose();
    _searchFilter.dispose();
    for (final n in _tabs.values) {
      n.dispose();
    }
    super.dispose();
  }

  FocusNode _tab(String path) => _tabs[path] ??= FocusNode(debugLabel: 'watch rail tab $path');

  void _toRail() => _tab(_placeOf(widget.path)).requestFocus();
  void _toMain() => _main.requestFocus();

  void _go(String path) {
    context.go(path);
    if (isTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _toMain();
      });
    }
  }

  void _leave() {
    // On a TV, Vesper's bar comes back on this part's tab, so Left and Right carry on from here.
    if (isTv) tvNav.returnTab = '/watch';
    context.go(watchLeaveTo);
  }

  // Back steps out one level: a page opened over another, then the rail, then Vesper.
  void _back() {
    final at = FocusManager.instance.primaryFocus?.context;
    final router = at == null ? null : GoRouter.maybeOf(at);
    // Before a pick, Back hands over to Vesper's own picker, which asks before leaving.
    if (context.storeOnce.needsProfilePick) return context.go(watchLeaveTo);
    if (_rail.hasFocus) return _leave();
    if (router != null && router.canPop()) return router.pop();
    if (widget.path != '/watch' && widget.path.startsWith('/watch/title')) return _go('/watch');
    _toRail();
  }

  void _move(DirectionalFocusIntent i) {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || tvMove(node, i.direction)) return;
    final c = node.context;
    if (c != null && tvScrollOn(c, i.direction)) return;
    if (i.direction == TraversalDirection.left) _toRail();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    // Whoever opens Vesper picks a profile first, as in the rest of Vesper.
    final pick = store.needsProfilePick;
    if (!pick && store.kidsMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go(watchLeaveTo);
      });
      // Holding the page's focus until it goes, so a TV never has focus on nothing.
      return FocusScope(node: _main, child: const ColoredBox(color: W0.bg));
    }
    // shown at once, not faded up from black: Movies flashed dark each time it was opened (the owner, 2026-12-21)
    final page = pick ? const ProfileGate() : widget.child;
    return WatchFilterScope(
      home: _homeFilter,
      search: _searchFilter,
      child: Scaffold(backgroundColor: store.watchLook.background, body: isTv ? _tv(page, rail: !pick) : _pc(page, keys: !pick)),
    );
  }

  // On a PC, Lumen's own menu is at the left, so Movies has only its tabs, along the top.
  Widget _pc(Widget page, {required bool keys}) {
    final here = _placeOf(widget.path);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // with Lumen's menu at the bottom, Library, Calendar and Downloads sit by Home's menus, and Search is the menu's
        if (keys && !context.store.bottomMenu && !context.store.railMenu)
          Padding(
            padding: EdgeInsets.fromLTRB(W0.side(context) - 8, 0, 16, 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final t in watchPcTabs) _PcTab(t.$2, icon: t.$1 == here ? t.$4 : t.$3, on: t.$1 == here, onTap: () => _go(t.$1))],
            ),
          ),
        Expanded(child: SizedBox.expand(key: const ValueKey('watch page'), child: page)),
      ],
    );
  }

  // Movies' own frame, as it was before it moved inside Lumen's (kept for a TV's tests of the panel).
  // ignore: unused_element
  Widget _ownFrame(Widget page, {required bool keys}) {
    // The page keeps the folded panel's width, so the panel opens over it and nothing jumps.
    final left = keys ? WatchPanel.narrow : 0.0;
    // A title page's picture runs under the folded panel to the window's edge;
    // the page keeps its own content clear of it.
    final under = widget.path.startsWith('/watch/title/');
    return Stack(
      children: [
        Positioned.fill(left: under ? 0 : left, child: SizedBox.expand(key: const ValueKey('watch page'), child: page)),
        // The top edge drags the window, under the keys.
        Positioned(left: left, right: 0, top: 0, height: W0.top, child: const DragToMoveArea(child: SizedBox.expand())),
        if (keys) Positioned(left: 0, top: 0, bottom: 0, child: WatchPanel(places: watchPlaces, here: _placeOf(widget.path), onGo: _go, onLeave: _leave)),
        if (hasWindow) const Positioned(right: 6, top: 4, child: WindowKeys(color: W0.text2)),
      ],
    );
  }

  Widget _tv(Widget page, {required bool rail}) {
    final here = _placeOf(widget.path);
    return Row(
      children: [
        if (rail) Actions(
          actions: {
            DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: (i) {
              if (i.direction == TraversalDirection.right) {
                _toMain();
              } else {
                FocusManager.instance.primaryFocus?.focusInDirection(i.direction);
              }
              return null;
            }),
          },
          child: FocusScope(
            node: _rail,
            child: Container(
              key: const ValueKey('watch rail'),
              width: 96,
              padding: EdgeInsets.only(top: tvSafe.top + 4),
              decoration: watchRailGlass,
              child: Column(
                children: [
                  // Its own icon tops the rail, so it reads as its own app.
                  const Padding(padding: EdgeInsets.only(bottom: 22), child: WatchAppIcon(size: 48)),
                  for (final p in watchPlaces.where((p) => p.$1 != '/watch/downloads' && p.$1 != '/watch/sagas')) WatchRailKey(key: ValueKey('watch rail tab ${p.$1}'), node: _tab(p.$1), icon: p.$1 == here ? p.$4 : p.$3, label: p.$2, on: p.$1 == here, onTap: () => _go(p.$1)),
                  WatchRailKey(node: _tab('live'), icon: Icons.live_tv_rounded, label: 'Live TV', on: false, onTap: _leave),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: Actions(
            actions: {
              DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: (i) {
                _move(i);
                return null;
              }),
            },
            child: FocusScope(node: _main, child: Padding(padding: EdgeInsets.only(right: tvSafe.right, bottom: tvSafe.bottom), child: page)),
          ),
        ),
      ],
    );
  }
}

/// One of Movies' tabs on a PC: a pill, filled with the accent when it is the open one.
class _PcTab extends StatelessWidget {
  const _PcTab(this.label, {required this.icon, required this.on, required this.onTap});
  final String label;
  final IconData icon;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final accent = context.accent;
    return Semantics(
      selected: on,
      button: true,
      child: WFocus(
        onTap: onTap,
        radius: 999,
        builder: (_, lit) => AnimatedContainer(
          duration: motion(context, W0.focus),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: on ? accent : (lit ? const Color(0x33FFFFFF) : const Color(0x14FFFFFF)),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: on ? Colors.white : W0.text2),
              const SizedBox(width: 7),
              Text(label, style: wt(13.5, w: FontWeight.w700, c: on ? Colors.white : W0.text2)),
            ],
          ),
        ),
      ),
    );
  }
}
