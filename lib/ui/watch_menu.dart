import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'look.dart';
import 'tv.dart';
import 'watch_look.dart';

/// Opens a short list just under the widget at [anchor], in Movies & Shows'
/// look, with a check by [current]. Gives the index picked, or null when it
/// was closed with Back, Escape or a press outside. The current choice takes
/// focus, so arrows and OK work at once on a remote or a keyboard.
Future<int?> showWatchMenu(BuildContext anchor, {required List<String> labels, required int current, String? name}) =>
    Navigator.of(anchor, rootNavigator: true).push(_MenuRoute(at: _under(anchor), labels: labels, on: {current}, name: name));

/// Opens the same list with a box by each row that turns on and off. It stays
/// open after each press, so several can be picked; Back, Escape or a press
/// outside closes it. [on] are the rows on now, and [toggle] is told each row
/// pressed and gives the rows on after it. Focus stays on the row pressed.
Future<void> showWatchChecks(BuildContext anchor, {required List<String> labels, required Set<int> on, required Set<int> Function(int i) toggle, String? name}) =>
    Navigator.of(anchor, rootNavigator: true).push(_MenuRoute(at: _under(anchor), labels: labels, on: on, toggle: toggle, name: name));

// Placed inside the root overlay, because a TV's canvas is scaled.
Rect _under(BuildContext anchor) {
  final box = anchor.findRenderObject()! as RenderBox;
  final over = Overlay.of(anchor, rootOverlay: true).context.findRenderObject()! as RenderBox;
  return Rect.fromPoints(box.localToGlobal(Offset.zero, ancestor: over), box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: over));
}

class _MenuRoute extends PopupRoute<int> {
  _MenuRoute({required this.at, required this.labels, required this.on, this.toggle, this.name});
  final Rect at;
  final List<String> labels;
  final Set<int> on;
  final Set<int> Function(int i)? toggle;
  final String? name;

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String? get barrierLabel => 'Close';
  @override
  Duration get transitionDuration => Duration.zero;
  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) => CustomSingleChildLayout(
    delegate: _Spot(at),
    child: _Panel(labels: labels, on: on, toggle: toggle, name: name, onPick: (i) => Navigator.of(context).pop(i)),
  );
}

// Just under the pill, holding its top edge, and kept inside the window.
class _Spot extends SingleChildLayoutDelegate {
  _Spot(this.at);
  final Rect at;
  static const _gap = 8.0;
  static const _edge = 12.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) {
    final room = math.max(120.0, c.maxHeight - at.bottom - _gap - _edge);
    final wide = math.min(320.0, c.maxWidth - _edge * 2);
    return BoxConstraints(minWidth: math.min(math.max(at.width, 200.0), wide), maxWidth: wide, maxHeight: room);
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final left = at.left.clamp(_edge, math.max(_edge, size.width - child.width - _edge)).toDouble();
    return Offset(left, at.bottom + _gap);
  }

  @override
  bool shouldRelayout(_Spot old) => old.at != at;
}

class _Panel extends StatefulWidget {
  const _Panel({required this.labels, required this.on, required this.onPick, this.toggle, this.name});
  final List<String> labels;
  final Set<int> on;
  final ValueChanged<int> onPick;
  final Set<int> Function(int i)? toggle;
  final String? name;

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  late Set<int> _on = widget.on;
  // Focus starts on the first row that is on, read once.
  late final int _start = _on.isEmpty ? 0 : _on.reduce(math.min);

  void _press(int i) {
    final toggle = widget.toggle;
    if (toggle == null) return widget.onPick(i);
    setState(() => _on = toggle(i));
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.name,
    explicitChildNodes: true,
    child: Material(
      type: MaterialType.transparency,
      child: Container(
        key: const ValueKey('watch menu'),
        decoration: BoxDecoration(
          color: W0.surface,
          borderRadius: BorderRadius.circular(isTv ? 12 : W0.cardR),
          border: Border.all(color: W0.line),
          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 24, offset: Offset(0, 10))],
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: IntrinsicWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, l) in widget.labels.indexed) _Row(l, on: _on.contains(i), box: widget.toggle != null, first: i == _start, onTap: () => _press(i)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row(this.label, {required this.on, required this.box, required this.first, required this.onTap});
  final String label;
  final bool on;

  /// A box that turns on and off, rather than a check by the one choice.
  final bool box;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Semantics(
      selected: box ? null : on,
      checked: box ? on : null,
      button: true,
      child: WFocus(
        onTap: onTap,
        autofocus: first,
        radius: 10,
        ring: false,
        builder: (_, lit) {
          final ink = lit && isTv ? W0.onAccent : W0.text;
          return AnimatedContainer(
            duration: motion(context, quick),
            padding: const EdgeInsets.fromLTRB(10, 11, 18, 11),
            decoration: BoxDecoration(color: lit ? (isTv ? W0.accent : W0.variant) : const Color(0x00000000), borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                SizedBox(width: box ? 30 : 26, child: box ? Align(alignment: Alignment.centerLeft, child: _Box(on: on, ink: ink)) : (on ? Icon(Icons.check_rounded, size: 18, color: ink) : null)),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15, w: on ? FontWeight.w700 : FontWeight.w500, c: ink))),
              ],
            ),
          );
        },
      ),
    ),
  );
}

// A small rounded box, filled with a check while on.
class _Box extends StatelessWidget {
  const _Box({required this.on, required this.ink});
  final bool on;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    width: 18,
    height: 18,
    decoration: BoxDecoration(
      color: on ? ink : const Color(0x00000000),
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: on ? ink : W0.text3, width: 1.5),
    ),
    child: on ? Icon(Icons.check_rounded, size: 14, color: ink == W0.text ? W0.surface : W0.accent) : null,
  );
}
