import 'package:flutter/material.dart';

import '../core/brain/teams.dart';
import '../core/data/sports_data.dart';
import '../core/data/sports_layout_data.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'game_card.dart' show sportIcon;
import 'sports_competitions.dart';
import 'sports_leagues.dart';

/// Show, hide and reorder the Sports page's sections. Rows can be dragged, and
/// the arrow buttons do the same job for a keyboard or remote. A TV, which has
/// no dragging on the page, also orders All's sport rows here, and opens each
/// sport's leagues.
Future<void> showCustomizeSports(BuildContext context) => showDialog<void>(context: context, builder: (_) => const _Customize());

class _Customize extends StatefulWidget {
  const _Customize();
  @override
  State<_Customize> createState() => _CustomizeState();
}

class _CustomizeState extends State<_Customize> {
  late List<SportsSection> _list = context.storeOnce.sportsLayout();
  late List<String> _rows = _sportRows();

  // Every scheduled sport's row on All, hidden ones too, in the order last set,
  // so moving one leaves the others where they were.
  List<String> _sportRows() {
    final s = context.storeOnce;
    final saved = [for (final k in s.allOrder) if (k.startsWith('sport:')) k.substring('sport:'.length)];
    return orderedLike(sportsInOrder(s.favoriteSports), saved);
  }

  void _save() {
    context.storeOnce.saveSportsLayout(_list);
    setState(() {});
  }

  void _move(int from, int to) {
    _list.insert(to, _list.removeAt(from));
    _save();
    keepFocusInView();
  }

  void _step(int i, int by) {
    if (i + by >= 0 && i + by < _list.length) _move(i, i + by);
  }

  // Swaps a shown sport with the next shown one either way, past any hidden.
  void _moveRow(List<String> shown, int i, int by) {
    final j = i + by;
    if (j < 0 || j >= shown.length) return;
    final a = _rows.indexOf(shown[i]);
    final b = _rows.indexOf(shown[j]);
    setState(() {
      _rows[a] = shown[j];
      _rows[b] = shown[i];
    });
    context.storeOnce.saveAllOrder([for (final x in _rows) 'sport:$x']);
    keepFocusInView();
  }

  Widget _row(int i) {
    final sec = _list[i];
    return Padding(
      key: ValueKey(sec.id),
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          if (!isTv)
            SizedBox(
              width: 30,
              child: ReorderableDragStartListener(index: i, child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Icon(Icons.drag_indicator_rounded, size: 19, color: Ink0.faint))),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sec.label, style: ts(15, w: FontWeight.w500, c: sec.on ? Ink0.text : Ink0.faint)),
                Text(sportsNotes[sec.id] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.dim)),
              ],
            ),
          ),
          // A remote starts on the first Move up, not on the taller switch
          // beside it, which would otherwise count as the top left.
          if (i == 0) TvStart(child: moveKeys(i, _list.length, (by) => _step(i, by))) else moveKeys(i, _list.length, (by) => _step(i, by)),
          const SizedBox(width: 6),
          Switch(
            value: sec.on,
            onChanged: (v) {
              sec.on = v;
              _save();
            },
          ),
        ],
      ),
    );
  }

  Widget _sportRow(List<String> shown, int i) {
    final sport = shown[i];
    final leagues = leagueList.where((l) => l.sport == sport).length;
    return Padding(
      key: ValueKey('sport:$sport'),
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Icon(sportIcon(sport), size: 19, color: Ink0.dim),
          const SizedBox(width: 12),
          Expanded(child: Text(sport, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w500))),
          if (leagues >= 2) ...[Tag('Leagues', icon: Icons.tune_rounded, onTap: () => showCustomizeLeagues(context, sport)), const SizedBox(width: 8)],
          moveKeys(i, shown.length, (by) => _moveRow(shown, i, by)),
        ],
      ),
    );
  }

  // A remote has no drag, and its rows stay the same rows as they move, so
  // focus goes with the one it is on.
  Widget _tvList() {
    final hidden = context.store.hiddenSports.toSet();
    final shown = [for (final x in _rows) if (!hidden.contains(x)) x];
    return SingleChildScrollView(
      padding: tvListPad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _list.length; i++) _row(i),
          Padding(padding: const EdgeInsets.only(top: 18, bottom: 2), child: Text('Sport rows on All', style: ts(16, w: FontWeight.w600))),
          Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('The order of the sports on the All page. Leagues puts a sport\'s leagues in order and hides them.', style: ts(12.5, c: Ink0.dim))),
          for (var i = 0; i < shown.length; i++) _sportRow(shown, i),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: SizedBox(
      width: 560,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Customize Sports', style: ts(21, w: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Choose what comes first, and what to leave out. A section with no games stays out of the way.', style: ts(14, c: Ink0.dim)),
            const SizedBox(height: 16),
            Flexible(
              child: isTv
                  ? _tvList()
                  : ReorderableListView.builder(
                      shrinkWrap: true,
                      buildDefaultDragHandles: false,
                      itemCount: _list.length,
                      onReorderItem: _move,
                      itemBuilder: (_, i) => _row(i),
                    ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton(
                  onPressed: () {
                    final s = context.storeOnce..resetSportsLayout();
                    setState(() {
                      _list = s.sportsLayout();
                      _rows = _sportRows();
                    });
                  },
                  child: Text('Reset', style: ts(14.5, c: Ink0.dim)),
                ),
                const Spacer(),
                // More competitions, sport by sport (the owner's ask, 2026-12-02).
                TextButton.icon(
                  onPressed: () => showChooseCompetitions(context),
                  icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
                  label: Text('Choose competitions', style: ts(14.5, w: FontWeight.w500)),
                ),
                const SizedBox(width: 6),
                TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('Done', style: ts(14.5, w: FontWeight.w500, c: context.accent))),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
