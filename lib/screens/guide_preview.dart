import 'dart:async';

import 'package:flutter/material.dart';

import '../core/device.dart';
import '../core/data/alert_data.dart';
import '../core/data/capture_data.dart';
import '../core/data/channel_data.dart';
import '../core/data/guide_data.dart';
import '../core/db.dart';
import '../core/engine.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import 'channel_menu.dart';
import 'guide_tools.dart';
import 'player.dart';
import 'popout.dart';

// Moving through the guide with the arrow keys should not open a stream per row.
const _settle = Duration(milliseconds: 420);
// A TV keeps most of the screen for channels.
double get height => isTv ? 190.0 : 244.0;
const _inset = 12.0;
const _nextW = 250.0;
const _nextFrom = 1180.0;

/// Tests have no video output to open.
bool previewsOff = false;

double get _videoH => height - _inset * 2;
double get _videoW => _videoH * 16 / 9;

/// The channel and programme chosen in the guide. [start] is null for a channel with nothing listed.
class GuidePick {
  const GuidePick(this.c, this.start);
  final Row0 c;
  final int? start;
  String get id => c['id'] as String;
}

/// A silent picture of the chosen channel beside what is on it. One connection
/// at most, and it lets go of that connection while the full player is open.
class GuidePreview extends StatefulWidget {
  const GuidePreview({super.key, required this.pick, this.onStart});
  final GuidePick? pick;

  /// A later programme chosen from Up next.
  final ValueChanged<int>? onStart;
  @override
  State<GuidePreview> createState() => GuidePreviewState();
}

class GuidePreviewState extends State<GuidePreview> {
  Engine? _e;
  String? _playing;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    _tune();
  }

  @override
  void didUpdateWidget(GuidePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pick?.id != widget.pick?.id) _tune();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _e?.dispose();
    super.dispose();
  }

  void _tune() {
    _wait?.cancel();
    final id = widget.pick?.id;
    if (id == null || id == _playing || previewsOff || popOut.busy) return;
    _wait = Timer(_settle, () => _open(id));
  }

  Future<void> _open(String id) async {
    final store = context.storeOnce;
    final p = await store.previewChannel(id);
    if (p == null || !mounted || widget.pick?.id != id) return;
    final e = _e ??= previewEngine(store);
    _playing = id;
    // The same picture is kept from channel to channel, so it takes the latest volume.
    await e.player.setVolume(previewVolume(store));
    await e.play(p);
    if (mounted) setState(() {});
  }

  Future<void> _release() async {
    _wait?.cancel();
    final e = _e;
    _playing = null;
    if (mounted) setState(() => _e = null);
    await e?.dispose();
  }

  /// Hands the stream to the full player, still playing when it is this channel's,
  /// and comes back when it closes.
  Future<void> watch(String id, {ChannelView? within}) async {
    final warm = _playing == id ? _e : null;
    if (warm != null) {
      _wait?.cancel();
      _playing = null;
      setState(() => _e = null);
    } else {
      await _release();
    }
    if (!mounted) return unawaited(warm?.dispose());
    await playChannel(context, id, within: within, warm: warm);
    if (mounted) _tune();
  }

  /// Hands over the same way, for a programme played from its start.
  Future<void> fromStart(CatchUp p) async {
    await _release();
    if (!mounted) return;
    await playFromStart(context, p);
    if (mounted) _tune();
  }

  void _alongside() {
    popOut.allowPreviews();
    setState(_tune);
  }

  void _record(GuidePick pick, String title, int start, int end) {
    scheduleCapture(context.storeOnce, pick.id, title, start, end);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Recording set for $title'), width: 420));
  }

  Widget _picture() {
    final e = _e;
    return SizedBox(
      width: _videoW,
      height: _videoH,
      child: Clip0(
        radius: 13,
        child: ColoredBox(
          color: Ink0.panel,
          child: e == null
              ? (popOut.busy ? PreviewBesidePopOut(onChoose: _alongside) : Center(child: Text(widget.pick == null ? 'Pick a programme to preview it' : 'Tuning in', style: ts(14, c: Ink0.dim))))
              : SlideIn(from: 0, child: Stack(
                  fit: StackFit.expand,
                  children: [
                    e.player.view(fill: Ink0.panel),
                    Positioned(right: 10, top: 10, child: PreviewVolume(e)),
                  ],
                )),
        ),
      ),
    );
  }

  Widget _waiting() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Text('Guide', style: titleStyle),
      const SizedBox(height: 6),
      Flexible(
        child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Text('Click a programme or channel to preview it. Arrow keys move through the guide, and Enter watches.', overflow: TextOverflow.fade, style: ts(15, c: Ink0.dim).copyWith(height: 1.4)),
        ),
      ),
    ],
  );

  Widget _details(Store s, GuidePick pick) {
    final c = s.channelRow(pick.id) ?? pick.c;
    final guide = c['guide_id'] as String?;
    final shift = (c['shift_s'] as int?) ?? 0;
    final p = guide == null || pick.start == null ? null : s.programme(guide, pick.start!, shiftS: shift);
    final label = '${c['label']}';
    final starred = c['starred'] == 1;
    final star = Action0(starred ? 'Starred' : 'Star', icon: starred ? Icons.star_rounded : Icons.star_outline_rounded, onTap: () => s.toggleStar(pick.id));
    final channel = Row(
      children: [
        Logo0(c['logo'] as String?, label, size: 24),
        const SizedBox(width: 9),
        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w500, c: Ink0.dim))),
      ],
    );
    if (p == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          channel,
          const SizedBox(height: 8),
          Text(c['has_guide'] == 1 ? 'Nothing listed at this time.' : 'This channel has no guide.', style: ts(15, c: Ink0.dim)),
          // The likely reason for a hole in a guide, and the fix for it.
          if (c['has_guide'] == 1) ...[
            const SizedBox(height: 6),
            const _TimeLine('Every channel', GuideShiftKeys()),
            const SizedBox(height: 4),
            _TimeLine('This channel', ChannelShiftKeys(pick.id)),
          ],
          const Spacer(),
          _ActionRow(
            children: [
              Action0('Watch', main: true, icon: Icons.play_arrow_rounded, onTap: () => watch(pick.id)),
              star,
              if (c['has_guide'] != 1) Action0('Fix match', icon: Icons.link_rounded, onTap: () => fixMatch(context, pick.id)),
            ],
          ),
        ],
      );
    }
    final start = p['start_at'] as int;
    final end = p['end_at'] as int;
    final title = p['title'] as String;
    final blurb = (p['blurb'] as String?)?.trim() ?? '';
    final now = nowS();
    final on = start <= now && end > now;
    final over = end <= now;
    final back = s.canCatchUp(c, start, now: now);
    final fromTop = Action0('Play from start', main: over, icon: Icons.replay_rounded, onTap: () => fromStart(CatchUp(pick.id, start, end, title)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        channel,
        const SizedBox(height: 12),
        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(28, w: FontWeight.w600).copyWith(height: 1.12)),
        const SizedBox(height: 6),
        Row(
          children: [
            if (on) ...[const LiveDot(size: 6), const SizedBox(width: 7)],
            Flexible(child: Text('${dayName(start)}, ${clock(start)} to ${clock(end)}, ${left(end - start)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, c: Ink0.dim))),
            if (on) ...[const SizedBox(width: 12), Text('${left(end - now)} left', style: ts(14.5, c: Ink0.text))],
          ],
        ),
        if (on) ...[const SizedBox(height: 9), SizedBox(width: 220, child: Bar0((now - start) / (end - start), height: 3))],
        // Whatever room is left. On a small window the description gives way first.
        Expanded(
          child: blurb.isEmpty
              ? const SizedBox.shrink()
              : ClipRect(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: Text(blurb, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14.5, c: Ink0.dim).copyWith(height: 1.35)),
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 8),
        _ActionRow(
          children: [
            if (over && back) fromTop,
            Action0(on ? 'Watch' : 'Watch channel', main: !(over && back), icon: Icons.play_arrow_rounded, onTap: () => watch(pick.id)),
            if (on && back) fromTop,
            if (!over) Action0('Record', icon: Icons.fiber_manual_record_rounded, onTap: () => _record(pick, title, start, end)),
            if (start > now)
              () {
                final guideId = p['guide_id'] as String;
                final set = s.programmeReminded(guideId, start);
                return Action0(set ? 'Reminder set' : 'Remind me', icon: set ? Icons.notifications_active_rounded : Icons.notifications_none_rounded, onTap: () => s.toggleProgrammeReminder(pick.id, guideId, start, title));
              }(),
            star,
          ],
        ),
      ],
    );
  }

  // What comes after the chosen programme on the same channel.
  Widget _upNext(Store s, GuidePick pick) {
    final c = s.channelRow(pick.id) ?? pick.c;
    final guide = c['guide_id'] as String?;
    if (guide == null) return const SizedBox.shrink();
    final from = pick.start ?? nowS();
    final shows = s.listings(guide, from, from + 86400, shiftS: (c['shift_s'] as int?) ?? 0).where((p) => (p['start_at'] as int) > from).take(4).toList();
    if (shows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(left: 8, bottom: 6, top: 4), child: Text('Up next', style: ts(13, w: FontWeight.w500, c: Ink0.dim))),
        for (final p in shows)
          Card0(
            onTap: widget.onStart == null ? null : () => widget.onStart!(p['start_at'] as int),
            radius: 9,
            color: Colors.transparent,
            pad: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                SizedBox(width: 62, child: Text(clock(p['start_at'] as int), style: ts(12.5, c: Ink0.dim))),
                Expanded(child: Text('${p['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5))),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final pick = widget.pick;
    final tint = pick == null ? context.accent.withValues(alpha: 0.16) : tintOf(context.accent, pick.id, lightness: 0.34).withValues(alpha: 0.6);
    return LayoutBuilder(
      builder: (_, box) => SizedBox(
        height: height,
        child: Glass0(
          radius: 22,
          blur: 18,
          // A wash of color for each channel, so moving through the guide feels alive.
          child: AnimatedContainer(
            duration: motion(context, const Duration(milliseconds: 520)),
            curve: ease,
            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [tint, tint.withValues(alpha: 0)], stops: const [0, 0.8])),
            padding: const EdgeInsets.all(_inset),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _picture(),
                const SizedBox(width: 20),
                Expanded(
                  child: KeyedSubtree(
                    key: ValueKey('${pick?.id}:${pick?.start}'),
                    child: Align(alignment: Alignment.topLeft, child: pick == null ? _waiting() : _details(s, pick)),
                  ),
                ),
                if (pick != null && box.maxWidth >= _nextFrom) ...[const SizedBox(width: 16), SizedBox(width: _nextW, child: _upNext(s, pick))],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeLine extends StatelessWidget {
  const _TimeLine(this.label, this.keys);
  final String label;
  final Widget keys;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 104, child: Text(label, style: ts(13.5, c: Ink0.dim))),
      keys,
    ],
  );
}

/// One line of buttons, however many there are. It scrolls rather than wraps,
/// so the panel never changes height.
class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Strip0(
    child: Row(
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 10), children[i]],
      ],
    ),
  );
}
