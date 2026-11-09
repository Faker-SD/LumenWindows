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

  // A click on the note stops here: no next channel is tried until another click.
  bool _held = false;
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
  }

  static bool _picture(Engine e) => e.player.state.position > Duration.zero && (e.player.state.width ?? 0) > 0;

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.engine.failed.removeListener(_changed);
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
    if (failed && onFailed != null && !_told && !_held) {
      _told = true;
      _next = Timer(_nextAfter, () {
        if (mounted && !_held) onFailed();
      });
    }
    return ValueListenableBuilder<String?>(
      valueListenable: widget.engine.status,
      builder: (_, status, _) {
        // Reconnecting shows again over a picture that had started.
        final loading = !_playing || status == 'Reconnecting';
        if (!failed && !loading) return const SizedBox.shrink();
        final skips = onFailed != null;
        final (String head, String? line) = failed
            ? ('Not playing', !skips ? 'This channel gave nothing. Try another one.' : (_held ? 'Stopped on this channel. Click to go on.' : 'Trying the next channel. Click to stop here.'))
            : _slow
            ? ('Still loading', skips ? (_held ? 'Stopped on this channel. Click to go on.' : 'The next one is tried in a moment. Click to stop here.') : 'The next one is tried in a moment.')
            : (status == 'Reconnecting' ? 'Reconnecting' : 'Loading', skips && _held ? 'Stopped on this channel. Click to go on.' : null);
        final note = ColoredBox(
          color: const Color(0xB3000000),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (failed)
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
        if (!skips) return note;
        // A click holds the skip, and another lets it go. A failed channel then
        // moves on as it would have.
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() {
            _held = !_held;
            if (_held) {
              _next?.cancel();
              _told = false;
            }
          }),
          child: MouseRegion(cursor: SystemMouseCursors.click, child: note),
        );
      },
    );
  }
}
