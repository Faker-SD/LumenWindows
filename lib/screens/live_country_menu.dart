import 'package:flutter/material.dart';

import '../core/data/channel_data.dart';
import '../core/data/channel_edit_data.dart';
import '../core/data/explore_data.dart';
import '../core/data/profile_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show showMenuBelow;
import 'channel_dialogs.dart' show tellUndo;

/// Right-click on a country in Live TV, as the TV's long press (the owner, 2026-12-22): move it left or right,
/// to the start or the end, or hide it. Its groups move and hide with it; the order goes to the other devices.
Future<void> openCountryMenu(BuildContext c, String key) async {
  final s = c.storeOnce;
  // a Kids profile changes nothing here
  if (s.kidsMode) return;
  List<(Fold?, List<Row0>)> units() {
    final shown = s.categories('live');
    s.rankGroups(shown);
    return foldGroups(shown);
  }

  final now = units();
  final here = now.where((u) => u.$1?.key == key).firstOrNull;
  if (here == null) return;
  final name = _nice(here.$1!.name);
  final countries = now.where((u) => u.$1?.country != null).toList();
  final at = countries.indexWhere((u) => u.$1?.key == key);

  // the country put at [to] among the countries, the other folders where they were
  void move(int to) {
    final all = units();
    final list = all.where((u) => u.$1?.country != null).toList();
    final from = list.indexWhere((u) => u.$1?.key == key);
    if (from < 0) return;
    final x = list.removeAt(from);
    list.insert(to.clamp(0, list.length), x);
    var i = 0;
    final out = [for (final u in all) u.$1?.country != null ? list[i++] : u];
    s.setGroupOrder([for (final (_, l) in out) for (final g in l) g['id'] as int]);
  }

  PopupMenuItem<VoidCallback> item(String label, IconData icon, VoidCallback run) => PopupMenuItem(
    value: run,
    height: 42,
    child: Row(children: [Icon(icon, size: 18, color: Ink0.dim), const SizedBox(width: 12), Text(label, style: ts(14.5))]),
  );
  final last = countries.length - 1;
  final run = await showMenuBelow<VoidCallback>(c, [
    if (at > 0) item('Move left', Icons.chevron_left_rounded, () => move(at - 1)),
    if (at >= 0 && at < last) item('Move right', Icons.chevron_right_rounded, () => move(at + 1)),
    if (at > 0) item('Move to the start', Icons.first_page_rounded, () => move(0)),
    if (at >= 0 && at < last) item('Move to the end', Icons.last_page_rounded, () => move(last)),
    item('Hide $name', Icons.visibility_off_rounded, () {
        final ids = [for (final g in here.$2) g['id'] as int];
        s.hideGroups(ids);
        tellUndo(c, 'Hidden $name', undo: () => s.restoreGroups(ids));
    }),
  ]);
  if (run != null && c.mounted) run();
}

// UNITED STATES → United States
String _nice(String s) => s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase()).join(' ');
