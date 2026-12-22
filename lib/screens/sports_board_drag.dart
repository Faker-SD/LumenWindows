import 'package:flutter/material.dart';

import '../core/brain/teams.dart' show leagueList;
import '../core/data/sports_data.dart';
import '../core/data/sports_layout_data.dart';
import '../core/db.dart' show Row0;
import '../core/store.dart';
import '../ui/look.dart';
import 'sports_board_edit.dart' show boardSportOrder;
import 'sports_board_sort.dart';

// A game taken by its grip and put on another moves its whole competition there (the owner, 2026-12-22: the
// Supercoppa put above the Premier League, every one of its games first): before that game's competition, and, from
// another sport, its sport before that sport with the competition first in it. The board then sorts in that order.

/// Moves [from]'s competition to just before [to]'s, sport and all.
void moveLeagueBefore(Store s, Row0 from, Row0 to) {
  final fs = '${from['sport']}', fl = '${from['league']}', tsp = '${to['sport']}', tl = '${to['league']}';
  if (fl == tl) return;
  List<String> names(String sport) => [for (final l in leagueList) if (l.sport == sport) l.name];
  if (fs != tsp) {
    final order = [...boardSportOrder(s)]..remove(fs);
    final at = order.indexOf(tsp);
    order.insert(at < 0 ? 0 : at, fs);
    s.setSportTabOrder(order);
    s.saveLeagueOrder(fs, [fl, ...s.leagueOrder(fs, names(fs)).where((n) => n != fl)]);
  } else {
    final order = [...s.leagueOrder(fs, {...names(fs), fl, tl}.toList())]..remove(fl);
    final at = order.indexOf(tl);
    order.insert(at < 0 ? 0 : at, fl);
    s.saveLeagueOrder(fs, order);
  }
  // the board shows its games in that order
  s.setPref(boardSortPref, 'mine');
}

/// A game's card that can be taken and put on another game, with nothing to show it (the owner, 2026-12-22: no grip;
/// whoever pulls one finds out), and a right-click menu to take its competition off.
class BoardDrag extends StatelessWidget {
  const BoardDrag({super.key, required this.g, required this.child, required this.onDrop});
  final Row0 g;
  final Widget child;
  final void Function(Row0 from) onDrop;

  Future<void> _menu(BuildContext context, Offset at) async {
    final s = context.storeOnce;
    final league = '${g['league'] ?? ''}';
    if (league.isEmpty) return;
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      color: Ink0.solid,
      items: [
        PopupMenuItem(
          value: 'off',
          child: Row(children: [const Icon(Icons.visibility_off_outlined, size: 19), const SizedBox(width: 12), Flexible(child: Text('Take off $league', style: ts(14.5, w: FontWeight.w500)))]),
        ),
      ],
    );
    // off here and, through the account, on the phone and the TV (sports_share_data.dart)
    if (v == 'off') s.setLeagueHidden(league, true);
  }

  @override
  Widget build(BuildContext context) => DragTarget<Row0>(
    onWillAcceptWithDetails: (d) => d.data['league'] != g['league'],
    onAcceptWithDetails: (d) => onDrop(d.data),
    builder: (context, coming, _) => GestureDetector(
      onSecondaryTapDown: (d) => _menu(context, d.globalPosition),
      child: Draggable<Row0>(
        data: g,
        feedback: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: Ink0.solid, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.accent)),
            child: Text('${g['league']}', style: ts(14, w: FontWeight.w700)),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.4, child: child),
        child: Stack(
          children: [
            child,
            // where it lands: a line above this game
            if (coming.isNotEmpty) Positioned(left: 0, right: 0, top: 0, child: Container(height: 3, decoration: BoxDecoration(color: context.accent, borderRadius: BorderRadius.circular(2)))),
          ],
        ),
      ),
    ),
  );
}
