import 'package:flutter/material.dart';

import '../core/brain/finder.dart';
import '../core/device.dart' show isTv;
import '../core/data/play_data.dart';
import '../core/data/settings_data.dart' show SettingsData;
import '../core/data/sports_data.dart' show SportsData;
import '../core/engine.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show Press0;
import 'flag_logo.dart';
import 'guide_preview.dart' show previewsOff;
import 'player_languages.dart' show WatchingGame, takeHandedBack, takeQuietReturn;
import 'popout.dart';
import 'preview_watch.dart';

/// A feed playing on the game page, muted unless previews have sound: the one
/// the user pressed Preview on, or the best feed by itself, as `previewsGame` decides.
class GamePreview extends StatefulWidget {
  const GamePreview(this.id, {super.key, required this.onFull, required this.onClose, this.onFailed, this.game});
  final String id;

  /// The game, kept with the stream when it goes on in the pop-out.
  final WatchingGame Function()? game;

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

  // On a TV the OK that pressed Preview also reached the picture as it took
  // its place, and went full screen (the owner's Google TV, 2026-11-11). For a
  // moment after it appears, the picture lets OK pass.
  final _born = DateTime.now();

  /// The channel gave nothing to play.
  bool _dead = false;

  /// Kept for when the page closes, to hand a heard preview to the pop-out.
  Store? _store;
  WatchingGame? _game;

  @override
  void initState() {
    super.initState();
    _store = context.storeOnce;
    _game = widget.game?.call();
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
    // The pop-out playing this game's feed comes back here, sound and all.
    final out = popOut.current;
    if (out != null && out.channel == widget.id && out.game?.game != null && out.grab == null && out.captureId == null) {
      popOut.handBack();
      out.engine.tile = true;
      setState(() => _e = out.engine);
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
    if (isTv && DateTime.now().difference(_born) < const Duration(milliseconds: 900)) return;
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
      // Left by back or the menu with its sound on, it goes on in the pop-out.
      if (!popOutHeardPreview(e, widget.id, _store, game: _game)) e?.dispose();
    } else if (shown && _covered) {
      _covered = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _open());
    }
  }

  @override
  void dispose() {
    // Heard and left behind with its page: it carries on in the pop-out
    // (the owner asked for this back, 2026-11-04). Otherwise it stops.
    if (!popOutHeardPreview(_e, widget.id, _store, game: _game)) _e?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    void alongside() {
      popOut.allowPreviews();
      _open();
    }

    final keys = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (e != null) ...[PreviewVolume(e), const SizedBox(width: 8)],
        // A fresh start of the same feed, for a picture that froze, as the full player's Reload.
        if (e?.current case final now?) ...[GlassKey(Icons.refresh_rounded, size: 32, tip: 'Reload this channel', onTap: () => e!.play(now, fresh: true)), const SizedBox(width: 8)],
        GlassKey(Icons.fullscreen_rounded, size: 32, tip: 'Watch full screen', onTap: _full),
        const SizedBox(width: 8),
        GlassKey(Icons.close_rounded, size: 32, tip: 'Stop preview', onTap: widget.onClose),
      ],
    );
    // On a TV the keys sit in a row under the picture: over it, a remote could
    // never reach them, since they lie inside the picture's own place (the
    // owner's Google TV, 2026-11-11). Down from the picture lands on them, and
    // Left and Right move along them.
    if (isTv) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _picture(e, alongside)),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerLeft, child: keys),
        ],
      );
    }
    // A press on the picture watches it full screen, with sound. On a TV the
    // picture takes focus, so OK does the same; its rim sits outside the clip.
    return Stack(
      fit: StackFit.expand,
      children: [
        _picture(e, alongside),
        Positioned(right: 10, top: 10, child: keys),
      ],
    );
  }

  Widget _picture(Engine? e, VoidCallback alongside) => Press0(
    onTap: e == null ? null : _full,
    radius: 14,
    child: Clip0(
      radius: 14,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (e == null)
            ColoredBox(
              color: Ink0.panel,
              child: popOut.busy ? PreviewBesidePopOut(onChoose: alongside) : null,
            )
          else
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(onTap: _full, child: e.player.view()),
            ),
          if (e != null) PreviewWatch(e, dead: _dead, onFailed: widget.onFailed),
        ],
      ),
    ),
  );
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
        FlagLogo.of(context, Logo0(f.logo, f.title, size: 44), f.id),
        const SizedBox(height: 10),
        Text(
          f.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: ts(15, w: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        Action0('Preview', icon: Icons.picture_in_picture_alt_rounded, onTap: onPreview),
      ],
    ),
  );
}

/// The preview's place with nothing to show: what would put a game there, in plain words (the owner,
/// 2026-12-21: it stayed an empty box for someone with no list).
class NoPreview extends StatelessWidget {
  const NoPreview({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final lists = s.sourceList().isNotEmpty && !s.listsOff;
    return DecoratedBox(
      decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(22)),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.live_tv_rounded, size: 34, color: Ink0.dim),
              const SizedBox(height: 10),
              Text(
                lists ? 'None of your channels carries this game right now.' : 'Add a TV list or a sports addon to watch games here.',
                textAlign: TextAlign.center,
                style: ts(15, c: Ink0.dim),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
