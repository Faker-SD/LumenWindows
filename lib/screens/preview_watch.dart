import 'dart:async';

import 'package:flutter/material.dart';

import '../core/engine.dart';
import '../ui/look.dart';

// A preview with no picture by then is taken as not working, as the owner
// asked: five seconds, so a run of dead channels passes quickly.
const _slowAfter = Duration(seconds: 3);
const _gaveUpAfter = Duration(seconds: 5);

// Long enough to read that it did not play before the next one starts.
const _nextAfter = Duration(milliseconds: 1500);

/// Held by a click on a preview that is loading or not playing: no next
/// channel is tried until another click lets it go. Kept from one channel's
/// preview to the next.
final skipHeld = ValueNotifier(false);

/// What a preview says over its picture until the picture comes: loading,
/// taking long, or not playing. When it does not play and [onFailed] is
/// given, that is called once, a moment later, so the next channel can be
/// tried without anyone waiting on this one.
class PreviewWatch extends StatefulWidget {
  const PreviewWatch(this.engine, {super.key, this.dead = false, this.onFailed});
  final Engine engine;

  /// The channel gave nothing to play at all.
  final bool dead;
  final VoidCallback? onFailed;
  @override
  State<PreviewWatch> createState() => _PreviewWatchState();
}

class _PreviewWatchState extends State<PreviewWatch> {
  bool _playing = false;
  bool _slow = false;
  bool _gaveUp = false;
  bool _told = false;
  StreamSubscription<Duration>? _moved;
  Timer? _slowTimer;
  Timer? _gaveUpTimer;
  Timer? _next;

  @override
  void initState() {
    super.initState();
    final e = widget.engine;
    // Playing means a picture: sound alone, on a black screen, is not enough.
    _playing = _picture(e);
    _moved = e.player.stream.position.listen((_) {
      if (!_playing && _picture(e) && mounted) setState(() => _playing = true);
    });
    _slowTimer = Timer(_slowAfter, () {
      if (mounted && !_playing) setState(() => _slow = true);
    });
    _gaveUpTimer = Timer(_gaveUpAfter, () {
      if (mounted && !_playing) setState(() => _gaveUp = true);
    });
    e.failed.addListener(_changed);
    skipHeld.addListener(_changed);
  }

  static bool _picture(Engine e) => e.player.state.position > Duration.zero && (e.player.state.width ?? 0) > 0;

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.engine.failed.removeListener(_changed);
    skipHeld.removeListener(_changed);
    unawaited(_moved?.cancel());
    _slowTimer?.cancel();
    _gaveUpTimer?.cancel();
    _next?.cancel();
    super.dispose();
  }

  bool get _failed => widget.dead || widget.engine.failed.value || (_gaveUp && !_playing);

  @override
  Widget build(BuildContext context) {
    final failed = _failed;
    final onFailed = widget.onFailed;
    final held = onFailed != null && skipHeld.value;
    if (failed && onFailed != null && !_told && !held) {
      _told = true;
      _next = Timer(_nextAfter, () {
        if (mounted) onFailed();
      });
    }
    return ValueListenableBuilder<String?>(
      valueListenable: widget.engine.status,
      builder: (_, status, _) {
        // Reconnecting shows again over a picture that had started.
        final loading = !_playing || status == 'Reconnecting';
        if (!failed && !loading) return const SizedBox.shrink();
        final (String head, String? line) = held
            ? (failed ? 'Not playing' : 'Loading', 'Stopped on this channel. Click to go on to the next ones.')
            : failed
            ? ('Not playing', onFailed == null ? 'This channel gave nothing. Try another one.' : 'Trying the next channel. Click to stop here.')
            : _slow
            ? ('Still loading', onFailed == null ? 'The next one is tried in a moment.' : 'The next one is tried in a moment. Click to stop here.')
            : (status == 'Reconnecting' ? 'Reconnecting' : 'Loading', onFailed == null ? null : 'Click to stop here');
        final box = ColoredBox(
          color: const Color(0xB3000000),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (held)
                    const Icon(Icons.pause_circle_outline_rounded, size: 34, color: Ink0.dim)
                  else if (failed)
                    const Icon(Icons.error_outline_rounded, size: 34, color: Ink0.dim)
                  else
                    const SizedBox.square(dimension: 30, child: CircularProgressIndicator(strokeWidth: 3, color: Ink0.text)),
                  const SizedBox(height: 12),
                  Text(head, style: ts(16, w: FontWeight.w600)),
                  if (line != null) ...[const SizedBox(height: 4), Text(line, textAlign: TextAlign.center, style: ts(13.5, c: Ink0.dim))],
                ],
              ),
            ),
          ),
        );
        if (onFailed == null) return box;
        // A click holds the list on this channel, or lets it move on again.
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => skipHeld.value = !skipHeld.value, child: box),
        );
      },
    );
  }
}
