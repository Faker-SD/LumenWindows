import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../core/playback.dart';
import '../core/sources/skip_segments.dart' show SkipPart;
import '../ui/look.dart';

// The movies player's bar, split up as Nuvio's (the owner's ask, 2026-11-10):
// marks where the intro, recap and credits begin and end, and above it the
// part playing now and the time.

const _partNames = {'intro': 'Opening', 'recap': 'Recap', 'credits': 'Ending'};

/// The part playing now on the left, in gold, and [time] on the right.
class PartLine extends StatelessWidget {
  const PartLine({super.key, required this.parts, required this.pos, required this.time});
  final ValueListenable<List<SkipPart>> parts;
  final Duration pos;
  final String time;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: parts,
    builder: (_, all, _) {
      final at = pos.inMilliseconds / 1000;
      final inside = all.where((p) => at >= p.start && at < p.end).firstOrNull;
      return Row(
        children: [
          if (inside != null) Text(_partNames[inside.kind] ?? inside.kind, style: ts(14, w: FontWeight.w600, c: const Color(0xFFD4AF37))),
          const Spacer(),
          Text(time, style: ts(15, w: FontWeight.w600)),
        ],
      );
    },
  );
}

/// Small dark cuts across the bar at each part's start and end; [total] in ms.
class PartMarks extends StatelessWidget {
  const PartMarks({super.key, required this.parts, required this.total});
  final ValueListenable<List<SkipPart>> parts;
  final double total;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ValueListenableBuilder(
      valueListenable: parts,
      builder: (_, all, _) => LayoutBuilder(
        builder: (_, box) => Stack(
          children: [
            for (final p in all)
              for (final t in [p.start, p.end])
                if (t > 0 && t * 1000 < total) Positioned(left: box.maxWidth * t * 1000 / total - 1.5, top: box.maxHeight / 2 - 5, child: Container(width: 3, height: 10, color: Colors.black)),
          ],
        ),
      ),
    ),
  );
}

/// Little pictures of where a press on the bar would go, from a second,
/// silent player on the same stream, paused and moved as the mouse moves
/// (the owner's ask, 2026-11-10). Opened on the first hover only.
class ScrubThumbs {
  ScrubThumbs(this.url);
  final String url;
  Playback? _p;
  Timer? _wait;
  bool _ready = false;
  final shown = ValueNotifier<bool>(false);

  Future<void> _open(Duration at) async {
    final p = _p = Playback(muted: true, tile: true, forwardBytes: 8 * 1048576);
    final mpv = p.mpv;
    await mpv?.setProperty('aid', 'no');
    await mpv?.setProperty('sid', 'no');
    await mpv?.setProperty('hr-seek', 'no');
    await p.open(url, start: at);
    await mpv?.setProperty('pause', 'yes');
    _ready = true;
  }

  /// Moves the picture to [at], a moment after the mouse rests.
  void aim(Duration at) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 120), () async {
      if (_p == null) return unawaited(_open(at).then((_) => shown.value = true, onError: (Object _) {}));
      if (!_ready) return;
      await _p!.seek(at);
      shown.value = true;
    });
  }

  Widget view() => _p?.view(fit: BoxFit.cover) ?? const SizedBox.shrink();

  void dispose() {
    _wait?.cancel();
    shown.dispose();
    unawaited(_p?.dispose());
  }
}

/// The bar with a picture and the time over the mouse while it hovers.
class ScrubHover extends StatefulWidget {
  const ScrubHover({super.key, required this.thumbs, required this.total, required this.clock, required this.child});
  final ScrubThumbs? thumbs;
  final double total;
  final String Function(Duration) clock;
  final Widget child;
  @override
  State<ScrubHover> createState() => _ScrubHoverState();
}

class _ScrubHoverState extends State<ScrubHover> {
  double? _x;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final x = _x;
      final at = x == null ? null : Duration(milliseconds: (widget.total * (x / box.maxWidth).clamp(0, 1)).round());
      return MouseRegion(
        onHover: (e) {
          setState(() => _x = e.localPosition.dx);
          final t = widget.thumbs;
          if (t != null) t.aim(Duration(milliseconds: (widget.total * (e.localPosition.dx / box.maxWidth).clamp(0, 1)).round()));
        },
        onExit: (_) => setState(() => _x = null),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            widget.child,
            if (x != null && at != null)
              Positioned(
                left: (x - 120).clamp(0, box.maxWidth - 240),
                bottom: 26,
                child: IgnorePointer(
                  child: Column(
                    children: [
                      if (widget.thumbs case final t?)
                        ValueListenableBuilder(
                          valueListenable: t.shown,
                          builder: (_, on, _) => on
                              ? Container(
                                  width: 240,
                                  height: 135,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white24)),
                                  child: t.view(),
                                )
                              : const SizedBox.shrink(),
                        ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: const Color(0xE6000000), borderRadius: BorderRadius.circular(8)),
                        child: Text(widget.clock(at), style: ts(14, w: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
