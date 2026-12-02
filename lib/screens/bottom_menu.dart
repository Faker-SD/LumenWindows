import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../ui/look.dart';

/// The places on the bottom menu, as Lumen's phone has them (the owner's ask, 2026-12-02).
const bottomPlaces = [
  ('/home', 'Home', Icons.home_outlined, Icons.home_rounded),
  ('/sports', 'Sports', Icons.emoji_events_outlined, Icons.emoji_events_rounded),
  ('/live', 'Live TV', Icons.live_tv_outlined, Icons.live_tv_rounded),
  ('/watch', 'Movies', Icons.local_movies_outlined, Icons.local_movies_rounded),
  ('/guide', 'Guide', Icons.calendar_view_day_outlined, Icons.calendar_view_day_rounded),
];

/// Room the pages leave at their foot, so the floating menu covers nothing that matters.
const bottomMenuRoom = 92.0;

/// Lumen's phone menu on a PC: a glass pill floating at the foot of the window, the place open lit in
/// Lumen's orange, and Search and Settings in rounds of their own beside it.
class BottomMenu extends StatelessWidget {
  const BottomMenu({super.key, required this.path, this.kids = false});
  final String path;
  final bool kids;

  static const _on = Color(0xFFFF6A3D);

  @override
  Widget build(BuildContext context) {
    final places = [for (final p in bottomPlaces) if (!kids || p.$1 != '/watch') p];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Glass(
            radius: 34,
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final p in places) _Tab(p.$2, path.startsWith(p.$1) ? p.$4 : p.$3, path.startsWith(p.$1), () => context.go(p.$1)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          _Round(Icons.search_rounded, 'Search', path.startsWith('/search'), () => context.go('/search')),
          const SizedBox(width: 8),
          _Round(Icons.settings_rounded, 'Settings', path.startsWith('/settings'), () => context.go('/settings')),
        ],
      ),
    );
  }
}

class _Glass extends StatelessWidget {
  const _Glass({required this.radius, required this.child});
  final double radius;
  final Widget child;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xB31C1C20),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: const Color(0x26FFFFFF)),
        ),
        child: child,
      ),
    ),
  );
}

class _Tab extends StatefulWidget {
  const _Tab(this.label, this.icon, this.on, this.tap);
  final String label;
  final IconData icon;
  final bool on;
  final VoidCallback tap;
  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final c = widget.on ? BottomMenu._on : Colors.white;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.tap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 84,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: widget.on ? const Color(0xCC121317) : (_hover ? const Color(0x1FFFFFFF) : Colors.transparent),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 24, color: c),
              const SizedBox(height: 2),
              Text(widget.label, maxLines: 1, overflow: TextOverflow.fade, softWrap: false, style: ts(11.5, w: FontWeight.w700, c: c)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Round extends StatefulWidget {
  const _Round(this.icon, this.tip, this.on, this.tap);
  final IconData icon;
  final String tip;
  final bool on;
  final VoidCallback tap;
  @override
  State<_Round> createState() => _RoundState();
}

class _RoundState extends State<_Round> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: widget.tip,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.tap,
        child: _Glass(
          radius: 30,
          child: SizedBox(
            width: 60,
            height: 60,
            child: ColoredBox(
              color: _hover ? const Color(0x1FFFFFFF) : Colors.transparent,
              child: Icon(widget.icon, size: 26, color: widget.on ? BottomMenu._on : Colors.white),
            ),
          ),
        ),
      ),
    ),
  );
}
