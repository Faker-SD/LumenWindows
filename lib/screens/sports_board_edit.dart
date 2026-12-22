import 'package:flutter/material.dart';

import '../core/brain/teams.dart';
import '../core/data/sports_data.dart';
import '../core/data/sports_layout_data.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/net_image.dart';
import 'game_card.dart' show sportIcon;

/// The board's sports in order: the owner's dragged order, else favourites first and the usual one.
List<String> boardSportOrder(Store s) {
  final usual = sportsInOrder(s.favoriteSports);
  final every = [...usual, for (final l in leagueList) if (!usual.contains(l.sport)) l.sport];
  return orderedLike(every.toSet().toList(), s.sportTabOrder);
}

/// Edit League List on the board (the owner, 2026-12-05): every sport, on or off, moved up or down; and the
/// sport picked's competitions, on or off, the ones on in their order, moved up or down. The board shows
/// games in this order.
Future<void> showBoardLeagues(BuildContext context) => showDialog<void>(context: context, builder: (_) => const _Edit());

class _Edit extends StatefulWidget {
  const _Edit();
  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  String? _sport;

  Widget _arrows(VoidCallback? up, VoidCallback? down) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(tooltip: 'Up', visualDensity: VisualDensity.compact, onPressed: up, icon: const Icon(Icons.keyboard_arrow_up_rounded)),
      IconButton(tooltip: 'Down', visualDensity: VisualDensity.compact, onPressed: down, icon: const Icon(Icons.keyboard_arrow_down_rounded)),
    ],
  );

  /// [l] with the item at [from] put at [to] (counted once it is taken out).
  static List<String> _moved(List<String> l, int from, int to) {
    final out = [...l];
    final x = out.removeAt(from);
    out.insert(to.clamp(0, out.length), x);
    return out;
  }

  Widget _grip(int i) => ReorderableDragStartListener(
    index: i,
    child: MouseRegion(cursor: SystemMouseCursors.grab, child: Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.drag_indicator_rounded, size: 18, color: Ink0.dim))),
  );

  Widget _switch(bool on, ValueChanged<bool> set) => Switch(value: on, onChanged: set, activeTrackColor: const Color(0xFFFF6A3D), activeThumbColor: Colors.white);

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final sports = boardSportOrder(s);
    final hidden = s.hiddenSports.toSet();
    final sport = _sport != null && sports.contains(_sport) ? _sport! : sports.first;
    final names = [for (final l in leagueList) if (l.sport == sport) l.name];
    final on = s.leagueOrder(sport, [for (final n in names) if (s.leagueChosen(n)) n]);
    final off = [for (final n in names) if (!s.leagueChosen(n)) n];
    void moveSport(int i, int by) {
      final l = [...sports];
      l.insert(i + by, l.removeAt(i));
      setState(() => s.setSportTabOrder(l));
    }

    void moveLeague(int i, int by) {
      final l = [...on];
      l.insert(i + by, l.removeAt(i));
      setState(() => s.saveLeagueOrder(sport, l));
    }

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 860,
        height: 640,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sports and leagues', style: ts(21, w: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('Switch them on or off, and drag them or use the arrows to put them in order. Games show in this order.', style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 16),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 330,
                      // dragged by the grip, or moved with the arrows (the owner, 2026-12-22)
                      child: ReorderableListView(
                        buildDefaultDragHandles: false,
                        onReorderItem: (from, to) => setState(() => s.setSportTabOrder(_moved(sports, from, to))),
                        children: [
                          for (final (i, sp) in sports.indexed)
                            Card0(
                              key: ValueKey('sport $sp'),
                              onTap: () => setState(() => _sport = sp),
                              radius: 10,
                              color: sp == sport ? Ink0.hover : Colors.transparent,
                              pad: const EdgeInsets.fromLTRB(4, 2, 4, 2),
                              child: Row(
                                children: [
                                  _grip(i),
                                  Icon(sportIcon(sp), size: 18, color: hidden.contains(sp) ? Ink0.faint : Ink0.text),
                                  const SizedBox(width: 10),
                                  Expanded(child: Text(sp, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w600, c: hidden.contains(sp) ? Ink0.faint : Ink0.text))),
                                  _arrows(i > 0 ? () => moveSport(i, -1) : null, i < sports.length - 1 ? () => moveSport(i, 1) : null),
                                  _switch(!hidden.contains(sp), (v) => setState(() => s.setSportHidden(sp, !v))),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(sport, style: ts(16, w: FontWeight.w700)),
                          const SizedBox(height: 8),
                          Expanded(
                            child: ReorderableListView(
                              buildDefaultDragHandles: false,
                              onReorderItem: (from, to) => setState(() => s.saveLeagueOrder(sport, _moved(on, from, to))),
                              footer: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (off.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text('OFF', style: ts(12, w: FontWeight.w800, c: Ink0.dim))),
                                  for (final n in off) _league(n, false, null, null),
                                ],
                              ),
                              children: [
                                for (final (i, n) in on.indexed)
                                  KeyedSubtree(
                                    key: ValueKey('league $n'),
                                    child: Row(children: [_grip(i), Expanded(child: _league(n, true, i > 0 ? () => moveLeague(i, -1) : null, i < on.length - 1 ? () => moveLeague(i, 1) : null))]),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _league(String n, bool on, VoidCallback? up, VoidCallback? down) {
    final s = context.store;
    final mark = leagueMark(n);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          SizedBox(width: 26, height: 26, child: mark == null ? const SizedBox() : NetImage(mark, fit: BoxFit.contain, failed: const SizedBox())),
          const SizedBox(width: 10),
          Expanded(child: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, c: on ? Ink0.text : Ink0.faint))),
          if (on) _arrows(up, down),
          _switch(on, (v) => setState(() => s.setLeagueChosen(n, v))),
        ],
      ),
    );
  }
}
