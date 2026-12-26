import 'package:flutter/material.dart';

import '../core/brain/finder.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import '../ui/reorder.dart';
import '../ui/tv.dart' show isTv;
import 'feed_title.dart';
import 'flag_logo.dart';
import 'game_card.dart' show CertaintyChip;

// The rows of a game's feeds column: the best feed, the others, and what it
// says when there are none.

/// The brain's pick. With automatic previews on, it plays muted above after a moment.
class BestFeed extends StatelessWidget {
  const BestFeed(this.f, {super.key, required this.live, required this.previewing, required this.onWatch, required this.onPreview, required this.onWrong});
  final Feed f;
  final bool live;
  final bool previewing;
  final VoidCallback onWatch;
  final VoidCallback onPreview;
  final VoidCallback onWrong;
  @override
  Widget build(BuildContext context) => isTv ? _full(context) : _compact(context);

  // On a PC, about half the height: one line, its keys at the right (the owner, 2026-12-02).
  Widget _compact(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
    decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(16)),
    child: Row(
      children: [
        FlagLogo.of(context, Logo0(f.logo, f.title, size: 40), f.id, flag: 18),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text('Best feed', style: ts(12, w: FontWeight.w600, c: Ink0.dim)),
                  const SizedBox(width: 8),
                  CertaintyChip(f),
                  if (!live) ...[const SizedBox(width: 8), Text('Not started yet', style: ts(12, c: Ink0.faint))],
                ],
              ),
              const SizedBox(height: 2),
              Tooltip(
                message: f.quality == null ? '${f.why}.' : '${f.why}. ${f.quality!.toUpperCase()}.',
                child: Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w600)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Action0('Watch', main: true, start: true, icon: Icons.play_arrow_rounded, onTap: onWatch),
        const SizedBox(width: 6),
        Tooltip(
          message: previewing ? 'Stop preview' : 'Preview',
          child: IconButton(onPressed: onPreview, icon: Icon(previewing ? Icons.stop_rounded : Icons.picture_in_picture_alt_rounded, size: 20, color: Ink0.text)),
        ),
        Tooltip(
          message: 'Wrong channel',
          child: IconButton(onPressed: onWrong, icon: const Icon(Icons.flag_outlined, size: 19, color: Ink0.faint)),
        ),
      ],
    ),
  );

  Widget _full(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(18)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Best feed', style: ts(14, w: FontWeight.w500, c: Ink0.dim)),
            const SizedBox(width: 10),
            CertaintyChip(f),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            FlagLogo.of(context, Logo0(f.logo, f.title, size: 54), f.id, flag: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(21, w: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(f.quality == null ? '${f.why}.' : '${f.why}. ${f.quality!.toUpperCase()}.', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14.5, c: Ink0.dim)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Wraps onto a second line where the column is narrow, as on a TV.
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Action0('Watch', main: true, start: true, icon: Icons.play_arrow_rounded, onTap: onWatch),
            Action0(previewing ? 'Stop preview' : 'Preview', icon: previewing ? Icons.stop_rounded : Icons.picture_in_picture_alt_rounded, onTap: onPreview),
            TextButton(onPressed: onWrong, child: Text('Wrong channel', style: ts(13.5, c: Ink0.faint))),
            if (!live) Text('It has not started yet.', style: ts(13.5, c: Ink0.faint)),
          ],
        ),
      ],
    ),
  );
}

/// The feed that plays by itself on a game's page: of the channels named for the game when there are any, and not
/// one put first by hand, which can be wrong for this game (the owner, 2026-12-21 and 26); the surest, the first
/// of equals.
Feed bestMatchOf(List<Feed> l) => (l.any((f) => f.own) ? l.where((f) => f.own) : l).reduce((a, b) => b.score > a.score ? b : a);

/// Pressing the row previews it at the top; pressing it again watches it full screen. As the phone's (the owner,
/// 2026-12-06): the logo in a dark rounded square, a short name over where it comes from, no HD / SD; the one
/// previewing in orange with a bar at its edge and moving bars.
class FeedRow extends StatelessWidget {
  const FeedRow(this.f, {super.key, required this.previewing, required this.onWatch, required this.onPreview});
  final Feed f;
  final bool previewing;
  final VoidCallback onWatch;
  final VoidCallback onPreview;
  static Color get _orange => accentNow;
  @override
  Widget build(BuildContext context) {
    final (title, from) = feedTitle(f.title);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      // first press plays it in the preview at the top, the next press on the same row goes full screen
      // (the owner, 2026-12-21); a press on the preview itself goes full screen too
      child: Card0(
        onTap: previewing ? onWatch : onPreview,
        color: previewing ? accentNow.withValues(alpha: 0.14) : Ink0.panel,
        pad: EdgeInsets.zero,
        child: Container(
          decoration: BoxDecoration(border: Border(left: BorderSide(color: previewing ? _orange : Colors.transparent, width: 4))),
          padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: const Color(0xFF0E0E10), borderRadius: BorderRadius.circular(11), border: Border.all(color: Colors.white10)),
                child: FlagLogo.of(context, Logo0(f.logo, title, size: 36), f.id),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w700, c: previewing ? _orange : Ink0.text))),
                      if (previewing) const Padding(padding: EdgeInsets.only(left: 8), child: PlayingBars()),
                    ]),
                    Text(from.isEmpty ? f.why : from, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.dim)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Tag(previewing ? 'Previewing' : 'Preview', on: previewing, icon: previewing ? Icons.stop_rounded : Icons.picture_in_picture_alt_rounded, onTap: onPreview),
              const SizedBox(width: 10),
              const Icon(Icons.play_arrow_rounded, size: 21, color: Ink0.dim),
            ],
          ),
        ),
      ),
    );
  }
}

/// The moving bars by the channel playing.
class PlayingBars extends StatefulWidget {
  const PlayingBars({super.key});
  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (_, _) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (k, ph) in const [0.0, 0.45, 0.8].indexed)
          Container(
            width: 3,
            height: 4 + 10 * ((c.value + ph) % 1.0),
            margin: EdgeInsets.only(left: k == 0 ? 0 : 2),
            decoration: BoxDecoration(color: FeedRow._orange, borderRadius: BorderRadius.circular(1.5)),
          ),
      ],
    ),
  );
}

/// What the feeds column says when no channel was found.
class NoFeed extends StatelessWidget {
  const NoFeed(this.g, {super.key});
  final Row0 g;
  @override
  Widget build(BuildContext context) {
    final nets = '${g['networks'] ?? ''}';
    return Card0(
      pad: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('No feed found', style: ts(17, w: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
            nets.isEmpty ? 'Channel names and your guide do not mention this yet.' : 'Channel names and your guide do not mention this, and no channel matches $nets.',
            style: ts(14.5, c: Ink0.dim),
          ),
        ],
      ),
    );
  }
}

// No page scroll to drive: the feeds of a game fit on a screen or two.
final _still = EdgeScroll(ScrollController());

/// A game's feed that can be dragged onto another to take its place. [order]
/// is the feeds' ids as listed. The new order is kept for [league], as Move up
/// and Move down keep it, then handed to [onOrder]. A feed not in [order], as
/// one found by search, stays where it is.
class FeedDrag extends StatelessWidget {
  const FeedDrag(this.f, this.order, {super.key, required this.league, required this.onOrder, required this.child});
  final Feed f;
  final List<String> order;
  final String league;
  final ValueChanged<List<String>> onOrder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (isTv || !order.contains(f.id)) return child;
    return DragTitle(
      id: f.id,
      label: f.title,
      order: order,
      edge: _still,
      hint: false,
      onMove: (from, to) {
        final ids = movedTo(order, from, to);
        if (league.isNotEmpty) context.storeOnce.saveFeedOrder(league, ids);
        onOrder(ids);
      },
      child: child,
    );
  }
}

