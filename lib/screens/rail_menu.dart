import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:window_manager/window_manager.dart';

import '../core/data/profile_data.dart';
import '../ui/look.dart';
import '../ui/place_icon.dart';
import '../core/data/look_data.dart';
import 'bottom_menu.dart' show BottomMenu, bottomPlaces, iptvPlaces;
import 'profiles.dart' show enterProfile;
import 'watch/watch_edit_profile.dart' show showEditProfile;
import 'watch/watch_profiles.dart' show WatchProfileFace, showWhoIsWatching;

/// Width of the rail while only its icons show; pages leave this much room on the left.
const railNarrow = 78.0; // larger keys (the owner, 2026-12-08)
const railGap = 8.0;
const railWide = 220.0;

/// The menu on the left as a thin glass rail of icons (the owner's ask, 2026-12-02): the place open
/// filled in Lumen's orange, the one under the mouse outlined in it, and the names sliding out over
/// the page while the mouse is on the rail. Its places are the bottom menu's, in the same order.
class RailMenu extends StatefulWidget {
  const RailMenu({super.key, required this.path, this.kids = false});
  final String path;
  final bool kids;

  @override
  State<RailMenu> createState() => _RailMenuState();
}

class _RailMenuState extends State<RailMenu> {
  static Color get _on => accentNow;
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final path = widget.path;
    final mine = s.railMine;
    final own = _extra(path, mine);
    final mode = s.railOpen;
    final open = mode == 'names' || (mode == 'hover' && _open);
    final off = {...(s.pref(railHiddenPref) ?? '').split(',').where((x) => x.isNotEmpty)};
    final places = [
      for (final p in BottomMenu.placesOf(s, kids: widget.kids)) (p.$1, p.$2, path.startsWith(p.$1) && !own ? p.$4 : p.$3, path.startsWith(p.$1) && !own),
    ];
    final extras = [
      ('/watch/search', 'Search', Icons.search_rounded, path.startsWith('/watch/search')),
      if (!widget.kids) ('/watch/library', 'Library', Icons.bookmark_rounded, path.startsWith('/watch/library')),
      if (!widget.kids) ('/watch/calendar', 'Calendar', Icons.calendar_month_rounded, path.startsWith('/watch/calendar')),
      if (!widget.kids) ('/watch/sagas', 'Sagas', Icons.route_rounded, path.startsWith('/watch/saga')),
      if (!widget.kids) ('/watch/downloads', 'Downloads', Icons.download_for_offline_rounded, path.startsWith('/watch/downloads')),
    ].where((p) => moviesOwnPages.contains(p.$1) ? mine.contains(p.$1) : !off.contains(p.$1)).toList();
    void menu(Offset at, String? p) => _railMenu(context, at, p, [for (final x in places) x.$1]);
    return MouseRegion(
      // opens as the mouse moves on it, not when a page comes up under a mouse already there (the owner,
      // 2026-12-03: going back from the player opened it)
      onHover: (_) {
        if (!_open && mode == 'hover') setState(() => _open = true);
      },
      onExit: (_) {
        if (_open) setState(() => _open = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        width: open ? railWide : railNarrow,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: open ? const Color(0xEB141416) : const Color(0xB3141416),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0x1FFFFFFF)),
              ),
              // a window too low for every place: the rail scrolls, nothing cut off
              child: LayoutBuilder(builder: (_, box) => SingleChildScrollView(child: ConstrainedBox(constraints: BoxConstraints(minHeight: box.maxHeight), child: IntrinsicHeight(child: Column(
                children: [
                  // who is watching, at the top; Exit at the foot (the owner, 2026-12-02)
                  if (s.profiles().where((p) => p.active).firstOrNull case final me?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                      child: _ProfileKey(me: me, open: open),
                    ),
                  Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onSecondaryTapDown: (d) => menu(d.globalPosition, null))),
                  for (final p in places) _Item(p.$2, p.$3, p.$4, open, () => context.go(p.$1), (at) => menu(at, p.$1)),
                  const SizedBox(height: 6),
                  for (final p in extras) _Item(p.$2, p.$3, p.$4, open, () => context.go(p.$1), (at) => menu(at, p.$1)),
                  // Settings again closes it, back to Home
                  _Item('Settings', Icons.settings_rounded, path.startsWith('/settings'), open, () => context.go(path.startsWith('/settings') ? '/home' : '/settings'), (at) => menu(at, null)),
                  Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onSecondaryTapDown: (d) => menu(d.globalPosition, null))),
                  _Item('Exit', Icons.power_settings_new_rounded, false, open, windowManager.close, (at) => menu(at, null)),
                  const SizedBox(height: 10),
                ],
              ))))),
            ),
          ),
        ),
      ),
    );
  }

  /// Right-click on the rail (the owner, 2026-12-03): take the place under the mouse off, or put back
  /// one taken off. Home, Sports, Live TV, Movies and Guide share what is off with the bottom menu;
  /// Settings and Exit stay, so Lumen can always be set and closed.
  Future<void> _railMenu(BuildContext context, Offset at, String? path, List<String> order) async {
    final shown = order.length;
    final k = path == null ? -1 : order.indexOf(path);
    final s = context.storeOnce;
    List<String> list(String pref) => [for (final x in (s.pref(pref) ?? '').split(',')) if (x.isNotEmpty) x];
    const extraNames = {'/watch/search': 'Search', '/watch/library': 'Library', '/watch/calendar': 'Calendar', '/watch/sagas': 'Sagas', '/watch/downloads': 'Downloads'};
    final name = {for (final p in [...bottomPlaces, ...iptvPlaces]) p.$1: p.$2, ...extraNames};
    final offPlaces = list(bottomHiddenPref), offExtras = [for (final x in list(railHiddenPref)) if (!moviesOwnPages.contains(x)) x];
    final away = [for (final x in moviesOwnPages) if (!s.railMine.contains(x)) x];
    final pick = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      color: const Color(0xF01C1C20),
      items: [
        // moved up or down among the places (the owner, 2026-12-21: only Take off was there)
        if (k > 0) PopupMenuItem(value: 'up   $path', child: Row(children: [const Icon(Icons.arrow_upward_rounded, size: 18), const SizedBox(width: 12), Text('Move ${name[path]} up', style: ts(14.5))])),
        if (k >= 0 && k < shown - 1) PopupMenuItem(value: 'down $path', child: Row(children: [const Icon(Icons.arrow_downward_rounded, size: 18), const SizedBox(width: 12), Text('Move ${name[path]} down', style: ts(14.5))])),
        if (path != null && (extraNames.containsKey(path) || shown > 1))
          PopupMenuItem(value: 'hide $path', child: Row(children: [const Icon(Icons.visibility_off_rounded, size: 18), const SizedBox(width: 12), Text(moviesOwnPages.contains(path) ? 'Move ${name[path]} to the top of Movies' : 'Take ${name[path]} off the menu', style: ts(14.5))])),
        for (final h in [...offPlaces, ...offExtras])
          if (name.containsKey(h)) PopupMenuItem(value: 'show $h', child: Row(children: [const Icon(Icons.add_rounded, size: 18), const SizedBox(width: 12), Text('Put ${name[h]} back', style: ts(14.5))])),
        for (final h in away)
          if (!context.storeOnce.kidsMode) PopupMenuItem(value: 'show $h', child: Row(children: [const Icon(Icons.add_rounded, size: 18), const SizedBox(width: 12), Text('Put ${name[h]} here', style: ts(14.5))])),
        if (path == null && offPlaces.isEmpty && offExtras.isEmpty) PopupMenuItem(enabled: false, child: Text('Right-click a place to take it off', style: ts(14, c: Ink0.dim))),
      ],
    );
    if (pick == null) return;
    final p = pick.substring(5);
    if (pick.startsWith('up') || pick.startsWith('down')) {
      final next = [...order]..remove(p);
      next.insert((k + (pick.startsWith('up') ? -1 : 1)).clamp(0, next.length), p);
      // the places hidden keep their place after the shown ones
      final rest = [for (final b in bottomPlaces) if (!next.contains(b.$1)) b.$1];
      s.setPref(bottomOrderPref, [...next, ...rest].join(','));
      return;
    }
    if (moviesOwnPages.contains(p)) return s.setRailMine(p, pick.startsWith('show'));
    final pref = extraNames.containsKey(p) ? railHiddenPref : bottomHiddenPref;
    final now = list(pref);
    s.setPref(pref, (pick.startsWith('hide') ? [...now, p] : [for (final h in now) if (h != p) h]).join(','));
  }

  // Search and Downloads are under /watch, but light themselves, not Movies; so do Library, Calendar and Sagas
  // once they are on this menu.
  static bool _extra(String path, Set<String> mine) =>
      path.startsWith('/watch/search') ||
      path.startsWith('/watch/downloads') ||
      (path.startsWith('/watch/library') && mine.contains('/watch/library')) ||
      (path.startsWith('/watch/calendar') && mine.contains('/watch/calendar')) ||
      (path.startsWith('/watch/saga') && mine.contains('/watch/sagas'));
}

class _Item extends StatefulWidget {
  const _Item(this.label, this.icon, this.on, this.open, this.tap, this.menu);
  final String label;
  final IconData icon;
  final bool on, open;
  final VoidCallback tap;
  final void Function(Offset at) menu;
  @override
  State<_Item> createState() => _ItemState();
}

class _ItemState extends State<_Item> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final on = _RailMenuState._on;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.tap,
          onSecondaryTapDown: (d) => widget.menu(d.globalPosition),
          child: Tooltip(
            message: widget.open ? '' : widget.label,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: widget.open ? 52 : 62,
              decoration: BoxDecoration(
                color: widget.on && widget.open ? on.withValues(alpha: 0.16) : _hover ? const Color(0x14FFFFFF) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _hover ? on : Colors.transparent, width: 1.5),
              ),
              // closed: the icon with its name small under it, as the phone's menu (the owner, 2026-12-22)
              child: !widget.open
                  ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Container(
                        width: 40,
                        height: 34,
                        decoration: BoxDecoration(color: widget.on ? on : Colors.transparent, borderRadius: BorderRadius.circular(10)),
                        child: placeIcon(widget.icon, size: 23, color: Colors.white),
                      ),
                      const SizedBox(height: 3),
                      Text(widget.label, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: ts(10.5, w: widget.on ? FontWeight.w700 : FontWeight.w500, c: widget.on ? Colors.white : Ink0.dim)),
                    ])
                  : Row(
                children: [
                  const SizedBox(width: 6.5),
                  // the place open: its icon on a filled orange square
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(color: widget.on ? on : Colors.transparent, borderRadius: BorderRadius.circular(12)),
                    child: placeIcon(widget.icon, size: 25, color: Colors.white),
                  ),
                  if (widget.open) ...[
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(widget.label, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: ts(15, w: widget.on ? FontWeight.w700 : FontWeight.w500)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Who's watching, at the top of the rail: a click opens the profiles to change to, this one's own
/// settings and the profiles to manage (the owner, 2026-12-02).
class _ProfileKey extends StatelessWidget {
  const _ProfileKey({required this.me, required this.open});
  final Profile me;
  final bool open;

  Future<void> _menu(BuildContext context, Offset at) async {
    final s = context.storeOnce;
    final others = [for (final p in s.profiles()) if (p.id != me.id) p];
    final pick = await showMenu<Object>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      color: const Color(0xF01C1C20),
      items: [
        PopupMenuItem(
          enabled: false,
          child: Row(children: [
            WatchProfileFace(me, size: 34),
            const SizedBox(width: 12),
            Text(me.name, style: ts(16, w: FontWeight.w700)),
          ]),
        ),
        for (final p in others)
          PopupMenuItem(
            value: p,
            child: Row(children: [
              WatchProfileFace(p, size: 30),
              const SizedBox(width: 12),
              Text(p.name, style: ts(14.5)),
            ]),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(value: 'edit', child: Row(children: [const Icon(Icons.edit_rounded, size: 18), const SizedBox(width: 12), Text('Edit profile', style: ts(14.5))])),
        PopupMenuItem(value: 'manage', child: Row(children: [const Icon(Icons.group_rounded, size: 18), const SizedBox(width: 12), Text('Add or manage profiles', style: ts(14.5))])),
      ],
    );
    if (pick == null || !context.mounted) return;
    switch (pick) {
      case final Profile p:
        if (await enterProfile(context, p) && context.mounted) {
          context.storeOnce.profilePicked();
          context.go('/home');
        }
      case 'edit':
        await showEditProfile(context, me.id);
      case 'manage':
        await showWhoIsWatching(context, manage: true);
    }
  }

  @override
  Widget build(BuildContext context) => Builder(
    builder: (at) => MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTapDown: (d) => _menu(at, d.globalPosition),
        child: SizedBox(
          height: 46,
          child: Row(children: [
            const SizedBox(width: 4),
            WatchProfileFace(me, size: 38),
            if (open) ...[
              const SizedBox(width: 10),
              Expanded(child: Text(me.name, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: ts(15, w: FontWeight.w700))),
            ],
          ]),
        ),
      ),
    ),
  );
}
