import 'package:flutter/material.dart';

import '../core/brain/teams.dart';
import '../core/data/sports_data.dart';
import '../core/data/sports_layout_data.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'sports_fold.dart';

/// A sport's leagues, put in the order wanted and hidden or shown with a
/// press. The row of leagues and the league titles on the page keep it.
/// Opened from a right click on Leagues in the row of leagues, or on a remote
/// by holding OK there, or from Customize on a TV.
Future<void> showCustomizeLeagues(BuildContext context, String sport) => showDialog<void>(context: context, builder: (_) => _Leagues(sport));

/// After a row moves, keeps a remote's focus, which went with it, in view.
void keepFocusInView() {
  if (!isTv) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final c = FocusManager.instance.primaryFocus?.context;
    if (c != null && c.mounted) revealFocus(c);
  });
}

/// Move up and Move down for a row [i] of [n]. A desktop's turn off at the
/// ends. A TV's stay pressable there and do nothing, since a key that turns
/// itself off drops a remote's focus.
Widget moveKeys(int i, int n, void Function(int by) move) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    IconButton(tooltip: 'Move up', onPressed: i > 0 || isTv ? () => move(-1) : null, icon: Icon(Icons.keyboard_arrow_up_rounded, size: 20, color: i > 0 ? null : Ink0.faint)),
    IconButton(tooltip: 'Move down', onPressed: i < n - 1 || isTv ? () => move(1) : null, icon: Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: i < n - 1 ? null : Ink0.faint)),
  ],
);

class _Leagues extends StatefulWidget {
  const _Leagues(this.sport);
  final String sport;
  @override
  State<_Leagues> createState() => _LeaguesState();
}

class _LeaguesState extends State<_Leagues> {
  // An extra competition shows here once it is chosen (Choose competitions).
  List<String> get _usual => [for (final l in leagueList) if (l.sport == widget.sport && (!extraLeagues.contains(l) || context.storeOnce.leagueChosen(l.name))) l.name];
  late List<String> _list = context.storeOnce.leagueOrder(widget.sport, _usual);

  void _move(int from, int to) {
    setState(() => _list.insert(to, _list.removeAt(from)));
    context.storeOnce.saveLeagueOrder(widget.sport, _list);
    keepFocusInView();
  }

  void _step(int i, int by) {
    if (i + by >= 0 && i + by < _list.length) _move(i, i + by);
  }

  void _reset() {
    final s = context.storeOnce..resetLeagueOrder(widget.sport);
    for (final name in _usual) {
      s.setLeagueHidden(name, false);
    }
    setState(() => _list = s.leagueOrder(widget.sport, _usual));
  }

  Widget _row(int i, bool hidden) {
    final name = _list[i];
    final badge = leagueBadge(name);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        children: [
          if (!isTv) ...[const Icon(Icons.drag_indicator_rounded, size: 19, color: Ink0.faint), const SizedBox(width: 8)],
          if (badge != null) ...[Opacity(opacity: hidden ? 0.4 : 1, child: badge), const SizedBox(width: 10)],
          Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w500, c: hidden ? Ink0.faint : Ink0.text))),
          moveKeys(i, _list.length, (by) => _step(i, by)),
          IconButton(
            tooltip: hidden ? 'Show' : 'Hide',
            onPressed: () => context.storeOnce.setLeagueHidden(name, !hidden),
            icon: Icon(hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 19, color: hidden ? Ink0.faint : context.accent),
          ),
        ],
      ),
    );
    return Padding(
      key: ValueKey(name),
      padding: const EdgeInsets.only(bottom: 2),
      // The whole row is the handle, so a league is grabbed anywhere on it. A
      // TV has nothing to drag with.
      child: isTv ? row : ReorderableDragStartListener(index: i, child: MouseRegion(cursor: SystemMouseCursors.grab, child: row)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hidden = context.store.hiddenLeagues.toSet();
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 480,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Customize leagues', style: ts(21, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(isTv ? 'Move ${widget.sport} leagues into the order you want, and hide the ones you don\'t follow.' : 'Drag ${widget.sport} leagues into the order you want, and hide the ones you don\'t follow.', style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 14),
              Flexible(
                // A remote's rows stay the same rows as they move, so focus
                // goes with the league it is on.
                child: isTv
                    ? SingleChildScrollView(
                        padding: tvListPad,
                        child: Column(children: [for (var i = 0; i < _list.length; i++) _row(i, hidden.contains(_list[i]))]),
                      )
                    : ReorderableListView.builder(
                        shrinkWrap: true,
                        buildDefaultDragHandles: false,
                        itemCount: _list.length,
                        onReorderItem: _move,
                        itemBuilder: (_, i) => _row(i, hidden.contains(_list[i])),
                      ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  TextButton(onPressed: _reset, child: Text('Reset', style: ts(14.5, c: Ink0.dim))),
                  const Spacer(),
                  TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('Done', style: ts(14.5, w: FontWeight.w500, c: context.accent))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
