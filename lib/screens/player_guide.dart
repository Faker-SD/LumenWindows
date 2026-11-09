import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/data/play_data.dart';
import '../core/db.dart';
import '../core/engine.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

String span(Duration d) {
  final s = d.inSeconds.abs();
  String two(int v) => '$v'.padLeft(2, '0');
  return s >= 3600 ? '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}' : '${s ~/ 60}:${two(s % 60)}';
}

const _rowHeight = 74.0;
const _pageSize = 40;

/// Now and next over the picture. Tunes without leaving the player, and loads
/// one page of channels at a time however long the list is.
class GuideOverlay extends StatefulWidget {
  const GuideOverlay({super.key, required this.store, required this.current, required this.onTune, required this.onClose});
  final Store store;
  final String? current;
  final ValueChanged<String> onTune;
  final VoidCallback onClose;
  @override
  State<GuideOverlay> createState() => _GuideOverlayState();
}

class _GuideOverlayState extends State<GuideOverlay> {
  static const _tabs = ['All', 'Starred', 'Recent'];
  final _pages = <int, List<Row0>>{};
  late ScrollController _scroll;
  int _tab = 0;
  int _count = 0;
  int _cursor = 0;

  @override
  void initState() {
    super.initState();
    _scroll = ScrollController();
    _open(0, startOnCurrent: true);
  }

  void _open(int tab, {bool startOnCurrent = false}) {
    _tab = tab;
    _pages.clear();
    _count = widget.store.overlayCount(tab);
    final id = widget.current;
    _cursor = startOnCurrent && id != null ? widget.store.overlayIndex(id).clamp(0, _count == 0 ? 0 : _count - 1) : 0;
    final old = _scroll;
    _scroll = ScrollController(initialScrollOffset: (_cursor * _rowHeight - _rowHeight * 2).clamp(0, double.infinity));
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  Row0? _row(int i) {
    final page = i ~/ _pageSize;
    final rows = _pages[page] ??= widget.store.overlayPage(_tab, page * _pageSize, _pageSize);
    final at = i % _pageSize;
    return at < rows.length ? rows[at] : null;
  }

  void _move(int by) {
    if (_count == 0) return;
    setState(() => _cursor = (_cursor + by).clamp(0, _count - 1));
    if (!_scroll.hasClients) return;
    final top = _cursor * _rowHeight;
    final view = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight > _scroll.offset + view) {
      _scroll.jumpTo(top + _rowHeight - view);
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowUp) {
      _move(-1);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _move(1);
    } else if (k == LogicalKeyboardKey.pageUp) {
      _move(-8);
    } else if (k == LogicalKeyboardKey.pageDown) {
      _move(8);
    } else if (isOk(k)) {
      final id = _row(_cursor)?['id'] as String?;
      if (id != null) widget.onTune(id);
    } else if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      setState(() => _open((_tab + (k == LogicalKeyboardKey.arrowRight ? 1 : 2)) % _tabs.length));
    } else if (isBack(k) || k == LogicalKeyboardKey.keyG) {
      widget.onClose();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Container(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Strip0(
                      child: Row(
                        children: [
                          for (var i = 0; i < _tabs.length; i++)
                            Padding(padding: const EdgeInsets.only(right: 6), child: Tag(_tabs[i], on: i == _tab, onTap: () => setState(() => _open(i)))),
                        ],
                      ),
                    ),
                  ),
                  if (!isTv) IconButton(tooltip: 'Close (G)', onPressed: widget.onClose, icon: const Icon(Icons.close_rounded, color: Ink0.dim, size: 20)),
                ],
              ),
            ),
            Expanded(
              child: _count == 0
                  ? Padding(padding: const EdgeInsets.all(24), child: Text(_tab == 1 ? 'Star a channel to keep it here.' : 'Nothing here yet.', style: ts(14, c: Ink0.dim)))
                  : ListView.builder(
                      key: ValueKey(_tab),
                      controller: _scroll,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      itemExtent: _rowHeight,
                      itemCount: _count,
                      itemBuilder: (_, i) {
                        final r = _row(i);
                        return r == null ? const SizedBox.shrink() : _Row(r, playing: r['id'] == widget.current, cursor: i == _cursor, onTap: () => widget.onTune(r['id'] as String));
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.r, {required this.playing, required this.cursor, required this.onTap});
  final Row0 r;
  final bool playing;
  final bool cursor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final start = r['now_start'] as int?;
    final end = r['now_end'] as int?;
    final now = nowS();
    final next = r['next_title'] as String?;
    final nextAt = r['next_start'] as int?;
    final tint = playing ? Ink0.hover : (cursor ? Ink0.raised : Colors.transparent);
    return Card0(
      onTap: onTap,
      color: tint,
      radius: 12,
      pad: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: Row(
        children: [
          SizedBox(width: 34, child: Text(r['number'] == null ? '' : '${r['number']}', textAlign: TextAlign.right, style: ts(12.5, c: Ink0.faint))),
          const SizedBox(width: 10),
          Logo0(r['logo'] as String?, r['title'] as String, size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('${r['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w500))),
                    if (r['starred'] == 1) ...[const SizedBox(width: 6), const Icon(Icons.star_rounded, size: 13, color: Ink0.faint)],
                  ],
                ),
                Text((r['now_title'] as String?) ?? 'No guide', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.dim)),
                if (next != null && nextAt != null) Text('${clock(nextAt)}  $next', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, c: Ink0.faint)),
              ],
            ),
          ),
          if (start != null && end != null && end > start) ...[const SizedBox(width: 10), SizedBox(width: 34, child: Bar0((now - start) / (end - start), height: 3))],
        ],
      ),
    );
  }
}

/// Where the current programme stands: what is buffered, where playback is, and
/// where the broadcast is. Without a guide it shows the buffered window alone.
class LiveScrub extends StatefulWidget {
  const LiveScrub({super.key, required this.rewind, this.start, this.end, required this.onSeek});
  final Rewind rewind;
  final int? start;
  final int? end;
  final ValueChanged<Duration> onSeek;
  @override
  State<LiveScrub> createState() => _LiveScrubState();
}

class _LiveScrubState extends State<LiveScrub> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final r = widget.rewind;
    final now = DateTime.now().millisecondsSinceEpoch / 1000;
    final s = widget.start;
    final e = widget.end;
    final show = s != null && e != null && e > s;
    final reach = r.reach.inMilliseconds / 1000;
    final lo = show ? s.toDouble() : now - (reach < 60 ? 60 : reach);
    final hi = show ? e.toDouble() : now;
    double at(double t) => ((t - lo) / (hi - lo)).clamp(0.0, 1.0);
    final from = at(now - reach);
    final to = at(now);
    final head = (_drag ?? at(now - r.behind.inMilliseconds / 1000)).clamp(from, to < from ? from : to);
    Duration behindAt(double f) => Duration(milliseconds: ((now - (lo + f * (hi - lo))).clamp(0.0, reach) * 1000).round());

    return Row(
      children: [
        if (show) ...[Text(clock(s), style: ts(12, c: Ink0.dim)), const SizedBox(width: 12)],
        Expanded(
          child: LayoutBuilder(
          builder: (_, box) {
            final w = box.maxWidth;
            double frac(double x) => (x / w).clamp(0.0, 1.0);
            return MouseRegion(
              cursor: r.ready ? SystemMouseCursors.click : MouseCursor.defer,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: !r.ready ? null : (d) => widget.onSeek(behindAt(frac(d.localPosition.dx))),
                onHorizontalDragUpdate: !r.ready ? null : (d) => setState(() => _drag = frac(d.localPosition.dx)),
                onHorizontalDragEnd: !r.ready
                    ? null
                    : (_) {
                        final d = _drag;
                        setState(() => _drag = null);
                        if (d != null) widget.onSeek(behindAt(d));
                      },
                child: SizedBox(
                  height: 26,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      _Strip(0, w, Ink0.line),
                      if (r.ready) _Strip(from * w, (to - from) * w, context.accent.withValues(alpha: 0.32)),
                      _Strip(0, head * w, context.accent),
                      if (r.ready)
                        Positioned(
                          left: (head * w - 8).clamp(0.0, w - 16),
                          child: Container(width: 16, height: 16, decoration: const BoxDecoration(color: Ink0.text, shape: BoxShape.circle)),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
          ),
        ),
        if (show) ...[const SizedBox(width: 12), Text(clock(e), style: ts(12, c: Ink0.dim))],
      ],
    );
  }
}

class _Strip extends StatelessWidget {
  const _Strip(this.left, this.width, this.color);
  final double left;
  final double width;
  final Color color;
  @override
  Widget build(BuildContext context) => Positioned(
    left: left,
    width: width < 0 ? 0 : width,
    child: Container(height: 6, decoration: ShapeDecoration(color: color, shape: squircle(3))),
  );
}

/// The seek bar for films and episodes.
class VodScrub extends StatelessWidget {
  const VodScrub(this.e, {super.key});
  final Engine e;
  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: e.player.stream.position,
    builder: (_, _) {
      final st = e.player.state;
      final len = st.duration.inMilliseconds;
      return Row(
        children: [
          Text(span(st.position), style: ts(12.5, c: Ink0.dim)),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(trackHeight: 6, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8), overlayShape: SliderComponentShape.noOverlay),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Slider(
                  value: len == 0 ? 0 : st.position.inMilliseconds.clamp(0, len).toDouble(),
                  max: len == 0 ? 1 : len.toDouble(),
                  onChanged: (v) => e.player.seek(Duration(milliseconds: v.toInt())),
                ),
              ),
            ),
          ),
          Text(span(st.duration), style: ts(12.5, c: Ink0.dim)),
        ],
      );
    },
  );
}

/// LIVE, red at the broadcast. Behind it, the same tag turns grey with how far
/// behind, and pressing it goes back to live.
class LiveTag extends StatelessWidget {
  const LiveTag(this.r, this.onLive, {super.key});
  final Rewind r;
  final VoidCallback onLive;
  @override
  Widget build(BuildContext context) {
    final at = r.atLive || r.behind.inSeconds < 2;
    final tag = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        at ? const LiveDot(size: 6) : Container(width: 6, height: 6, decoration: const BoxDecoration(color: Ink0.faint, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text('LIVE', style: ts(11, w: FontWeight.w700, c: at ? Ink0.text : Ink0.dim)),
      ],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!at) ...[Text('${span(r.behind)} behind', style: ts(14, c: Ink0.dim)), const SizedBox(width: 10)],
        Tooltip(
          message: at ? 'Watching live' : 'Back to live',
          child: Card0(
            // At the broadcast already, there is nowhere to go.
            onTap: at ? null : onLive,
            instant: true,
            radius: 8,
            color: at ? Ink0.live.withValues(alpha: 0.24) : Ink0.raised,
            hoverColor: at ? Ink0.live.withValues(alpha: 0.24) : Ink0.hover,
            edge: at ? Ink0.live.withValues(alpha: 0.5) : null,
            pad: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Semantics(button: !at, label: at ? 'Live' : 'Back to live', child: ExcludeSemantics(child: tag)),
          ),
        ),
      ],
    );
  }
}
