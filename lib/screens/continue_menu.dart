import 'package:flutter/material.dart';

import '../core/data/home_data.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'channel_dialogs.dart' show tellUndo;

/// A Continue watching tile with its menu: a right-click, a long press or the
/// remote's menu key offers to take it off the row, with Undo.
Widget withContinueMenu(BuildContext context, ContinueItem t, Widget tile) => Builder(
  builder: (c) {
    Future<void> menu() async {
      final run = await showMenuBelow<bool>(c, [
        PopupMenuItem(value: true, height: 42, child: Text('Remove from Continue watching', style: ts(14.5))),
      ]);
      if (run != true || !c.mounted) return;
      final undo = c.storeOnce.forgetContinue(t);
      tellUndo(c, 'Removed ${t.title}', undo: undo);
    }

    return TvMenu(
      onMenu: menu,
      child: GestureDetector(behavior: HitTestBehavior.translucent, onSecondaryTap: menu, onLongPress: isTv ? null : menu, child: tile),
    );
  },
);
