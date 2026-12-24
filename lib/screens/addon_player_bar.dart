import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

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
          if (inside != null) Text(_partNames[inside.kind] ?? inside.kind, style: ts(14, w: FontWeight.w600, c: accentNow)),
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
/// silent player on the same stream, moved as the mouse moves (the owner's
/// ask, 2026-11-10): small, keyframes only, hardware decoding, and one move at
/// a time, the latest wins, so it follows the mouse almost like a video.
class ScrubThumbs {
  ScrubThumbs(this.url);
  final String url;
  Player? _p;
  VideoController? _c;
  bool _ready = false;
  bool _moving = false;
  Duration? _next;
  final shown = ValueNotifier<bool>(false);
  // The place's picture, taken from the quiet player (its own screen stayed black or on its first picture while
  // paused: the owner, 2026-12-23).
  final pic = ValueNotifier<Uint8List?>(null);

  Future<void> _open(Duration at) async {
    final p = _p = Player(configuration: const PlayerConfiguration(muted: true, bufferSize: 4 * 1048576, title: 'Lumen bar'));
    _c = VideoController(p, configuration: const VideoControllerConfiguration(width: 320, height: 180, hwdec: 'auto-safe'));
    final mpv = p.platform as NativePlayer?;
    for (final (k, v) in [('aid', 'no'), ('sid', 'no'), ('hr-seek', 'no'), ('vd-lavc-skiploopfilter', 'all'), ('vd-lavc-fast', 'yes'), ('demuxer-readahead-secs', '1'), ('cache-secs', '2'), ('vf', 'scale=320:-2')]) {
      await mpv?.setProperty(k, v);
    }
    await p.open(Media(url, start: at), play: false);
    _ready = true;
    shown.value = true;
    _next ??= at;
    if (!_moving) unawaited(_move());
  }

  /// Moves the picture to [at]; a move asked while one is on its way waits,
  /// and only the newest is made.
  void aim(Duration at) {
    if (_p == null) {
      unawaited(_open(at).catchError((Object _) {}));
      return;
    }
    if (!_ready) return;
    _next = at;
    if (!_moving) unawaited(_move());
  }

  Future<void> _move() async {
    _moving = true;
    while (_next != null) {
      final to = _next!;
      _next = null;
      try {
        await _p!.seek(to);
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (_next != null || _p == null) continue;
        final b = await _p!.screenshot(format: 'image/jpeg');
        if (b != null && b.isNotEmpty) pic.value = b;
      } catch (_) {
        break;
      }
    }
    _moving = false;
  }

  Widget view() => _c == null
      ? const SizedBox.shrink()
      : Stack(fit: StackFit.expand, children: [
          Video(controller: _c!, controls: NoVideoControls, fit: BoxFit.cover, fill: Colors.black),
          ValueListenableBuilder<Uint8List?>(valueListenable: pic, builder: (_, b, _) => b == null ? const SizedBox.shrink() : Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true)),
        ]);

  void dispose() {
    shown.dispose();
    pic.dispose();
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
