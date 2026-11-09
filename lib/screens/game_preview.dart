import 'dart:async';

import 'package:flutter/material.dart';

import '../core/brain/finder.dart';
import '../core/data/play_data.dart';
import '../core/engine.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show Press0;
import 'guide_preview.dart' show previewsOff;
import 'player_languages.dart' show takeHandedBack, takeQuietReturn;
import 'popout.dart';
import 'preview_watch.dart';

/// A feed playing on the game page, muted unless previews have sound: the one
/// the user pressed Preview on, or the best feed by itself, as `previewsGame` decides.
class GamePreview extends StatefulWidget {
  const GamePreview(this.id, {super.key, required this.onFull, required this.onClose, this.onFailed});
  final String id;

  /// Called when this feed does not play, to try the next one.
  final VoidCallback? onFailed;
  /// Given the stream already playing, for the full player to carry on with.
  final void Function(Engine? playing) onFull;
  final VoidCallback onClose;
  @override
  State<GamePreview> createState() => _GamePreviewState();
}

class _GamePreviewState extends State<GamePreview> {
  Engine? _e;

  /// The channel gave nothing to play.
  bool _dead = false;


  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!mounted) return;
    // Back from the full player, its stream carries on here as it was.
    final back = takeHandedBack(widget.id);
    if (back != null) {
      takeQuietReturn();
      back.tile = true;
      setPreviewVolume(back, 0);
      setState(() => _e = back);
      return;
    }
    if (popOut.busy || previewsOff) return;
    final s = context.storeOnce;
    final e = previewEngine(s);
    // Back from the full player with its close key, the preview starts muted.
    if (takeQuietReturn()) setPreviewVolume(e, 0);
    setState(() => _e = e);
    final pl = await s.playQuietly(widget.id);
    if (!mounted) return;
    if (pl == null) return setState(() => _dead = true);
    await e.play(pl);
  }

  // The stream goes to the full player once it is playing; this preview then holds nothing.
  void _full() {
    final e = _e?.current == null ? null : _e;
    if (e != null) _e = null;
    widget.onFull(e);
  }

  // Another page over this one, such as the next game opened from this page,
  // stops the preview, so two never play at once. It starts again on return.
  bool _covered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (!shown && !_covered) {
      _covered = true;
      final e = _e;
      _e = null;
      e?.dispose();
    } else if (shown && _covered) {
      _covered = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _open());
    }
  }

  @override
  void dispose() {
    // A preview stops with its page, heard or not (the owner's call, 2026-11-04).
    _e?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    void alongside() {
      popOut.allowPreviews();
      _open();
    }

    // A press on the picture watches it full screen, with sound. On a TV the
    // picture takes focus, so OK does the same; its rim sits outside the clip.
    return Stack(
      fit: StackFit.expand,
      children: [
        Press0(
          onTap: e == null ? null : _full,
          radius: 14,
          child: Clip0(
            radius: 14,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (e == null)
                  ColoredBox(color: Ink0.panel, child: popOut.busy ? PreviewBesidePopOut(onChoose: alongside) : null)
                else
                  MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(onTap: _full, child: e.player.view())),
                if (e != null) PreviewWatch(e, dead: _dead, onFailed: widget.onFailed),
              ],
            ),
          ),
        ),
        Positioned(
          right: 10,
          top: 10,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (e != null) ...[PreviewVolume(e), const SizedBox(width: 8)],
              // Plays the same feed again from fresh, as the full player's Reload does.
              if (e != null) ...[GlassKey(Icons.refresh_rounded, size: 32, tip: 'Reload', onTap: () => unawaited(e.retry())), const SizedBox(width: 8)],
              GlassKey(Icons.fullscreen_rounded, size: 32, tip: 'Watch full screen', onTap: _full),
              const SizedBox(width: 8),
              GlassKey(Icons.close_rounded, size: 32, tip: 'Stop preview', onTap: widget.onClose),
            ],
          ),
        ),
      ],
    );
  }
}

/// Where the preview plays, before Preview is pressed: the best feed and the way in.
class PreviewSlot extends StatelessWidget {
  const PreviewSlot(this.f, {super.key, required this.onPreview});
  final Feed f;
  final VoidCallback onPreview;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(22)),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Logo0(f.logo, f.title, size: 44),
        const SizedBox(height: 10),
        Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(15, w: FontWeight.w600)),
        const SizedBox(height: 14),
        Action0('Preview', icon: Icons.picture_in_picture_alt_rounded, onTap: onPreview),
      ],
    ),
  );
}
