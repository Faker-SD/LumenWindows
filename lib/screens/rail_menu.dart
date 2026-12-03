import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:window_manager/window_manager.dart';

import '../core/data/profile_data.dart';
import '../ui/look.dart';
import 'bottom_menu.dart' show BottomMenu;
import 'profiles.dart' show enterProfile;
import 'watch/watch_edit_profile.dart' show showEditProfile;
import 'watch/watch_profiles.dart' show WatchProfileFace, showWhoIsWatching;

/// Width of the rail while only its icons show; pages leave this much room on the left.
const railNarrow = 64.0;
const railGap = 8.0;
const _railWide = 200.0;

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
  static const _on = Color(0xFFFF6A3D);
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final path = widget.path;
    final places = [
      for (final p in BottomMenu.placesOf(s, kids: widget.kids)) (p.$1, p.$2, path.startsWith(p.$1) && !_extra(path) ? p.$4 : p.$3, path.startsWith(p.$1) && !_extra(path)),
    ];
    final extras = [
      ('/watch/search', 'Search', Icons.search_rounded, path.startsWith('/watch/search')),
      if (!widget.kids) ('/watch/library', 'Library', Icons.bookmark_rounded, path.startsWith('/watch/library')),
      if (!widget.kids) ('/watch/downloads', 'Downloads', Icons.download_rounded, path.startsWith('/watch/downloads')),
    ];
    return MouseRegion(
      onEnter: (_) => setState(() => _open = true),
      onExit: (_) => setState(() => _open = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        width: _open ? _railWide : railNarrow,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: _open ? const Color(0xEB141416) : const Color(0xB3141416),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0x1FFFFFFF)),
              ),
              child: Column(
                children: [
                  // who is watching, at the top; Exit at the foot (the owner, 2026-12-02)
                  if (s.profiles().where((p) => p.active).firstOrNull case final me?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                      child: _ProfileKey(me: me, open: _open),
                    ),
                  const Spacer(),
                  for (final p in places) _Item(p.$2, p.$3, p.$4, _open, () => context.go(p.$1)),
                  const SizedBox(height: 6),
                  for (final p in extras) _Item(p.$2, p.$3, p.$4, _open, () => context.go(p.$1)),
                  // Settings again closes it, back to Home
                  _Item('Settings', Icons.settings_rounded, path.startsWith('/settings'), _open, () => context.go(path.startsWith('/settings') ? '/home' : '/settings')),
                  const Spacer(),
                  _Item('Exit', Icons.power_settings_new_rounded, false, _open, windowManager.close),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Search, Library and Downloads are under /watch, but light themselves, not Movies.
  static bool _extra(String path) => path.startsWith('/watch/search') || path.startsWith('/watch/library') || path.startsWith('/watch/downloads');
}

class _Item extends StatefulWidget {
  const _Item(this.label, this.icon, this.on, this.open, this.tap);
  final String label;
  final IconData icon;
  final bool on, open;
  final VoidCallback tap;
  @override
  State<_Item> createState() => _ItemState();
}

class _ItemState extends State<_Item> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    const on = _RailMenuState._on;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.tap,
          child: Tooltip(
            message: widget.open ? '' : widget.label,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: 42,
              decoration: BoxDecoration(
                color: widget.on && widget.open ? on.withValues(alpha: 0.16) : _hover ? const Color(0x14FFFFFF) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _hover ? on : Colors.transparent, width: 1.5),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 7.5),
                  // the place open: its icon on a filled orange square
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: widget.on ? on : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                    child: Icon(widget.icon, size: 19, color: Colors.white),
                  ),
                  if (widget.open) ...[
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(widget.label, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: ts(14, w: widget.on ? FontWeight.w700 : FontWeight.w500)),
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
/// settings, the profiles to manage, and whether Lumen asks who's watching as it opens (the owner, 2026-12-02).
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
        CheckedPopupMenuItem(value: 'ask', checked: !s.rememberProfile, child: Text('Ask who\'s watching when Lumen opens', style: ts(14.5))),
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
      case 'ask':
        s.rememberProfile = !s.rememberProfile;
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
