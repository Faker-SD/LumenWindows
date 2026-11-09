import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import '../core/device.dart';
import 'art.dart' show GlassKey;
import 'look.dart';

/// A titled horizontal row that bleeds to the window edge. Only tiles on
/// screen are built, so rows stay cheap whatever the account size.
class Shelf extends StatefulWidget {
  const Shelf(this.title, {super.key, required this.count, required this.itemWidth, required this.height, required this.item, this.more, this.onMore, this.wrapTitle});
  final String title;
  final int count;
  final double itemWidth;
  final double height;
  final IndexedWidgetBuilder item;
  final String? more;
  final VoidCallback? onMore;

  /// Lets the page hang something on the title, such as a drag to reorder.
  final Widget Function(Widget title)? wrapTitle;

  static const gutter = 28.0;
  static const gap = 16.0;

  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  static const _hands = {PointerDeviceKind.mouse, PointerDeviceKind.touch, PointerDeviceKind.trackpad, PointerDeviceKind.stylus};
  final _scroll = ScrollController();
  bool _hover = false;

  /// A remote scrolls by moving focus, so the head's link becomes the row's last tile.
  bool get _moreTile => isTv && widget.more != null;

  void _page(int direction) {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    _scroll.animateTo((p.pixels + direction * p.viewportDimension * 0.8).clamp(0, p.maxScrollExtent), duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _title(Widget t) => widget.wrapTitle?.call(t) ?? t;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(Shelf.gutter, isTv ? 8 : 24, Shelf.gutter, isTv ? 0 : 2),
          child: SizedBox(
            height: isTv ? 30 : 38,
            child: Row(
              children: [
                Expanded(child: _title(Text(widget.title, overflow: TextOverflow.ellipsis, style: ts(22, w: FontWeight.w600)))),
                // Remote and keyboard users move by focus, so these skip focus order.
                ExcludeFocus(
                  child: AnimatedOpacity(
                    opacity: _hover ? 1 : 0,
                    duration: const Duration(milliseconds: 140),
                    child: IgnorePointer(
                      ignoring: !_hover,
                      child: Row(
                        children: [
                          GlassKey(Icons.chevron_left_rounded, size: 32, tip: 'Back', onTap: () => _page(-1)),
                          const SizedBox(width: 6),
                          GlassKey(Icons.chevron_right_rounded, size: 32, tip: 'More', onTap: () => _page(1)),
                        ],
                      ),
                    ),
                  ),
                ),
                if (widget.more != null && !isTv) ...[
                  const SizedBox(width: 8),
                  TextButton(onPressed: widget.onMore, child: Text(widget.more!, style: ts(14, c: context.accent))),
                ],
              ],
            ),
          ),
        ),
        SizedBox(
          // A focused tile lifts, so a TV leaves it room to do that inside the row.
          height: widget.height + (isTv ? 24 : 20),
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(dragDevices: _ShelfState._hands, scrollbars: false),
            child: ListView.builder(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              clipBehavior: tvClip,
              padding: EdgeInsets.symmetric(horizontal: Shelf.gutter, vertical: isTv ? 12 : 10),
              itemExtent: widget.itemWidth + Shelf.gap,
              itemCount: widget.count + (_moreTile ? 1 : 0),
              itemBuilder: (c, i) => Padding(
                padding: const EdgeInsets.only(right: Shelf.gap),
                child: i == widget.count ? _SeeAll(widget.more!, widget.onMore) : widget.item(c, i),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _SeeAll extends StatelessWidget {
  const _SeeAll(this.label, this.onTap);
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: Card0(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w500))),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, color: Ink0.dim),
        ],
      ),
    ),
  );
}
