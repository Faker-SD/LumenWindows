import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/look_data.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';

const moviesOwnKeys = [
  ('/watch/library', 'Library', Icons.bookmark_outline_rounded),
  ('/watch/calendar', 'Calendar', Icons.calendar_month_outlined),
  ('/watch/sagas', 'Sagas', Icons.route_outlined),
];

/// Library, Calendar, Sagas and Customize at the top right of Movies (the owner, 2027-01-01: they were on the
/// left menu, which had too many keys). A right-click puts one on the left menu instead, for whoever wants it
/// there. Only their icons show where the page is narrow.
class WatchTopKeys extends StatelessWidget {
  const WatchTopKeys({super.key, this.onCustomize});

  /// Null on a page with no rows to set.
  final VoidCallback? onCustomize;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    // with the menu at the bottom or Movies' own tabs, they are already at the top left
    final own = [
      if (s.railMenu)
        for (final k in moviesOwnKeys)
          if (!s.railMine.contains(k.$1)) k,
    ];
    return LayoutBuilder(
      builder: (_, box) => Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          for (final k in own) ...[
            GestureDetector(
              onSecondaryTapDown: (d) => _menu(context, d.globalPosition, k.$1, k.$2),
              child: _plate(box.maxWidth < 720 ? _Small(k.$3, k.$2, () => context.go(k.$1)) : WPill(k.$2, key: ValueKey('watch top ${k.$1}'), icon: k.$3, onTap: () => context.go(k.$1))),
            ),
            const SizedBox(width: 8),
          ],
          if (onCustomize != null) _plate(WPill('Customize', icon: Icons.tune_rounded, onTap: onCustomize)),
        ],
      ),
    );
  }

  // on a dark plate of its own, so it shows over any banner (the owner, 2026-12-02)
  Widget _plate(Widget key) => DecoratedBox(
    decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(999)),
    child: key,
  );

  Future<void> _menu(BuildContext context, Offset at, String page, String name) async {
    final s = context.storeOnce;
    final pick = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      color: const Color(0xF01C1C20),
      items: [PopupMenuItem(value: true, child: Text('Put $name in the left menu', style: ts(14.5)))],
    );
    if (pick == true) s.setRailMine(page, true);
  }
}

class _Small extends StatelessWidget {
  const _Small(this.icon, this.name, this.tap);
  final IconData icon;
  final String name;
  final VoidCallback tap;
  @override
  Widget build(BuildContext context) => Tooltip(message: name, child: WRound(icon, tip: name, size: 43, onTap: tap));
}
