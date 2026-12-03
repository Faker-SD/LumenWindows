import 'dart:async';

import 'package:flutter/material.dart';

import 'look.dart';

/// Moves [from] to where [to] is in [order]. Dropped on a title further down,
/// it lands after that one; further up, before it.
List<String> movedTo(List<String> order, String from, String to) {
  final out = [...order];
  final i = out.indexOf(from);
  final j = out.indexOf(to);
  if (i < 0 || j < 0 || i == j) return out;
  out.removeAt(i);
  out.insert(j, from);
  return out;
}

/// Scrolls a list while something is dragged near its top or bottom edge,
/// so an item can travel further than one screen.
class EdgeScroll {
  EdgeScroll(this.page, {this.top = 0});
  final ScrollController page;

  /// How much of the list's top a pinned header covers. It can change.
  double top;
  Timer? _tick;
  double? _y;

  void start() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 16), (_) {
      final y = _y;
      if (y == null || !page.hasClients) return;
      final box = page.position.context.storageContext.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) return;
      final from = box.localToGlobal(Offset.zero).dy + top;
      final to = box.localToGlobal(Offset(0, box.size.height)).dy;
      final zone = ((to - from) / 6).clamp(24.0, 70.0);
      final step = y < from + zone ? -16.0 : (y > to - zone ? 16.0 : 0.0);
      if (step != 0) page.jumpTo((page.offset + step).clamp(0, page.position.maxScrollExtent));
    });
  }

  void at(double y) => _y = y;

  void stop() {
    _tick?.cancel();
    _tick = null;
    _y = null;
  }
}

/// A title or row that can be picked up and dropped on another to put it
/// there, such as a section on Sports or a channel group on Live. A line
/// shows where it will land.
class DragTitle extends StatelessWidget {
  const DragTitle({super.key, required this.id, required this.label, required this.order, required this.onMove, required this.edge, required this.child, this.hint = true});
  final String id;
  final String label;

  /// Every section's id, in the order on the page.
  final List<String> order;
  final void Function(String from, String to) onMove;
  final EdgeScroll edge;
  final Widget child;

  /// Says "Drag to move" on a long hover. A list of many rows leaves it off.
  final bool hint;

  @override
  Widget build(BuildContext context) => DragTarget<String>(
    onWillAcceptWithDetails: (d) => d.data != id,
    // stopped here too: the row picked up can be rebuilt elsewhere by the move, and then never hears its
    // drag end, so the list went on scrolling up by itself (the owner, 2026-12-03)
    onAcceptWithDetails: (d) {
      edge.stop();
      onMove(d.data, id);
    },
    builder: (context, over, _) {
      final from = over.isEmpty ? -1 : order.indexOf('${over.first}');
      final below = from >= 0 && from < order.indexOf(id);
      final line = BorderSide(color: context.accent, width: 2);
      return DecoratedBox(
        decoration: BoxDecoration(border: Border(top: from >= 0 && !below ? line : BorderSide.none, bottom: below ? line : BorderSide.none)),
        child: Draggable<String>(
          data: id,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: edge.start,
          onDragUpdate: (d) => edge.at(d.globalPosition.dy),
          onDragEnd: (_) => edge.stop(),
          onDragCompleted: edge.stop,
          onDraggableCanceled: (_, _) => edge.stop(),
          feedback: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: ShapeDecoration(color: Ink0.solidRaised, shape: squircle(12)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.drag_indicator_rounded, size: 18, color: Ink0.dim),
                  const SizedBox(width: 6),
                  Text(label, style: ts(16, w: FontWeight.w600)),
                ],
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.35, child: child),
          child: MouseRegion(cursor: SystemMouseCursors.grab, child: hint ? Tooltip(message: 'Drag to move', waitDuration: const Duration(milliseconds: 800), child: child) : child),
        ),
      );
    },
  );
}
