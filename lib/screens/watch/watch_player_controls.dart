import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/addons/watch_next.dart';
import '../../core/device.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';
import '../player_guide.dart' show span;
import 'watch_player_deck.dart';

// The controls over the picture, in Nuvio's arrangement: the title top left,
// the clock top right, back 10 s, play and forward 10 s in the middle on a PC,
// then the chapter, the timeline and a row of round keys along the bottom.

/// What the round keys and the timeline do.
class WatchActs {
  const WatchActs({
    required this.back,
    required this.toggle,
    required this.seekBy,
    required this.seek,
    required this.subtitles,
    required this.audio,
    required this.sources,
    required this.volume,
    required this.mute,
    required this.fullscreen,
    required this.more,
    this.popOut,
    this.next,
    this.previous,
    this.episodes,
  });
  final VoidCallback back;
  final VoidCallback toggle;
  final ValueChanged<Duration> seekBy;
  final ValueChanged<Duration> seek;
  final VoidCallback subtitles;
  final VoidCallback audio;
  final VoidCallback sources;
  final ValueChanged<double> volume;
  final VoidCallback mute;
  final VoidCallback fullscreen;
  final VoidCallback more;

  /// Only on a PC: the small floating window. See watch_player_popout.dart.
  final VoidCallback? popOut;

  /// Only for a series with an episode after this one.
  final VoidCallback? next;

  /// Only for a series with an episode before this one.
  final VoidCallback? previous;
  final VoidCallback? episodes;
}

/// "11:42 PM" for a moment.
String clockAt(DateTime t) => clock(t.millisecondsSinceEpoch ~/ 1000);

class WatchControls extends StatelessWidget {
  const WatchControls({
    super.key,
    required this.deck,
    required this.acts,
    required this.title,
    this.line,
    required this.streamLine,
    required this.full,
    required this.now,
    this.playKey,
    this.stalled = false,
  });
  final WatchDeck deck;
  final WatchActs acts;
  final String title;

  /// "S1 · E3 · Cargo", for an episode.
  final String? line;
  final String streamLine;
  final bool full;
  final DateTime now;
  final FocusNode? playKey;

  /// Playing, but waiting on the network, with these controls in sight.
  final bool stalled;

  @override
  Widget build(BuildContext context) {
    final side = isTv ? 0.0 : 56.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        const Positioned(left: 0, right: 0, top: 0, height: 170, child: _Fade(top: true)),
        const Positioned(left: 0, right: 0, bottom: 0, height: 260, child: _Fade(top: false)),
        Positioned(left: side, right: side, top: isTv ? 0 : 36, child: _top()),
        if (!isTv) Center(child: _middle()),
        Positioned(left: side, right: side, bottom: isTv ? 0 : 36, child: _bottom(context)),
      ],
    );
  }

  Widget _top() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!isTv) ...[WRound(Icons.arrow_back_rounded, tip: 'Back (Esc)', size: 42, onTap: acts.back), const SizedBox(width: 16)],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: wt(isTv ? 26 : 24, w: FontWeight.w700, height: 1.15),
              ),
            ),
            if (line != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  line!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(15, c: const Color(0xFFE6E6E6)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                streamLine,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: wt(13, c: const Color(0xA6FFFFFF)),
              ),
            ),
          ],
        ),
      ),
      ValueListenableBuilder(
        valueListenable: deck.time,
        builder: (_, t, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(clockAt(now), style: wt(15, w: FontWeight.w600)),
            if (t.duration > Duration.zero)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  'Ends at ${clockAt(now.add(t.left))}',
                  style: wt(12, w: FontWeight.w500, c: const Color(0xA6FFFFFF)),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _middle() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      WRound(Icons.replay_10_rounded, tip: 'Back 10 seconds (Left)', size: 64, onTap: () => acts.seekBy(const Duration(seconds: -10))),
      const SizedBox(width: 88),
      // A stall turns the circle round the big key, where the eye already is.
      Stack(
        alignment: Alignment.center,
        children: [
          WRound(deck.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, tip: deck.playing ? 'Pause (Space)' : 'Play (Space)', size: 84, onTap: acts.toggle),
          IgnorePointer(child: WatchStall(on: stalled, size: 98)),
        ],
      ),
      const SizedBox(width: 88),
      WRound(Icons.forward_10_rounded, tip: 'Forward 10 seconds (Right)', size: 64, onTap: () => acts.seekBy(const Duration(seconds: 10))),
    ],
  );

  Widget _bottom(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ValueListenableBuilder(
        valueListenable: deck.time,
        builder: (_, t, _) {
          final chapter = chapterAt(deck.chapters, t.position);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  chapter?.title ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(13, c: const Color(0xBFFFFFFF)),
                ),
              ),
              Text('${span(t.position)} / ${span(t.duration)}', style: wt(isTv ? 16 : 15, w: FontWeight.w600)),
            ],
          );
        },
      ),
      const SizedBox(height: 10),
      // A remote seeks with Left and Right while the controls are hidden, so the
      // bar is only there to read.
      ExcludeFocus(
        child: WatchSeekBar(deck: deck, onSeek: acts.seek),
      ),
      const SizedBox(height: 20),
      Row(
        children: [
          WRound(deck.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, tip: deck.playing ? 'Pause' : 'Play', size: 48, focusNode: playKey, onTap: acts.toggle),
          if (acts.previous != null) ..._gap(WRound(Icons.skip_previous_rounded, tip: 'Previous episode (Shift+P)', size: 48, onTap: acts.previous)),
          if (acts.next != null) ..._gap(WRound(Icons.skip_next_rounded, tip: 'Next episode (Shift+N)', size: 48, onTap: acts.next)),
          ..._gap(WRound(Icons.subtitles_outlined, tip: 'Subtitles (C)', size: 48, onTap: acts.subtitles)),
          ..._gap(WRound(Icons.graphic_eq_rounded, tip: 'Audio', size: 48, onTap: acts.audio)),
          ..._gap(WRound(Icons.video_library_outlined, tip: 'Sources', size: 48, onTap: acts.sources)),
          if (acts.episodes != null) ..._gap(WRound(Icons.view_list_rounded, tip: 'Episodes', size: 48, onTap: acts.episodes)),
          ..._gap(WRound(Icons.more_horiz_rounded, tip: 'More (O)', size: 48, onTap: acts.more)),
          const Spacer(),
          if (!isTv) ...[
            WRound(deck.volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, tip: 'Mute (M)', size: 42, onTap: acts.mute),
            SizedBox(
              width: 150,
              child: _Volume(value: deck.volume, onChanged: acts.volume),
            ),
            const SizedBox(width: 12),
            if (acts.popOut != null) ...[WRound(Icons.picture_in_picture_alt_rounded, tip: 'Pop out (P)', size: 48, onTap: acts.popOut), const SizedBox(width: 12)],
            WRound(full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, tip: 'Full screen (F)', size: 48, onTap: acts.fullscreen),
          ],
        ],
      ),
    ],
  );

  static List<Widget> _gap(Widget w) => [const SizedBox(width: 12), w];
}

class _Fade extends StatelessWidget {
  const _Fade({required this.top});
  final bool top;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: top ? Alignment.topCenter : Alignment.bottomCenter,
          end: top ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [
            Colors.black.withValues(alpha: top ? 0.75 : 0.85),
            Colors.transparent,
          ],
        ),
      ),
    ),
  );
}

class _Volume extends StatelessWidget {
  const _Volume({required this.value, required this.onChanged});
  final double value;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) => SliderTheme(
    data: SliderTheme.of(context).copyWith(
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: SliderComponentShape.noOverlay,
      activeTrackColor: W0.text,
      inactiveTrackColor: const Color(0x4DFFFFFF),
      thumbColor: W0.text,
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Slider(value: value.clamp(0, 100), max: 100, onChanged: onChanged),
    ),
  );
}

/// The timeline: white played part, a lighter buffered part, chapter ticks.
/// A click or a drag goes straight to that spot. With a mouse over it, a small
/// label above says the time there, and the chapter when the file has them.
class WatchSeekBar extends StatefulWidget {
  const WatchSeekBar({super.key, required this.deck, required this.onSeek});
  final WatchDeck deck;
  final ValueChanged<Duration> onSeek;
  @override
  State<WatchSeekBar> createState() => _WatchSeekBarState();
}

class _WatchSeekBarState extends State<WatchSeekBar> {
  // Where the mouse is over the bar, from 0 to 1. Null when it is elsewhere.
  double? _over;

  void _hover(double? f) {
    if (f != _over) setState(() => _over = f);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final w = box.maxWidth;
      double frac(double x) => w <= 0 ? 0 : (x / w).clamp(0.0, 1.0);
      void at(double x) {
        final len = widget.deck.time.value.duration;
        if (len <= Duration.zero || w <= 0) return;
        widget.onSeek(len * frac(x));
      }

      return MouseRegion(
        cursor: SystemMouseCursors.click,
        onHover: (e) => _hover(frac(e.localPosition.dx)),
        onExit: (_) => _hover(null),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => at(d.localPosition.dx),
          onHorizontalDragUpdate: (d) {
            _hover(frac(d.localPosition.dx));
            at(d.localPosition.dx);
          },
          child: SizedBox(
            height: 22,
            child: ValueListenableBuilder(
              valueListenable: widget.deck.time,
              builder: (_, t, _) {
                final over = _over;
                final len = t.duration;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Center(
                      child: CustomPaint(
                        size: Size(w, isTv ? 8 : 10),
                        painter: _BarPainter(t, widget.deck.chapters, over: over, tint: progressTint(context), dot: isTv ? 7 : (over != null ? 9 : 7.5)),
                      ),
                    ),
                    if (over != null && len > Duration.zero)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 30,
                        child: CustomSingleChildLayout(
                          delegate: _TipAt(over),
                          child: SeekTip(time: len * over, chapter: chapterAt(widget.deck.chapters, len * over)?.title),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );
}

/// The label over the timeline: the time at the mouse, and its chapter.
class SeekTip extends StatelessWidget {
  const SeekTip({super.key, required this.time, this.chapter});
  final Duration time;
  final String? chapter;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      constraints: const BoxConstraints(maxWidth: 260),
      decoration: BoxDecoration(
        color: const Color(0xE6161616),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (chapter != null && chapter!.isNotEmpty)
            Text(
              chapter!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: wt(12, c: const Color(0xBFFFFFFF)),
            ),
          Text(span(time), style: wt(15, w: FontWeight.w700)),
        ],
      ),
    ),
  );
}

// Centres the label on the mouse, kept inside the bar's ends.
class _TipAt extends SingleChildLayoutDelegate {
  const _TipAt(this.f);
  final double f;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => c.loosen();
  @override
  Size getSize(BoxConstraints c) => Size(c.maxWidth, 60);
  @override
  Offset getPositionForChild(Size size, Size child) {
    final x = (size.width * f - child.width / 2).clamp(0.0, (size.width - child.width).clamp(0.0, double.infinity));
    return Offset(x, size.height - child.height);
  }

  @override
  bool shouldRelayout(_TipAt old) => old.f != f;
}

/// A turning circle while a stream waits on the network. It shows only once
/// the wait has gone on a moment, so a quick skip ahead does not flicker it.
class WatchStall extends StatefulWidget {
  const WatchStall({super.key, required this.on, this.size = 64});
  final bool on;
  final double size;
  @override
  State<WatchStall> createState() => _WatchStallState();
}

class _WatchStallState extends State<WatchStall> {
  Timer? _wait;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(WatchStall old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on) _arm();
  }

  void _arm() {
    _wait?.cancel();
    if (!widget.on) {
      if (_shown) setState(() => _shown = false);
      return;
    }
    _wait = Timer(stallShowAfter, () {
      if (mounted) setState(() => _shown = true);
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: _shown ? 1 : 0,
    duration: motion(context, const Duration(milliseconds: 200)),
    child: SizedBox.square(
      dimension: widget.size,
      child: _shown ? const CircularProgressIndicator(strokeWidth: 4, color: W0.text, backgroundColor: Color(0x33FFFFFF)) : null,
    ),
  );
}

/// How long a stall lasts before its circle shows.
const stallShowAfter = Duration(milliseconds: 600);

class _BarPainter extends CustomPainter {
  _BarPainter(this.t, this.chapters, {this.over, required this.tint, this.dot = 0});
  final WatchTime t;
  final List<WatchChapter> chapters;

  /// The played part and its dot: the profile's color. See [progressTint].
  final Color tint;

  /// The dot's radius at the place played to, or none at 0.
  final double dot;

  /// Where the mouse is, from 0 to 1, lit a little up to there.
  final double? over;

  @override
  void paint(Canvas c, Size size) {
    final len = t.duration.inMilliseconds;
    final r = Radius.circular(size.height / 2);
    double x(Duration d) => len <= 0 ? 0 : (d.inMilliseconds / len).clamp(0.0, 1.0) * size.width;
    void bar(double w, Color color) {
      if (w > 0) c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), r), Paint()..color = color);
    }

    bar(size.width, const Color(0x4DFFFFFF));
    bar(x(t.buffered), const Color(0x66FFFFFF));
    if (over != null) bar(over! * size.width, const Color(0x80FFFFFF));
    bar(x(t.position), tint);
    final tick = Paint()..color = Colors.black;
    for (final ch in chapters) {
      if (ch.start <= Duration.zero) continue;
      final at = x(ch.start);
      c.drawRect(Rect.fromLTWH(at - 1, 0, 2, size.height), tick);
    }
    // The dot at the place played to, over the chapter marks.
    if (dot > 0 && len > 0) c.drawCircle(Offset(x(t.position), size.height / 2), dot, Paint()..color = tint);
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.t != t || o.chapters != chapters || o.over != over || o.tint != tint || o.dot != dot;
}
