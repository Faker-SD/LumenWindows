import 'package:flutter/material.dart';

import '../ui/look.dart';

/// Sports' one key for how it looks (the owner, 2026-12-08: one key with every look inside, in place of three):
/// the page (the board or the classic one), the cards (in the teams' colours or the phone's dark ones, which every
/// scoreboard in the app then takes) and, on the board, one or two games a row.
class SportsLookKey extends StatelessWidget {
  const SportsLookKey({super.key, this.radius = 20});
  final double radius;

  static const page = 'sports.look', cards = 'sports.board_card', cols = 'sports.board_cols';

  Future<void> _open(BuildContext c) async {
    final s = c.storeOnce;
    final box = c.findRenderObject() as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height + 6));
    final board = s.pref(page) == 'board', rows = s.pref(cards) == 'rows', two = s.pref(cols) == '2';
    PopupMenuEntry<String> head(String t) => PopupMenuItem<String>(enabled: false, height: 30, child: Text(t, style: ts(12, w: FontWeight.w700, c: Ink0.dim)));
    PopupMenuEntry<String> item(String v, String t, IconData icon, bool on) => PopupMenuItem<String>(
          value: v,
          child: Row(children: [
            Icon(icon, size: 19, color: on ? c.accent : Ink0.text),
            const SizedBox(width: 12),
            Expanded(child: Text(t, style: ts(14.5, w: on ? FontWeight.w700 : FontWeight.w500, c: on ? c.accent : Ink0.text))),
            if (on) Icon(Icons.check_rounded, size: 18, color: c.accent),
          ]),
        );
    final v = await showMenu<String>(
      context: c,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      color: Ink0.solid,
      items: [
        head('PAGE'),
        item('page:board', 'Board', Icons.view_list_rounded, board),
        item('page:classic', 'Classic', Icons.dashboard_rounded, !board),
        const PopupMenuDivider(),
        head('CARDS'),
        item('cards:colors', 'Teams\' colours', Icons.palette_outlined, !rows),
        item('cards:rows', 'Dark, with colour strips', Icons.view_day_rounded, rows),
        if (board) ...[
          const PopupMenuDivider(),
          head('GAMES A ROW'),
          item('cols:1', 'One', Icons.view_agenda_rounded, !two),
          item('cols:2', 'Two', Icons.grid_view_rounded, two),
        ],
      ],
    );
    if (v == null) return;
    final i = v.indexOf(':');
    final key = switch (v.substring(0, i)) { 'page' => page, 'cards' => cards, _ => cols };
    s.setPref(key, v.substring(i + 1));
  }

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Look',
        child: Builder(
          builder: (c) => Card0(onTap: () => _open(c), radius: radius, pad: const EdgeInsets.all(9), child: const Icon(Icons.palette_outlined, size: 20)),
        ),
      );
}
