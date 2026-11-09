import 'package:flutter/material.dart';

import '../core/data/group_folds.dart';
import '../core/db.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'channel_menu.dart';
import 'live_folds.dart';

// Split from live.dart: one row of Live's channel list, and the number being
// typed to jump.

class LiveDigitBadge extends StatelessWidget {
  const LiveDigitBadge(this.digits, this.note, {super.key});
  final String digits;
  final String? note;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
    decoration: ShapeDecoration(color: Ink0.raised, shape: squircle(14)),
    child: note != null ? Text(note!, style: ts(15, w: FontWeight.w500, c: Ink0.dim)) : Text(digits, style: ts(26, w: FontWeight.w600)),
  );
}

class LiveChannelTile extends StatefulWidget {
  const LiveChannelTile(this.c, {super.key, required this.selected, required this.sourceBar, required this.onTap, this.onFocus, this.focusNode, this.country});
  final Row0 c;
  final bool selected;
  final bool sourceBar;
  final VoidCallback onTap;
  final ValueChanged<bool>? onFocus;
  final FocusNode? focusNode;

  /// The channel's country, shown as a small flag on its logo's corner.
  final Country? country;
  @override
  State<LiveChannelTile> createState() => _LiveChannelTileState();
}

class _LiveChannelTileState extends State<LiveChannelTile> {
  bool _over = false;

  // Under this the list has no room for a column of its own.
  static const _roomy = 1180.0;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final picked = widget.selected;
    final start = c['now_start'] as int?;
    final end = c['now_end'] as int?;
    final listed = start != null && end != null;
    final done = listed ? (nowS() - start) / (end - start) : 0.0;
    final roomy = MediaQuery.sizeOf(context).width >= _roomy;
    final now = c['now_title'] as String?;
    final hand = !isTv && (_over || picked);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: MouseRegion(
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: ChannelMenuArea(
          c: c,
          child: Card0(
            onTap: widget.onTap,
            instant: true,
            onFocus: widget.onFocus,
            focusNode: widget.focusNode,
            radius: 13,
            color: picked ? context.accent.withValues(alpha: 0.16) : Colors.transparent,
            hoverColor: picked ? context.accent.withValues(alpha: 0.2) : Ink0.panel,
            edge: picked ? context.accent.withValues(alpha: 0.65) : null,
            pad: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                if (widget.sourceBar) SourceBar(c),
                ChannelNumber(c['number'] as int?, width: 38, right: true, size: 12.5),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: ShapeDecoration(color: const Color(0x1FFFFFFF), shape: squircle(12)),
                  child: FlagCorner(widget.country, child: Logo0(c['logo'] as String?, c['label'] as String, size: isTv ? 34 : 40)),
                ),
                const SizedBox(width: 12),
                SourceDot.of(context, c['source_id'] as int?),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Flexible(child: Text('${c['label']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w600))),
                          CatchupMark(c),
                        ],
                      ),
                      if (now != null) ...[const SizedBox(height: 1), Text(now, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim))],
                      if (listed && !roomy) ...[const SizedBox(height: 4), Bar0(done, height: 2, color: context.accent)],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (c['quality'] != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: ShapeDecoration(shape: squircle(6, side: const BorderSide(color: Ink0.line))),
                    child: Text('${c['quality']}'.toUpperCase(), style: ts(10.5, w: FontWeight.w600, c: Ink0.dim)),
                  ),
                  const SizedBox(width: 10),
                ],
                // The row in hand trades its time for its details, which on every
                // row would be noise. The preview is showing the time by then.
                SizedBox(
                  width: roomy ? 74 : 54,
                  child: Stack(
                    alignment: Alignment.centerRight,
                    children: [
                      if (roomy && listed)
                        AnimatedOpacity(
                          opacity: hand ? 0 : 1,
                          duration: quick,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('until ${clock(end)}', maxLines: 1, style: ts(12, c: Ink0.faint)),
                              const SizedBox(height: 5),
                              Bar0(done, height: 3, color: context.accent),
                            ],
                          ),
                        ),
                      AnimatedOpacity(
                        opacity: hand ? 1 : 0,
                        duration: quick,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [GuideBars(c), const SizedBox(width: 4), MoreButton(c: c)],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
