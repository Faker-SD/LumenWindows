import 'package:flutter/material.dart';

import '../core/data/channel_edit_data.dart';
import '../core/db.dart';
import '../core/sources/normalize.dart';
import '../ui/look.dart';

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
  late final _list = widget.groups.toList();

  void _save() => context.storeOnce.setGroupOrder([for (final g in _list) g['id'] as int]);

  void _move(int from, int to) {
    setState(() => _list.insert(to, _list.removeAt(from)));
    _save();
  }

  void _sort(int Function(Row0 a, Row0 b) by) {
    setState(() => _list.sort(by));
    _save();
  }

  void _provider() {
    final s = context.storeOnce;
    s.setGroupOrder(null);
    setState(
      () => _list
        ..clear()
        ..addAll(s.categories('live')),
    );
  }

  static String _name(Row0 g) => plainLabel('${g['name']}').toLowerCase();

  Widget _row(Row0 g) => MouseRegion(
    cursor: SystemMouseCursors.grab,
    child: Container(
      height: 42,
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(color: Ink0.panel, borderRadius: BorderRadius.circular(9)),
      child: Row(
        children: [
          const Icon(Icons.drag_indicator_rounded, size: 17, color: Ink0.faint),
          const SizedBox(width: 6),
          Expanded(child: Text(plainLabel('${g['name']}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14))),
          const SizedBox(width: 6),
          Text('${g['n']}', style: ts(12.5, c: Ink0.faint)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(11, 6, 8, 10),
        child: Text('Drag groups into the order you want. Live and the Guide keep it.', style: ts(12.5, c: Ink0.dim)),
      ),
      Expanded(
        child: ReorderableListView.builder(
          buildDefaultDragHandles: false,
          itemCount: _list.length,
          onReorderItem: _move,
          itemBuilder: (_, i) => ReorderableDragStartListener(key: ValueKey(_list[i]['id']), index: i, child: _row(_list[i])),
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
