import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/material.dart';

import '../core/device.dart';
import 'art.dart' show GlassKey;
import 'look.dart';
import 'strip_drag.dart';

/// A sideways row that may not fit. Arrows show on whichever side has more, a
/// mouse can drag it, and [wheel] turns the wheel into sideways movement, which
/// suits a row in a fixed header but would trap the page in a scrolling list.
class Strip0 extends StatefulWidget {
  const Strip0({super.key, required this.child, this.wheel = true, this.arrowsAt}) : builder = null;
  const Strip0.list({super.key, required ScrollableWidgetBuilder this.builder, this.wheel = true, this.arrowsAt}) : child = null;
  final Widget? child;

  /// For a long row built as it scrolls. It must use the controller it is given.
  final ScrollableWidgetBuilder? builder;
  final bool wheel;

  /// For a row of pictures: how far down from the row's top their middle is.
  /// The arrows then sit on that line, bigger and darker, so they show over a
  /// bright picture. Without it they are small glass keys on the row's middle.
  final double? arrowsAt;
  @override
  State<Strip0> createState() => _Strip0State();
}

typedef ScrollableWidgetBuilder = Widget Function(ScrollController controller);

class _Strip0State extends State<Strip0> {
  final _scroll = ScrollController();
  bool _back = false;
  bool _more = false;

  static const _key = 30.0;

  void _read(ScrollMetrics m) {
    final back = m.pixels > 1;
    final more = m.pixels < m.maxScrollExtent - 1;
    if (back != _back || more != _more) {
      setState(() {
        _back = back;
        _more = more;
      });
    }
  }

  void _page(int direction) {
    final p = _scroll.position;
    _scroll.animateTo((p.pixels + direction * p.viewportDimension * 0.7).clamp(0.0, p.maxScrollExtent), duration: motion(context, glide), curve: ease);
  }

  void _wheel(PointerSignalEvent e) {
    if (!widget.wheel || e is! PointerScrollEvent || !_scroll.hasClients || e.scrollDelta.dy == 0) return;
    final p = _scroll.position;
    if (p.maxScrollExtent <= 0) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) => _scroll.jumpTo((p.pixels + e.scrollDelta.dy).clamp(0.0, p.maxScrollExtent)));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // A remote scrolls by moving focus, so it needs no arrows, and they stay out of its way.
  Widget _arrow(bool left, bool show) {
    final icon = left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded;
    final tip = left ? 'Back' : 'More';
    void go() => _page(left ? -1 : 1);
    return ExcludeFocus(
      child: AnimatedOpacity(
        opacity: show ? 1 : 0,
        duration: quick,
        child: IgnorePointer(
          ignoring: !show,
          child: widget.arrowsAt == null ? GlassKey(icon, size: _key, tip: tip, onTap: go) : StripArrow(icon, tip: tip, onTap: go),
        ),
      ),
    );
  }

  List<Widget> _arrows() {
    final at = widget.arrowsAt;
    if (at == null) return [Positioned(left: 0, child: _arrow(true, _back)), Positioned(right: 0, child: _arrow(false, _more))];
    // Inside the row's ends, so neither is cut off at the window's edge.
    final top = at - StripArrow.size / 2;
    return [Positioned(left: StripArrow.inset, top: top, child: _arrow(true, _back)), Positioned(right: StripArrow.inset, top: top, child: _arrow(false, _more))];
  }

  @override
  Widget build(BuildContext context) {
    // A pop-up's row stops at the pop-up's edge, even on a TV, or it spills over
    // the page behind (the owner's report, 2026-11-06). A focused key keeps its
    // rim through the padding above and below.
    final popUp = ModalRoute.of(context) is PopupRoute;
    final row =
        widget.builder?.call(_scroll) ??
        SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          clipBehavior: popUp ? Clip.hardEdge : tvClip,
          padding: popUp ? tvListPad : null,
          child: widget.child,
        );
    return Listener(
      onPointerSignal: _wheel,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          NotificationListener<ScrollMetricsNotification>(
            onNotification: (n) {
              _read(n.metrics);
              return false;
            },
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (n) {
                _read(n.metrics);
                return false;
              },
              // A finger or a trackpad drags the row itself; a mouse goes through
              // MouseDrag, so a click that wobbles still opens the card.
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(dragDevices: touchDragDevices, scrollbars: false),
                child: MouseDrag(controller: _scroll, child: row),
              ),
            ),
          ),
          if (!isTv) ..._arrows(),
        ],
      ),
    );
  }
}

/// The round arrow over a row of pictures: a near-black circle with a thin
/// light ring, which shows over a bright picture and brightens under the mouse.
class StripArrow extends StatefulWidget {
  const StripArrow(this.icon, {super.key, required this.tip, required this.onTap});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;

  static const size = 48.0;

  /// How far in from the row's end it sits.
  static const inset = 8.0;
  @override
  State<StripArrow> createState() => _StripArrowState();
}

class _StripArrowState extends State<StripArrow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: widget.tip,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.08 : 1,
          duration: motion(context, quick),
          curve: ease,
          child: AnimatedContainer(
            duration: motion(context, quick),
            width: StripArrow.size,
            height: StripArrow.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _hover ? const Color(0xF2202228) : const Color(0xBF0A0A0C),
              border: Border.all(color: _hover ? const Color(0xB3FFFFFF) : const Color(0x47FFFFFF)),
              boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 2))],
            ),
            child: Icon(widget.icon, size: 28, color: Ink0.text),
          ),
        ),
      ),
    ),
  );
}

/// Lets a sideways row draw past its own box, for a card's lift and glow and
/// for cards scrolling out, but only [left] past its start: as far as the
/// page's own edge, so nothing slides under the side menu or a panel's edge.
class EdgeClip extends StatelessWidget {
  const EdgeClip({super.key, required this.left, this.over = 60, required this.child});
  final double left;

  /// How far above and below the row may still draw.
  final double over;
  final Widget child;
  @override
  Widget build(BuildContext context) => ClipRect(clipper: _EdgeClipper(left, over), child: child);
}

class _EdgeClipper extends CustomClipper<Rect> {
  const _EdgeClipper(this.left, this.over);
  final double left;
  final double over;
  @override
  Rect getClip(Size size) => Rect.fromLTRB(-left, -over, size.width + over, size.height + over);
  @override
  bool shouldReclip(_EdgeClipper old) => old.left != left || old.over != over;
}
