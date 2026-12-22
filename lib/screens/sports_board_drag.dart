import 'package:flutter/material.dart';

import '../core/brain/teams.dart' show leagueList;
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

/// A game's card with a grip at its left, shown under the mouse, to take it by; and a place to put another.
class BoardDrag extends StatefulWidget {
  const BoardDrag({super.key, required this.g, required this.child, required this.onDrop});
  final Row0 g;
  final Widget child;
  final void Function(Row0 from) onDrop;

  @override
  State<BoardDrag> createState() => _BoardDragState();
}

class _BoardDragState extends State<BoardDrag> {
  bool _over = false;

  @override
  Widget build(BuildContext context) => DragTarget<Row0>(
    onWillAcceptWithDetails: (d) => d.data['league'] != widget.g['league'],
    onAcceptWithDetails: (d) => widget.onDrop(d.data),
    builder: (context, coming, _) => MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Stack(
        children: [
          widget.child,
          // where it lands: a line above this game
          if (coming.isNotEmpty) Positioned(left: 0, right: 0, top: 0, child: Container(height: 3, decoration: BoxDecoration(color: context.accent, borderRadius: BorderRadius.circular(2)))),
          if (_over || coming.isNotEmpty)
            Positioned(
              left: 2,
              top: 0,
              bottom: 0,
              child: Center(
                child: Draggable<Row0>(
                  data: widget.g,
                  feedback: Material(
                    color: Colors.transparent,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(color: Ink0.solid, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.accent)),
                      child: Text('${widget.g['league']}', style: ts(14, w: FontWeight.w700)),
                    ),
                  ),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Tooltip(
                      message: 'Drag to move ${widget.g['league']}',
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(color: Ink0.solid.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(8)),
                        child: Icon(Icons.drag_indicator_rounded, size: 18, color: Ink0.dim),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
