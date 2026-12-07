import 'package:flutter/material.dart';

import '../core/db.dart';
import '../core/store.dart';
import '../ui/look.dart';

// Sort on the board, as the phone's and the TV's (the owner, 2026-12-07): the owner's own order (his sports, then
// his leagues), by time, latest first, by competition, his teams first. Kept.

const boardSortPref = 'sports.board_sort';

const boardSorts = {
  'mine': ('Your order', 'Your sports, then your leagues, as in Edit League List', Icons.star_outline_rounded),
  'time': ('By time', 'Earliest first, whatever the sport', Icons.schedule_rounded),
  'late': ('Latest first', 'The last to start at the top', Icons.history_rounded),
  'league': ('By competition', 'Competitions A to Z, each by time', Icons.sort_by_alpha_rounded),
  'teams': ('Your teams first', 'The teams you follow at the top, then your order', Icons.favorite_border_rounded),
};

String boardSort(Store s) {
  final v = s.pref(boardSortPref);
  return v != null && boardSorts.containsKey(v) ? v : 'mine';
}

/// The comparison for [sort], over the owner's own order [mine]; [his] says a game is one of his teams'.
int Function(Row0, Row0) boardSorter(String sort, int Function(Row0, Row0) mine, bool Function(Row0) his) {
  int at(Row0 g) => (g['start_at'] as int?) ?? 0;
  return switch (sort) {
    'time' => (a, b) => at(a) != at(b) ? at(a) - at(b) : mine(a, b),
    'late' => (a, b) => at(a) != at(b) ? at(b) - at(a) : mine(a, b),
    'league' => (a, b) {
      final c = '${a['league'] ?? ''}'.toLowerCase().compareTo('${b['league'] ?? ''}'.toLowerCase());
      return c != 0 ? c : at(a) - at(b);
    },
    'teams' => (a, b) => his(a) != his(b) ? (his(a) ? -1 : 1) : mine(a, b),
    _ => mine,
  };
}

/// The Sort key beside Edit League List: orange when not the owner's own order.
class BoardSortKey extends StatelessWidget {
  const BoardSortKey({super.key, required this.store, required this.changed});
  final Store store;
  final VoidCallback changed;

  @override
  Widget build(BuildContext context) {
    final now = boardSort(store);
    final on = now != 'mine';
    const orange = Color(0xFFFF6A3D);
    return Tooltip(
      message: 'Sort games',
      child: Card0(
        onTap: () async {
          final v = await showDialog<String>(
            context: context,
            builder: (c) => SimpleDialog(
              backgroundColor: Ink0.panel,
              title: Text('Sort games', style: ts(18, w: FontWeight.w800)),
              children: [
                for (final e in boardSorts.entries)
                  ListTile(
                    leading: Icon(e.value.$3, color: e.key == now ? orange : Ink0.dim),
                    title: Text(e.value.$1, style: ts(15, w: FontWeight.w700, c: e.key == now ? orange : Ink0.text)),
                    subtitle: Text(e.value.$2, style: ts(12.5, c: Ink0.dim)),
                    trailing: e.key == now ? const Icon(Icons.check_rounded, color: orange) : null,
                    onTap: () => Navigator.pop(c, e.key),
                  ),
              ],
            ),
          );
          if (v == null) return;
          store.setPref(boardSortPref, v);
          changed();
        },
        radius: 14,
        color: on ? orange.withValues(alpha: 0.18) : Ink0.panel,
        edge: on ? orange : null,
        pad: const EdgeInsets.all(11),
        child: Icon(on ? boardSorts[now]!.$3 : Icons.sort_rounded, size: 20, color: on ? orange : Ink0.text),
      ),
    );
  }
}
