import 'package:flutter/material.dart';

import '../ui/look.dart';
import '../ui/tv.dart';
import 'multi_tile.dart';

/// True while Multi fills the screen with its tiles alone. The shell leaves out
/// its side menu and window bar meanwhile.
final multiAlone = ValueNotifier<bool>(false);

/// Multi's title line: the layouts, Follow the action, and what the page has to say.
class MultiHeader extends StatelessWidget {
  const MultiHeader({super.key, required this.layouts, required this.count, required this.onLayout, required this.line, required this.note, required this.follow, required this.onFollow, this.offerFollow = false, this.onFull});
  final Iterable<int> layouts;
  final int count;
  final ValueChanged<int> onLayout;
  final String line;

  /// True when [line] is a passing note, which reads brighter.
  final bool note;
  final bool follow;

  /// Only means something with sound to move, and scores to move it by.
  final bool offerFollow;
  final VoidCallback onFollow;

  /// Puts the whole grid on the screen, nothing else.
  final VoidCallback? onFull;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text('Multi', style: titleStyle),
      const SizedBox(width: 18),
      for (final n in layouts) Padding(padding: const EdgeInsets.only(right: 8), child: Tag('$n', on: n == count, onTap: () => onLayout(n))),
      if (follow || offerFollow) ...[
        const SizedBox(width: 6),
        Tooltip(message: 'Moves the sound to a tile when its game scores. Scores update about once a minute, so it follows moments after they happen.', child: Tag('Follow the action', icon: Icons.graphic_eq_rounded, on: follow, onTap: onFollow)),
      ],
      if (onFull != null) ...[
        const SizedBox(width: 6),
        Tooltip(message: 'Every tile over the whole screen. Esc or Back leaves.', child: Tag('Full screen', icon: Icons.fullscreen_rounded, onTap: onFull)),
      ],
      const SizedBox(width: 10),
      Expanded(child: Text(line, textAlign: TextAlign.right, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(13.5, c: note ? Ink0.text : Ink0.faint))),
    ],
  );
}

/// A grid tile that can be dragged onto another slot to swap the two.
class MultiDragSlot extends StatelessWidget {
  const MultiDragSlot({super.key, required this.slot, required this.title, required this.width, required this.onSwap, required this.child});
  final int slot;
  final String title;
  final double width;
  final void Function(int from, int to) onSwap;
  final Widget child;

  @override
  Widget build(BuildContext context) => DragTarget<int>(
    onWillAcceptWithDetails: (d) => d.data != slot,
    onAcceptWithDetails: (d) => onSwap(d.data, slot),
    builder: (_, over, _) {
      final framed = Container(
        foregroundDecoration: over.isEmpty ? null : BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: context.accent, width: 2)),
        child: child,
      );
      return Draggable<int>(
        data: slot,
        feedback: Material(
          color: Colors.transparent,
          child: Container(
            width: width * 0.4,
            padding: const EdgeInsets.all(14),
            decoration: ShapeDecoration(color: Ink0.raised, shape: squircle(14)),
            child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.4, child: framed),
        child: framed,
      );
    },
  );
}

/// The row of live thumbnails under a big tile: a sixth of the height, within reason.
double stripHeight(double area) => (area * 0.17).clamp(64.0, 150.0);

/// Multi's slots: the grid, or one tile filling the area with the others along
/// the bottom as small live pictures. The tiles are the same widgets either way,
/// so switching costs no new connection.
class MultiArea extends StatelessWidget {
  const MultiArea({super.key, required this.count, required this.cols, required this.big, required this.filled, required this.slot, this.gap = 10});
  final int count;
  final int cols;

  /// The slot filling the area, or null for the grid.
  final int? big;

  /// The slots holding a tile, in order.
  final List<int> filled;
  final Widget Function(int slot, TileSize size, double w, double h) slot;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final b = big;
      if (b == null) {
        final rows = (count / cols).ceil();
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        final h = (box.maxHeight - gap * (rows - 1)) / rows;
        // The first tile takes the remote, not the layout numbers above.
        return TvStart(
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [for (var i = 0; i < count; i++) SizedBox(width: w, height: h, child: slot(i, TileSize.grid, w, h))],
          ),
        );
      }
      final rest = filled.where((i) => i != b).toList();
      final stripH = rest.isEmpty ? 0.0 : stripHeight(box.maxHeight);
      final bigH = box.maxHeight - (rest.isEmpty ? 0 : stripH + gap);
      final fit = rest.isEmpty ? 0.0 : (box.maxWidth - gap * (rest.length - 1)) / rest.length;
      final thumbW = stripH * 16 / 9 < fit ? stripH * 16 / 9 : fit;
      return Column(
        children: [
          SizedBox(width: box.maxWidth, height: bigH, child: TvStart(child: slot(b, TileSize.big, box.maxWidth, bigH))),
          if (rest.isNotEmpty) ...[
            SizedBox(height: gap),
            SizedBox(
              height: stripH,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final (n, i) in rest.indexed) Padding(padding: EdgeInsets.only(left: n == 0 ? 0 : gap), child: SizedBox(width: thumbW, height: stripH, child: slot(i, TileSize.thumb, thumbW, stripH))),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}
