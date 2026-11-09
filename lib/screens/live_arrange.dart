import 'package:flutter/material.dart';

import '../core/data/channel_data.dart';
import '../core/data/channel_edit_data.dart';
import '../core/data/explore_data.dart';
import '../core/db.dart';
import '../core/sources/normalize.dart';
import '../ui/look.dart';
import 'channel_dialogs.dart' show tellUndo;
import 'live_explore.dart';

/// A button under Live's groups, which shrinks rather than spill out of a
/// narrow panel.
Widget fitTag(Widget tag) => FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: tag);

/// Live's channel groups, dragged into the order wanted, or sorted in one press.
/// Each change is saved at once, and the Guide keeps the same order.
class ArrangeGroups extends StatefulWidget {
  const ArrangeGroups({super.key, required this.groups, required this.onDone});
  final List<Row0> groups;
  final VoidCallback onDone;
  @override
  State<ArrangeGroups> createState() => _ArrangeGroupsState();
}

class _ArrangeGroupsState extends State<ArrangeGroups> {
  // Folds move as one block; an open fold's groups move inside it.
  late var _units = foldGroups(widget.groups);
  final _open = <String>{};
  String? _closedByPress;
  bool _hiddenOpen = false;

  List<Row0> get _flat => [for (final (_, list) in _units) ...list];

  // What the list shows: a fold's row (null group), its groups when open, loose groups.
  List<(int, Row0?)> get _rows => [
    for (var u = 0; u < _units.length; u++)
      if (_units[u].$1 == null)
        (u, _units[u].$2.single)
      else ...[
        (u, null),
        if (_open.contains(_units[u].$1!.key))
          for (final g in _units[u].$2) (u, g),
      ],
  ];

  void _save() => context.storeOnce.setGroupOrder([for (final g in _flat) g['id'] as int]);

  void _move(int from, int to) {
    _closedByPress = null;
    final rows = _rows;
    final (u, g) = rows[from];
    final rest = [...rows]..removeAt(from);
    final before = rest.take(to);
    setState(() {
      if (g == null || _units[u].$1 == null) {
        // A whole block lands after the blocks whose first row sits above it.
        final at = before.where((r) => r.$2 == null || _units[r.$1].$1 == null).length;
        _units.insert(at, _units.removeAt(u));
      } else {
        final list = _units[u].$2;
        final at = before.where((r) => r.$1 == u && r.$2 != null).length;
        list.remove(g);
        list.insert(at.clamp(0, list.length), g);
      }
    });
    _save();
  }

  void _sort(int Function(Row0 a, Row0 b) by) {
    setState(() => _units = foldGroups(_flat..sort(by)));
    _save();
  }

  void _provider() {
    final s = context.storeOnce;
    s.setGroupOrder(null);
    setState(() => _units = foldGroups(s.categories('live')));
  }

  static String _name(Row0 g) => plainLabel('${g['name']}').toLowerCase();

  // A right-click sends a country or loose group to the top or the bottom of
  // the list, or a group inside a country to the top or bottom of that country.
  Future<void> _ends(int u, Row0? g, Offset at) async {
    final over = Overlay.of(context, rootOverlay: true).context.findRenderObject()! as RenderBox;
    final inner = g != null && _units[u].$1 != null;
    final where = inner ? ' of ${_units[u].$1!.name}' : '';
    final top = await showMenu<bool>(
      context: context,
      useRootNavigator: true,
      position: RelativeRect.fromLTRB(at.dx, at.dy, over.size.width - at.dx, over.size.height - at.dy),
      items: [
        PopupMenuItem(value: true, height: 42, child: Text('Move to the top$where', style: ts(14.5))),
        PopupMenuItem(value: false, height: 42, child: Text('Move to the bottom$where', style: ts(14.5))),
      ],
    );
    if (top == null || !mounted) return;
    setState(() {
      if (inner) {
        final list = _units[u].$2..remove(g);
        top ? list.insert(0, g) : list.add(g);
      } else {
        final unit = _units.removeAt(u);
        top ? _units.insert(0, unit) : _units.add(unit);
      }
    });
    _save();
  }

  // Hides [ids] here without a trip to Clean up, with Undo.
  void _hide(List<int> ids, String name) {
    final s = context.storeOnce;
    s.hideGroups(ids);
    setState(() {
      for (final (_, list) in _units) {
        list.removeWhere((g) => ids.contains(g['id']));
      }
      _units.removeWhere((u) => u.$2.isEmpty);
    });
    tellUndo(context, 'Hidden $name', undo: () {
      s.restoreGroups(ids);
      if (mounted) setState(() => _units = foldGroups(s.categories('live')));
    });
  }

  // The groups hidden so far, at the end of the list, each with an eye to bring it back.
  Widget? _hidden() {
    final s = context.storeOnce;
    final gone = s.hiddenGroups();
    if (gone.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Folded away until asked for, so a long list of hidden groups stays out of the way.
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _hiddenOpen = !_hiddenOpen),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Row(
              children: [
                Text('Hidden groups', style: ts(13, w: FontWeight.w600, c: Ink0.dim)),
                const SizedBox(width: 6),
                Text('${gone.length}', style: ts(12.5, c: Ink0.faint)),
                const Spacer(),
                Icon(_hiddenOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: Ink0.dim),
              ],
            ),
          ),
        ),
        if (_hiddenOpen)
          for (final g in gone)
          Opacity(
            opacity: 0.6,
            child: Container(
              height: 40,
              margin: const EdgeInsets.only(bottom: 2),
              padding: const EdgeInsets.only(left: 12, right: 4),
              decoration: BoxDecoration(color: Ink0.panel, borderRadius: BorderRadius.circular(9)),
              child: Row(
                children: [
                  Expanded(child: Text(plainLabel('${g['name']}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5))),
                  Text('${g['n']}', style: ts(12.5, c: Ink0.faint)),
                  IconButton(
                    tooltip: 'Show again',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    icon: const Icon(Icons.visibility_off_rounded, color: Ink0.dim),
                    onPressed: () {
                      s.restoreGroups([g['id'] as int]);
                      setState(() => _units = foldGroups(s.categories('live')));
                    },
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _row(Widget? lead, String label, int n, {Widget? trail, double indent = 0, VoidCallback? onTap, VoidCallback? hide}) => MouseRegion(
    cursor: SystemMouseCursors.grab,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        height: 42,
        margin: EdgeInsets.only(bottom: 2, left: indent),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: Ink0.panel, borderRadius: BorderRadius.circular(9)),
        child: Row(
          children: [
            const Icon(Icons.drag_indicator_rounded, size: 17, color: Ink0.faint),
            const SizedBox(width: 6),
            if (lead != null) ...[lead, const SizedBox(width: 8)],
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14))),
            const SizedBox(width: 6),
            Text('$n', style: ts(12.5, c: Ink0.faint)),
            if (hide != null) ...[
              const SizedBox(width: 2),
              IconButton(tooltip: 'Hide', visualDensity: VisualDensity.compact, iconSize: 16, onPressed: hide, icon: const Icon(Icons.visibility_rounded, color: Ink0.dim)),
            ],
            if (trail != null) ...[const SizedBox(width: 4), trail],
          ],
        ),
      ),
    ),
  );

  Widget _item(int u, Row0? g) {
    final f = _units[u].$1;
    if (f == null) return _row(null, plainLabel('${g!['name']}'), g['n'] as int, hide: () => _hide([g['id'] as int], plainLabel('${g['name']}')));
    if (g != null) {
      final c = f.country == null ? countryOf('${g['name']}') : null;
      return _row(c == null ? null : foldMark(Fold(c.code, c.name, country: c), small: true), foldLabel(f, '${g['name']}'), g['n'] as int, indent: 18, hide: () => _hide([g['id'] as int], plainLabel('${g['name']}')));
    }
    final open = _open.contains(f.key);
    // An open fold closes as soon as it is pressed, before any drag starts, so
    // dragging it moves the whole block rather than landing among its own groups.
    // That press is also the tap that closes it.
    return Listener(
      onPointerDown: (_) {
        if (!_open.contains(f.key)) return;
        _closedByPress = f.key;
        setState(() => _open.remove(f.key));
      },
      child: _row(
        foldMark(f),
        f.name,
        _units[u].$2.fold<int>(0, (t, x) => t + (x['n'] as int)),
        trail: Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 17, color: Ink0.dim),
        hide: () => _hide([for (final g in _units[u].$2) g['id'] as int], f.name),
        onTap: () {
          if (_closedByPress == f.key) {
            _closedByPress = null;
            return;
          }
          setState(() => _open.add(f.key));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(11, 6, 8, 10),
        child: Text('Drag groups into the order you want. A country moves with all its groups; open it to order them. Live and the Guide keep it.', style: ts(12.5, c: Ink0.dim)),
      ),
      Expanded(
        child: ReorderableListView.builder(
          buildDefaultDragHandles: false,
          itemCount: _rows.length,
          onReorderItem: _move,
          itemBuilder: (_, i) {
            final (u, g) = _rows[i];
            final key = g == null ? 'f${_units[u].$1!.key}' : '${g['id']}';
            return ReorderableDragStartListener(
              key: ValueKey(key),
              index: i,
              child: GestureDetector(onSecondaryTapUp: (d) => _ends(u, g, d.globalPosition), child: _item(u, g)),
            );
          },
          footer: _hidden(),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          fitTag(Tag('A to Z', onTap: () => _sort((a, b) => _name(a).compareTo(_name(b))))),
          fitTag(Tag('Most channels', onTap: () => _sort((a, b) => (b['n'] as int).compareTo(a['n'] as int)))),
          fitTag(Tag('Provider order', onTap: _provider)),
          fitTag(Tag('Done', on: true, icon: Icons.check_rounded, onTap: widget.onDone)),
        ],
      ),
    ],
  );
}
