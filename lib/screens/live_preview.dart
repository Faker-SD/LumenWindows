import 'dart:async';

import 'package:flutter/material.dart';

import '../core/data/channel_data.dart';
import '../core/device.dart';
import '../core/db.dart';
import '../core/engine.dart';
import '../core/store.dart';
import '../ui/look.dart';
import 'guide_preview.dart' show previewsOff;
import 'player_languages.dart' show playGame, takeHandedBack, takeQuietReturn;
import 'popout.dart';
import 'preview_watch.dart';

/// What is on channel [id] now and after, from its guide, at most [limit]
/// programmes. The same shifts as the channel list's now and next: the
/// guide's own, the channel's and the guide's offset.
List<Row0> channelGuide(Store s, String id, int limit, {int? now}) => s.sql(
  'SELECT x.title, x.start_at + ? + i.shift_s + COALESCE(gs.shift_s, 0) AS start_at, x.end_at + ? + i.shift_s + COALESCE(gs.shift_s, 0) AS end_at '
  'FROM item i JOIN main.listing x ON x.guide_id = i.guide_id LEFT JOIN main.guide_offset gs ON gs.guide_id = i.guide_id '
  'WHERE i.id = ? AND x.end_at + ? + i.shift_s + COALESCE(gs.shift_s, 0) > ? ORDER BY x.start_at LIMIT ?',
  [guideShiftS, guideShiftS, id, guideShiftS, now ?? nowS(), limit],
);

/// The picked channel on the Live page: its picture, with sound off unless
/// chosen, and what is on now and next.
class LivePreview extends StatefulWidget {
  const LivePreview({super.key, required this.c, required this.within, required this.onReady, this.onFailed, this.onReturn});
  final Row0 c;

  /// Called when this channel does not play, to try the next one in the list.
  final VoidCallback? onFailed;

  /// Called with the channel the full player ended on, when it is another one.
  final ValueChanged<String>? onReturn;

  /// The list on screen, which channel up and down keep to.
  final ChannelView within;

  /// Hands over the way to the full player, or null once this has gone.
  final ValueChanged<Future<void> Function(String id)?> onReady;
  @override
  State<LivePreview> createState() => _LivePreviewState();
}

class _LivePreviewState extends State<LivePreview> {
  Engine? _e;


  /// The channel gave nothing to play.
  bool _dead = false;

  /// Kept for when the page closes, to hand a heard preview to the pop-out.
  Store? _store;

  @override
  void initState() {
    super.initState();
    _store = context.storeOnce;
    widget.onReady(_watch);
    _start();
  }

  Future<void> _start() async {
    // Back from the full player, its stream carries on here as it was, muted.
    final back = takeHandedBack(widget.c['id'] as String);
    if (back != null) {
      takeQuietReturn();
      back.tile = true;
      setPreviewVolume(back, 0);
      setState(() {
        _e = back;
        _dead = false;
      });
      return;
    }
    // Many accounts allow one stream, and the pop-out is using it.
    if (popOut.busy || previewsOff) return;
    final s = context.storeOnce;
    // The engine comes first, so the preview can say it is loading.
    final e = _e ??= previewEngine(s);
    setState(() => _dead = false);
    final p = await s.previewChannel(widget.c['id'] as String);
    if (!mounted) return;
    if (p == null) return setState(() => _dead = true);
    await e.play(p);
    if (mounted) setState(() {});
  }

  void _alongside() {
    popOut.allowPreviews();
    _start();
    setState(() {});
  }

  // The picture carries on full screen, with no new connection. Anything else
  // lets go first, since many accounts allow one stream.
  Future<void> _watch(String id, {bool whole = false}) async {
    final e = _e;
    final warm = e?.current != null && widget.c['id'] == id ? e : null;
    setState(() => _e = null);
    if (warm == null) await e?.dispose();
    if (!mounted) return unawaited(warm?.dispose());
    // Opened from here, leaving the player brings the stream back to this
    // preview, not to a pop-out, with no new connection.
    final back = await playGame(context, id, '', const [], warm: warm, whole: whole, within: widget.within);
    if (!mounted) return;
    // Up and down in the player may have moved to another channel: the list picks it.
    if (back != null && back != widget.c['id']) return widget.onReturn?.call(back);
    _start();
  }

  @override
  void dispose() {
    widget.onReady(null);
    // Heard and left behind with its page: it carries on in the pop-out
    // (the owner asked for this back, 2026-11-04). Otherwise it stops.
    if (!popOutHeardPreview(_e, widget.c['id'] as String?, _store)) _e?.dispose();
    super.dispose();
  }

  // What is on this channel next, from its guide: the rest of today's
  // programmes after the one on now, a few at a time.
  static const _next = 8;

  List<Widget> _guide(Store s, Row0 c) {
    final guide = c['guide_id'] as String?;
    if (guide == null) return const [];
    final now = nowS();
    // A TV's panel is short and a remote cannot scroll past Watch, so it shows fewer.
    final rows = channelGuide(s, c['id'] as String, isTv ? 3 : _next, now: now);
    if (rows.isEmpty) return const [];
    return [
      const SizedBox(height: 22),
      Text('On this channel', style: ts(16, w: FontWeight.w600)),
      const SizedBox(height: 8),
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 78,
                child: Text((r['start_at'] as int) <= now ? 'Now' : clock(r['start_at'] as int), style: ts(14, w: FontWeight.w600, c: (r['start_at'] as int) <= now ? context.accent : Ink0.dim)),
              ),
              Expanded(child: Text('${r['title'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14.5, c: (r['start_at'] as int) <= now ? Ink0.text : Ink0.dim))),
              const SizedBox(width: 10),
              // Capped, so a long end time ("until 12:00 AM") never pushes past a narrow panel.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: Text('until ${clock(r['end_at'] as int)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
              ),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.c['id'] as String;
    final s = context.store;
    final c = s.channelRow(id) ?? widget.c;
    final e = _e;
    final label = '${c['label']}';
    return ListView(
      padding: EdgeInsets.zero,
      shrinkWrap: isTv,
      children: [
        Clip0(
          radius: 12,
          // A press on the picture watches it, filling the whole screen.
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: e == null
                ? ColoredBox(color: Ink0.panel, child: popOut.busy ? PreviewBesidePopOut(onChoose: _alongside) : null)
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(onTap: () => _watch(id, whole: true), child: e.player.view(fill: Ink0.panel)),
                      ),
                      PreviewWatch(e, dead: _dead, onFailed: widget.onFailed),
                      Positioned(right: 10, top: 10, child: PreviewVolume(e)),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Logo0(c['logo'] as String?, label, size: 32),
            const SizedBox(width: 10),
            Expanded(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(22, w: FontWeight.w600))),
          ],
        ),
        const SizedBox(height: 6),
        if (c['now_title'] != null) ...[
          Text('${c['now_title']}', style: ts(16, w: FontWeight.w600)),
          Text('Until ${clock(c['now_end'] as int)}', style: ts(14, c: Ink0.dim)),
        ],
        if (c['next_title'] != null) ...[const SizedBox(height: 6), Text('Next: ${c['next_title']}', style: ts(14, c: Ink0.faint))],
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            Action0('Watch', main: true, icon: Icons.play_arrow_rounded, onTap: () => _watch(id)),
            Action0(c['starred'] == 1 ? 'Starred' : 'Star', icon: c['starred'] == 1 ? Icons.star_rounded : Icons.star_outline_rounded, onTap: () => s.toggleStar(id)),
          ],
        ),
        ..._guide(s, c),
      ],
    );
  }
}
