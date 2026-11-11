import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart' show MetaPreview;
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';
import '../popout.dart' show popOut;
import 'watch_preview.dart';

/// Trailer on a title's page: a piece of the film itself, in a window over the
/// page, the clip a hover card plays but large and with sound (the owner's
/// call, 2026-11-10, after YouTube's trailers would not play inside Vesper).
/// The title's picture shows until the clip starts, and again after it.
///
/// It plays even while a channel is in the pop-out, which goes quiet until
/// the window closes, and whatever the preview settings say, since it was
/// asked for. While it looks for a copy, and when none is ready, it says so,
/// rather than showing the picture with nothing happening (2026-11-11).
Future<void> watchPlayClip(BuildContext context, MetaPreview m) async {
  final was = watchPreviews.sound;
  // The page's own preview of this title is let go first: the window's clip
  // is the same title, and would otherwise share its turn and stop with it.
  watchPreviews.release();
  watchPreviews.setSound(true);
  final live = popOut.current?.engine.player;
  final heard = live?.state.volume;
  if (live != null) unawaited(live.setVolume(0));
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (d) => Center(
      child: FractionallySizedBox(
        widthFactor: 0.78,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: ColoredBox(
              color: Colors.black,
              child: WatchClipWindow(m, onClose: () => Navigator.of(d).pop()),
            ),
          ),
        ),
      ),
    ),
  );
  watchPreviews.setSound(was);
  if (live != null && heard != null && popOut.current?.engine.player == live) unawaited(live.setVolume(heard));
}

/// What the Trailer window says under the title, if anything.
enum ClipNote { finding, nothing, slow, none }

/// The inside of the Trailer window.
class WatchClipWindow extends StatefulWidget {
  const WatchClipWindow(this.m, {super.key, required this.onClose});
  final MetaPreview m;
  final VoidCallback onClose;

  /// How long a found copy may take to show its picture before the window says so.
  static const slowAfter = Duration(seconds: 25);

  @override
  State<WatchClipWindow> createState() => _WatchClipWindowState();
}

class _WatchClipWindowState extends State<WatchClipWindow> {
  ClipNote _note = ClipNote.finding;
  Timer? _slow;

  @override
  void initState() {
    super.initState();
    _slow = Timer(WatchClipWindow.slowAfter, () {
      if (mounted && _note == ClipNote.finding) setState(() => _note = ClipNote.slow);
    });
  }

  @override
  void dispose() {
    _slow?.cancel();
    super.dispose();
  }

  void _set(ClipNote n) {
    if (mounted && n != _note) setState(() => _note = n);
  }

  String? get _words => switch (_note) {
    ClipNote.finding => 'Finding a copy of the film…',
    ClipNote.nothing => 'No copy is ready to play right now. Press Play to pick a source.',
    ClipNote.slow => 'The copy is slow to start. Press Play to pick another source.',
    ClipNote.none => null,
  };

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final words = _words;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (m.background ?? m.poster case final art?) NetImage(art, fit: BoxFit.cover, failed: const SizedBox.expand()),
        WatchPreviewClip(m, trailer: true, after: const Duration(milliseconds: 400), onShowing: (on) => _set(ClipNote.none), onNothing: () => _set(ClipNote.nothing)),
        Positioned(
          right: 12,
          top: 12,
          child: IconButton.filledTonal(tooltip: 'Close', onPressed: widget.onClose, icon: const Icon(Icons.close_rounded)),
        ),
        Positioned(
          left: 18,
          right: 18,
          bottom: 14,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  m.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(18, w: FontWeight.w700).copyWith(shadows: const [Shadow(blurRadius: 8)]),
                ),
              ),
              if (words != null) ...[
                const SizedBox(width: 16),
                Flexible(
                  flex: 2,
                  child: Container(
                    key: const ValueKey('clip note'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_note == ClipNote.finding) ...[const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)), const SizedBox(width: 8)],
                        Flexible(child: Text(words, style: wt(13.5))),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
