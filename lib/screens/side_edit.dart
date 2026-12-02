import 'package:flutter/material.dart';

import '../core/data/look_data.dart';
import '../ui/look.dart';
import '../ui/reorder.dart';
import 'nav.dart';
import 'sports_hidden.dart' show menuAt;

// The side menu, edited where it is: drag a place up or down within its group,
// right-click it to hide it, and bring hidden places back from the Hidden row.
// Settings, Appearance keeps the same order and the same hidden set.

// The sidebar is short and does not scroll while dragging, so its edge scroll
// is never attached.
final _still = EdgeScroll(ScrollController());

String _label(String path) => [for (final (_, items) in menuNav) ...items].where((n) => n.$1 == path).firstOrNull?.$2 ?? path;

/// One place in the side menu, made draggable within [group] and hideable.
/// [group] is that group's paths in their current order.
Widget sideEditable(BuildContext context, String path, String label, List<String> group, Widget child) => Builder(
  builder: (c) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onSecondaryTapUp: (d) => _hideMenu(c, path, label, d.globalPosition),
    child: DragTitle(
      id: path,
      label: label,
      order: group,
      edge: _still,
      hint: false,
      onMove: (from, to) {
        final i = group.indexOf(from);
        final j = group.indexOf(to);
        if (i >= 0 && j >= 0) c.storeOnce.moveMenu(group, i, j - i);
      },
      child: child,
    ),
  ),
);

Future<void> _hideMenu(BuildContext c, String path, String label, Offset at) async {
  final s = c.storeOnce;
  final pick = await menuAt(c, at, [(Icons.visibility_off_outlined, 'Hide $label')]);
  if (pick == 0) s.setMenuShown(path, false);
}

/// The row under the menu while anything is hidden. Pressing it lists the
/// hidden places, and picking one shows it again.
class HiddenMenuRow extends StatelessWidget {
  const HiddenMenuRow({super.key, required this.labels, required this.height});
  final bool labels;
  final double height;

  Future<void> _open(BuildContext c) async {
    final s = c.storeOnce;
    final hidden = [for (final (_, items) in menuNav) for (final n in items) if (s.menuHiddenByPerson.contains(n.$1)) n.$1];
    final pick = await menuAt(c, null, [for (final p in hidden) (Icons.visibility_outlined, 'Show ${_label(p)}')]);
    if (pick != null && pick < hidden.length) s.setMenuShown(hidden[pick], true);
  }

  @override
  Widget build(BuildContext context) {
    final n = context.store.menuHiddenByPerson.length;
    return SizedBox(
      height: height,
      child: Builder(
        builder: (c) => Card0(
          onTap: () => _open(c),
          radius: 9,
          color: Colors.transparent,
          hoverColor: Ink0.panel,
          pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisAlignment: labels ? MainAxisAlignment.start : MainAxisAlignment.center,
            children: [
              const Icon(Icons.visibility_off_outlined, size: 18, color: Ink0.faint),
              if (labels) ...[const SizedBox(width: 12), Expanded(child: Text('Hidden ($n)', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, c: Ink0.faint)))],
            ],
          ),
        ),
      ),
    );
  }
}
