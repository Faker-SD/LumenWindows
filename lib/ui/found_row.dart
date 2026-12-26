import 'package:flutter/material.dart';

/// A page opened from Settings' search: it goes down to the row called [label] and lights it for a moment, so what
/// was looked for is there to be touched. A page without that row just opens.
class FoundRow extends StatefulWidget {
  const FoundRow({super.key, required this.label, required this.child, this.light = const Color(0xFFFF6A3D)});
  final String label;
  final Widget child;
  final Color light;
  @override
  State<FoundRow> createState() => _FoundRowState();
}

class _FoundRowState extends State<FoundRow> {
  final _in = GlobalKey();
  Rect? _at;
  bool _lit = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _go());
  }

  /// The row's own words on the page (in a list, not in the bar at the top).
  Element? _row(Element root) {
    Element? hit;
    void look(Element e) {
      if (hit != null) return;
      final w = e.widget;
      if (w is Text && (w.data == widget.label || w.data == widget.label.toUpperCase()) && Scrollable.maybeOf(e, axis: Axis.vertical) != null) {
        hit = e;
        return;
      }
      e.visitChildElements(look);
    }

    root.visitChildElements(look);
    return hit;
  }

  ScrollableState? _list(Element root) {
    ScrollableState? hit;
    void look(Element e) {
      if (hit != null) return;
      if (e is StatefulElement && e.state is ScrollableState) {
        final s = e.state as ScrollableState;
        if (axisDirectionToAxis(s.axisDirection) == Axis.vertical && s.position.hasContentDimensions && s.position.maxScrollExtent > 0) {
          hit = s;
          return;
        }
      }
      e.visitChildElements(look);
    }

    root.visitChildElements(look);
    return hit;
  }

  Future<void> _go() async {
    // the page comes in first
    await Future<void>.delayed(const Duration(milliseconds: 320));
    for (var turn = 0; turn < 40; turn++) {
      final root = _in.currentContext as Element?;
      if (!mounted || root == null) return;
      final row = _row(root);
      if (row != null) {
        await Scrollable.ensureVisible(row, alignment: 0.35, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
        if (mounted && row.mounted) _light(row);
        return;
      }
      // further down than what's built yet
      final l = _list(root);
      if (l == null || l.position.pixels >= l.position.maxScrollExtent) {
        if (turn > 2) {
          // no such row: the page as it opens, not left at its foot
          if (l != null) l.position.jumpTo(0);
          return;
        }
      } else {
        l.position.jumpTo((l.position.pixels + l.position.viewportDimension * 0.8).clamp(0, l.position.maxScrollExtent));
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  Future<void> _light(Element row) async {
    final box = row.renderObject, all = context.findRenderObject(), list = Scrollable.of(row, axis: Axis.vertical).context.findRenderObject();
    if (box is! RenderBox || all is! RenderBox || list is! RenderBox) return;
    final at = box.localToGlobal(Offset.zero, ancestor: all) & box.size, side = list.localToGlobal(Offset.zero, ancestor: all) & list.size;
    setState(() {
      _at = Rect.fromLTRB(side.left + 6, at.top - 12, side.right - 6, at.bottom + 14);
      _lit = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    if (mounted) setState(() => _lit = false);
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.passthrough, children: [
        KeyedSubtree(key: _in, child: widget.child),
        if (_at != null)
          Positioned.fromRect(
            rect: _at!,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _lit ? 1 : 0,
                duration: const Duration(milliseconds: 420),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: widget.light.withValues(alpha: 0.16), border: Border.all(color: widget.light, width: 2), borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ),
      ]);
}
