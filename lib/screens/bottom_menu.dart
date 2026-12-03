import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/data/look_data.dart' show bottomOrderPref, bottomHiddenPref;
import '../core/store.dart';
import '../ui/look.dart';
import 'watch/watch_shell.dart' show watchPcTabs;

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
/// Lumen's orange, and Search and Settings in rounds of their own beside it. Its places move with a
/// press held and dragged, and a right click hides one or brings one back (the owner, 2026-12-02).
/// In Movies, its own places sit at the left, as icons.
class BottomMenu extends StatelessWidget {
  const BottomMenu({super.key, required this.path, this.kids = false});
  final String path;
  final bool kids;

  static const _on = Color(0xFFFF6A3D);

  static List<String> _list(Store s, String pref) => (s.pref(pref) ?? '').split(',').where((x) => x.isNotEmpty).toList();

  /// The places in the owner's order, hidden ones left out.
  static List<(String, String, IconData, IconData)> placesOf(Store s, {bool kids = false}) {
    final order = _list(s, bottomOrderPref), hidden = _list(s, bottomHiddenPref).toSet();
    final all = [for (final p in bottomPlaces) if (!kids || p.$1 != '/watch') p];
    all.sort((a, b) {
      final x = order.indexOf(a.$1), y = order.indexOf(b.$1);
      return (x < 0 ? 99 + bottomPlaces.indexOf(a) : x).compareTo(y < 0 ? 99 + bottomPlaces.indexOf(b) : y);
    });
    final shown = [for (final p in all) if (!hidden.contains(p.$1)) p];
    return shown.isEmpty ? all.take(1).toList() : shown;
  }

  Future<void> _menu(BuildContext context, Offset at, String? path) async {
    final s = context.storeOnce;
    final hidden = _list(s, bottomHiddenPref);
    final shown = placesOf(s, kids: kids);
    final name = {for (final p in bottomPlaces) p.$1: p.$2};
    final pick = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      color: const Color(0xF01C1C20),
      items: [
        if (path != null && shown.length > 1) PopupMenuItem(value: 'hide $path', child: Text('Hide ${name[path]}', style: ts(14))),
        for (final h in hidden) if (name.containsKey(h)) PopupMenuItem(value: 'show $h', child: Text('Show ${name[h]}', style: ts(14))),
        PopupMenuItem(value: 'reset', child: Text('Put the menu back as it was', style: ts(14, c: Ink0.dim))),
      ],
    );
    if (pick == null) return;
    if (pick == 'reset') {
      s.setPref(bottomOrderPref, '');
      s.setPref(bottomHiddenPref, '');
      return;
    }
    final p = pick.substring(5);
    final next = pick.startsWith('hide') ? [...hidden, p] : [for (final h in hidden) if (h != p) h];
    s.setPref(bottomHiddenPref, next.join(','));
  }

  /// [from] dropped on [onto]: it takes that place, the others making room.
  void _moveTo(Store s, List<(String, String, IconData, IconData)> shown, String from, String onto) {
    final paths = [for (final p in shown) p.$1];
    final a = paths.indexOf(from), b = paths.indexOf(onto);
    if (a < 0 || b < 0 || a == b) return;
    paths.insert(b, paths.removeAt(a));
    // the hidden ones keep their place after the shown, for when they come back
    final rest = [for (final p in bottomPlaces) if (!paths.contains(p.$1)) p.$1];
    s.setPref(bottomOrderPref, [...paths, ...rest].join(','));
  }

  /// Which of Movies' places is open.
  static String _watchHere(String path) {
    for (final t in watchPcTabs) {
      if (t.$1 != '/watch' && (path == t.$1 || path.startsWith('${t.$1}/'))) return t.$1;
    }
    return '/watch';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final places = placesOf(s, kids: kids);
    final inMovies = path.startsWith('/watch');
    final here = _watchHere(path);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (inMovies) ...[
            _Glass(
              radius: 30,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final t in watchPcTabs) _Icon(t.$1 == here ? t.$4 : t.$3, t.$2, t.$1 == here, () => context.go(t.$1)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          GestureDetector(
            onSecondaryTapDown: (d) => _menu(context, d.globalPosition, null),
            child: _Glass(
              radius: 34,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final p in places)
                      _Slot(
                        key: ValueKey(p.$1),
                        path: p.$1,
                        onDrop: (from) => _moveTo(s, places, from, p.$1),
                        onMenu: (at) => _menu(context, at, p.$1),
                        child: _Tab(p.$2, path.startsWith(p.$1) ? p.$4 : p.$3, path.startsWith(p.$1), () => context.go(p.$1)),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          _Round(Icons.search_rounded, 'Search', path.startsWith('/search'), () => context.go('/search')),
          const SizedBox(width: 8),
          // Settings again closes it, back to Home
          _Round(Icons.settings_rounded, 'Settings', path.startsWith('/settings'), () => context.go(path.startsWith('/settings') ? '/home' : '/settings')),
        ],
      ),
    );
  }
}

/// One of Movies' places beside the menu: an icon, lit in orange when open.
class _Icon extends StatelessWidget {
  const _Icon(this.icon, this.tip, this.on, this.tap);
  final IconData icon;
  final String tip;
  final bool on;
  final VoidCallback tap;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(26),
      hoverColor: const Color(0x1FFFFFFF),
      child: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(color: on ? const Color(0xCC121317) : Colors.transparent, borderRadius: BorderRadius.circular(26)),
        child: Icon(icon, size: 24, color: on ? BottomMenu._on : Colors.white),
      ),
    ),
  );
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

/// A place on the menu that can be dragged onto another, and takes a dragged one: grab and drag, as on the phone.
class _Slot extends StatelessWidget {
  const _Slot({super.key, required this.path, required this.child, required this.onDrop, required this.onMenu});
  final String path;
  final Widget child;
  final ValueChanged<String> onDrop;
  final ValueChanged<Offset> onMenu;
  @override
  Widget build(BuildContext context) => DragTarget<String>(
    onWillAcceptWithDetails: (d) => d.data != path,
    onAcceptWithDetails: (d) => onDrop(d.data),
    builder: (_, over, _) => Stack(
      clipBehavior: Clip.none,
      children: [
        Draggable<String>(
          data: path,
          affinity: Axis.horizontal,
          feedback: Material(color: Colors.transparent, child: Opacity(opacity: 0.9, child: child)),
          childWhenDragging: Opacity(opacity: 0.25, child: child),
          child: GestureDetector(onSecondaryTapDown: (d) => onMenu(d.globalPosition), child: child),
        ),
        // where the dragged one will land
        if (over.isNotEmpty)
          Positioned(
            left: 0,
            top: 8,
            bottom: 8,
            child: Container(width: 3, decoration: BoxDecoration(color: BottomMenu._on, borderRadius: BorderRadius.circular(2))),
          ),
      ],
    ),
  );
}
