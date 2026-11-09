import 'package:flutter/material.dart';

import 'look.dart';
import 'tv.dart' show TvMenu;

/// A small control for choosing one of a few views. The thumb slides across.
class Picker0<T> extends StatefulWidget {
  const Picker0({super.key, required this.items, required this.value, required this.onPick, this.onMenu, this.leading});
  final Map<T, String> items;
  final T value;
  final ValueChanged<T> onPick;

  /// A right click, or the remote's menu key, on one choice. [at] is where the
  /// pointer was; with none, the menu opens under the choice in [c].
  final void Function(BuildContext c, T value, Offset? at)? onMenu;

  /// A small picture before a choice's words, such as a league's flag.
  final Widget? Function(T value)? leading;
  @override
  State<Picker0<T>> createState() => _Picker0State<T>();
}

class _Picker0State<T> extends State<Picker0<T>> {
  final _row = GlobalKey();
  final _keys = <T, GlobalKey>{};
  Rect? _thumb;

  void _measure() {
    if (!mounted) return;
    final from = _row.currentContext?.findRenderObject() as RenderBox?;
    final box = _keys[widget.value]?.currentContext?.findRenderObject() as RenderBox?;
    if (from == null || box == null) return;
    final next = box.localToGlobal(Offset.zero, ancestor: from) & box.size;
    if (next != _thumb) setState(() => _thumb = next);
  }

  Widget _label(T value, String text) {
    final lead = widget.leading?.call(value);
    if (lead == null) return Text(text);
    return Row(mainAxisSize: MainAxisSize.min, children: [lead, const SizedBox(width: 6), Text(text)]);
  }

  Widget _withMenu(T value, Widget child) {
    final menu = widget.onMenu;
    if (menu == null) return child;
    return Builder(
      builder: (c) => TvMenu(
        onMenu: () => menu(c, value, null),
        child: GestureDetector(behavior: HitTestBehavior.translucent, onSecondaryTapUp: (d) => menu(c, value, d.globalPosition), child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final t = _thumb;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(10)),
      child: Stack(
        children: [
          if (t != null)
            AnimatedPositioned(
              left: t.left,
              top: t.top,
              width: t.width,
              height: t.height,
              duration: motion(context, slide),
              curve: ease,
              child: DecoratedBox(decoration: ShapeDecoration(color: Ink0.hover, shape: squircle(8))),
            ),
          Row(
            key: _row,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in widget.items.entries)
                KeyedSubtree(
                  key: _keys[e.key] ??= GlobalKey(),
                  child: _withMenu(e.key, Card0(
                    onTap: () => widget.onPick(e.key),
                    instant: true,
                    radius: 8,
                    color: Colors.transparent,
                    hoverColor: e.key == widget.value ? Colors.transparent : null,
                    pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
                    child: AnimatedDefaultTextStyle(
                      duration: snap,
                      style: ts(13, w: FontWeight.w500, c: e.key == widget.value ? Ink0.text : Ink0.dim),
                      child: _label(e.key, e.value),
                    ),
                  )),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
