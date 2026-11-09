import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';

import '../../ui/watch_look.dart';
import '../player_guide.dart' show span;
import '../popout_keys.dart';
import 'watch_player_deck.dart';

// The keys over a Movies & Shows pop-out, the same in the small window inside
// Vesper (watch_player_popout.dart) and in the pop-out's own window on Windows
// (popout_window.dart).

/// The title and sound, back to full player and close along the top, back 10,
/// play and forward 10 in the middle, and a thin timeline along the bottom. The
/// scroll wheel sets the volume, as it does in the full player.
class WatchOutKeys extends StatelessWidget {
  const WatchOutKeys({
    super.key,
    required this.deck,
    required this.also,
    required this.title,
    required this.onMute,
    required this.onToggle,
    required this.onSeekBy,
    required this.onSeek,
    required this.onVolume,
    required this.expand,
    required this.close,
  });
  final WatchDeck deck;

  /// Redraws the keys too, such as when the title changes.
  final Listenable also;
  final String Function() title;
  final VoidCallback onMute;
  final VoidCallback onToggle;
  final ValueChanged<Duration> onSeekBy;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onVolume;
  final VoidCallback expand;
  final VoidCallback close;

  @override
  Widget build(BuildContext context) {
    final d = deck;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: (e) {
        if (e is PointerScrollEvent) onVolume(d.volume + (e.scrollDelta.dy < 0 ? 5 : -5));
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([also, d]),
        builder: (_, _) {
          final off = d.volume == 0;
          return Stack(
            children: [
              const Positioned(left: 0, right: 0, top: 0, height: 56, child: _Shade(top: true)),
              const Positioned(left: 0, right: 0, bottom: 0, height: 56, child: _Shade(top: false)),
              Positioned(
                left: 12,
                right: 120,
                top: 13,
                child: Text(title(), maxLines: 1, overflow: TextOverflow.ellipsis, style: popOutTitle),
              ),
              Positioned(
                right: 8,
                top: 8,
                child: Row(
                  children: [
                    PopOutKey(off ? Icons.volume_off_rounded : Icons.volume_up_rounded, off ? 'Turn sound on' : 'Mute', onMute),
                    const SizedBox(width: 6),
                    PopOutKey(Icons.open_in_full_rounded, 'Back to full player', expand),
                    const SizedBox(width: 6),
                    PopOutKey(Icons.close_rounded, 'Close', close),
                  ],
                ),
              ),
              Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PopOutKey(Icons.replay_10_rounded, 'Back 10 seconds', () => onSeekBy(const Duration(seconds: -10))),
                    const SizedBox(width: 14),
                    PopOutKey(d.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, d.playing ? 'Pause' : 'Play', onToggle, size: 40),
                    const SizedBox(width: 14),
                    PopOutKey(Icons.forward_10_rounded, 'Forward 10 seconds', () => onSeekBy(const Duration(seconds: 10))),
                  ],
                ),
              ),
              // The right end stays clear for the resize corner.
              Positioned(
                left: 12,
                right: 30,
                bottom: 4,
                child: _OutTimeline(deck: d, onSeek: onSeek),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Shade extends StatelessWidget {
  const _Shade({required this.top});
  final bool top;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: top ? Alignment.topCenter : Alignment.bottomCenter,
          end: top ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [Colors.black.withValues(alpha: 0.55), Colors.transparent],
        ),
      ),
    ),
  );
}

/// The time, and a thin bar under it. A click or a drag goes to that spot.
class _OutTimeline extends StatelessWidget {
  const _OutTimeline({required this.deck, required this.onSeek});
  final WatchDeck deck;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: deck.time,
    builder: (_, t, _) {
      final len = t.duration.inMilliseconds;
      double f(Duration d) => len <= 0 ? 0 : (d.inMilliseconds / len).clamp(0.0, 1.0);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (len > 0)
            Text(
              '${span(t.position)} / ${span(t.duration)}',
              style: wt(11.5, w: FontWeight.w600).copyWith(shadows: const [Shadow(color: Colors.black87, blurRadius: 6)]),
            ),
          LayoutBuilder(
            builder: (_, box) {
              void at(double x) {
                if (len > 0 && box.maxWidth > 0) onSeek(t.duration * (x / box.maxWidth).clamp(0.0, 1.0));
              }

              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (e) => at(e.localPosition.dx),
                  onHorizontalDragUpdate: (e) => at(e.localPosition.dx),
                  child: SizedBox(
                    height: 14,
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        for (final (w, c) in [(1.0, const Color(0x4DFFFFFF)), (f(t.buffered), const Color(0x66FFFFFF)), (f(t.position), progressTint(context))])
                          FractionallySizedBox(
                            widthFactor: w,
                            child: Container(
                              height: 4,
                              decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      );
    },
  );
}
