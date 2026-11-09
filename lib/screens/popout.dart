import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';

import '../core/data/capture_data.dart';
import '../core/data/play_data.dart';
import '../core/data/player_prefs.dart';
import '../core/db.dart';
import '../core/device.dart';
import '../core/engine.dart';
import '../core/recorder.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import 'popout_keys.dart';
import 'player_languages.dart' show WatchingGame, watchingGame;
import 'player_round.dart' show closeRound;

export 'popout_keys.dart';

const _rememberEvery = Duration(seconds: 15);
const _edge = 10.0;
const _minW = 240.0;
const _maxW = 760.0;
const _startW = 380.0;
const _aspect = 16 / 9;

/// Where the window may sit: anywhere, as long as it stays on screen.
Offset keepOnScreen(Offset at, Size window, Size box) {
  final x = (window.width - box.width - _edge).clamp(_edge, double.infinity);
  final y = (window.height - box.height - _edge).clamp(_edge, double.infinity);
  return Offset(at.dx.clamp(_edge, x), at.dy.clamp(_edge, y));
}

/// A stream handed over by the full player, with what it needs to go back.
class PoppedOut {
  const PoppedOut({required this.engine, required this.now, this.channel, this.home, this.episode, this.clip, this.captureId, this.grab, this.game});
  final Engine engine;
  final Playable now;
  final String? channel;
  final String? home;
  final Row0? episode;
  final int? clip;
  final int? captureId;
  final StreamGrab? grab;

  /// The game it came from, so Expand goes back to that game's player and its
  /// page can take the stream back into its preview.
  final WatchingGame? game;
}

/// Something besides a live stream that can sit in the pop-out window. Movies
/// & Shows hands its player over this way (watch_player_popout.dart), so both
/// share one window, one place on screen, and one thing playing at a time.
abstract class PopOutGuest {
  /// The picture, filling the window.
  Widget picture();

  /// What shows over the picture while the mouse is on the window: the title
  /// and the keys. The window draws its frame and the resize corner itself.
  Widget controls({required VoidCallback expand, required VoidCallback close});

  /// Back to its own full player, still playing.
  void expand();

  /// Stops it, keeping the place.
  Future<void> close();
}

/// Holds the one stream playing outside the full player. Previews check it
/// first, because many accounts allow a single connection.
class PopOut extends ChangeNotifier {
  PoppedOut? current;

  /// A film or episode from Movies & Shows, when that is what is popped out.
  PopOutGuest? guest;
  Store? _store;

  /// The store the window plays for, while it holds a stream.
  Store? get store => _store;
  Timer? _beat;

  /// Anything playing in the pop-out, live or from Movies & Shows. Previews
  /// stay quiet, or off, while this is true.
  bool get active => current != null || guest != null;

  /// A Movies & Shows title plays in the pop-out's own window, on Windows
  /// (ADR 0017). Previews still play, but start quiet.
  bool windowed = false;

  /// The user chose to preview beside the pop-out, until it closes.
  bool previewsToo = false;

  /// Whether a live preview should stay out of the way. Many accounts allow one
  /// stream. A film from Movies & Shows does not use the account's connection.
  bool get busy => current != null && !previewsToo;

  void host(PopOutGuest g) {
    previewsToo = false;
    guest = g;
    notifyListeners();
  }

  /// Takes the guest out of the window without stopping it.
  PopOutGuest? letGo() {
    final g = guest;
    guest = null;
    if (g != null) notifyListeners();
    return g;
  }

  void allowPreviews() {
    previewsToo = true;
    notifyListeners();
  }

  void take(PoppedOut p, Store store) {
    previewsToo = false;
    current = p;
    _store = store;
    p.engine.failed.addListener(_failed);
    _beat = Timer.periodic(_rememberEvery, (_) => _remember());
    notifyListeners();
  }

  void _failed() {
    if (current?.engine.failed.value ?? false) close();
  }

  void _remember() {
    final p = current;
    if (p == null || p.now.live || p.now.itemId == null) return;
    final st = p.engine.player.state;
    if (st.duration > Duration.zero) _store?.noteProgress(p.now.itemId!, st.position.inMilliseconds, st.duration.inMilliseconds);
  }

  /// Gives the stream back to the full player, still running.
  PoppedOut? handBack() {
    final p = current;
    _beat?.cancel();
    p?.engine.failed.removeListener(_failed);
    current = null;
    if (p != null) notifyListeners();
    return p;
  }

  Future<void> close() async {
    await letGo()?.close();
    _remember();
    final s = _store;
    final p = handBack();
    if (p == null) return;
    final grab = p.grab;
    await grab?.stop();
    if (p.captureId != null) s?.endCapture(p.captureId!, state: grab?.wrote ?? false ? 'done' : 'failed');
    await p.engine.dispose();
  }
}

final popOut = PopOut();

/// The channel the pop-out plays for game [gameId], when it holds that game's
/// stream and nothing records from it: the game's page takes it back into its
/// preview, where it plays on as it was.
String? popOutFeedOf(String gameId) {
  final p = popOut.current;
  if (p == null || p.game?.game != gameId || p.grab != null || p.captureId != null) return null;
  return p.channel;
}

/// Where a preview would be while the pop-out holds the stream, with the way to
/// have both. One press covers every preview until the pop-out closes.
class PreviewBesidePopOut extends StatelessWidget {
  const PreviewBesidePopOut({super.key, required this.onChoose});
  final VoidCallback onChoose;
  @override
  Widget build(BuildContext context) => Center(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Your pop-out is playing', style: ts(14, c: Ink0.dim)),
            const SizedBox(height: 10),
            Tag('Preview here too', icon: Icons.play_arrow_rounded, onTap: onChoose),
            const SizedBox(height: 8),
            Text('Uses a second connection. Some accounts allow only one.', style: ts(12.5, c: Ink0.faint)),
          ],
        ),
      ),
    ),
  );
}

/// Preview volume, 0 to 100, once set over one preview: it carries to every
/// preview after, until Vesper closes. Null until then.
final previewVolumeChoice = ValueNotifier<double?>(null);

// What unmuting goes back to.
double _heardAt = 100;

/// A preview's volume. Until one is set, "Previews start with sound" decides,
/// and a playing pop-out keeps previews quiet.
double previewVolume(Store s) => previewVolumeChoice.value ?? (s.previewSound && !popOut.active && !popOut.windowed ? 100 : 0);

bool previewSoundOn(Store s) => previewVolume(s) > 0;

/// An engine for a preview, at the volume previews have now. Volume is what is
/// set, not mpv's mute, because a player that starts muted starts at volume 0.
Engine previewEngine(Store s) {
  final e = Engine(muted: !previewSoundOn(s), tile: true);
  unawaited(e.player.setVolume(previewVolume(s)));
  return e;
}

void setPreviewVolume(Engine e, double v) {
  if (v > 0) _heardAt = v;
  previewVolumeChoice.value = v;
  unawaited(e.player.setVolume(v));
}

/// Sound over a preview's picture: the key mutes and unmutes, the bar sets the
/// level, both on the stream already playing. A TV gets the key alone, so the
/// remote's left and right still move between things.
class PreviewVolume extends StatelessWidget {
  const PreviewVolume(this.engine, {super.key});
  final Engine engine;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double?>(
    valueListenable: previewVolumeChoice,
    builder: (context, _, _) {
      final v = previewVolume(context.storeOnce);
      final key = Tooltip(
        message: v > 0 ? 'Mute preview' : 'Turn sound on',
        child: Lift(
          radius: 16,
          onTap: () => setPreviewVolume(engine, v > 0 ? 0 : _heardAt),
          child: SizedBox.square(dimension: 32, child: Icon(v == 0 ? Icons.volume_off_rounded : (v < 50 ? Icons.volume_down_rounded : Icons.volume_up_rounded), size: 17, color: Ink0.text)),
        ),
      );
      return Glass0(
        radius: 16,
        blur: 14,
        child: isTv
            ? key
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  key,
                  SizedBox(
                    width: 92,
                    height: 32,
                    child: SliderTheme(
                      data: SliderTheme.of(context)
                          .copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6), overlayShape: const RoundSliderOverlayShape(overlayRadius: 12)),
                      child: Slider(value: v, max: 100, onChanged: (x) => setPreviewVolume(engine, x)),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
      );
    },
  );
}

/// Floats the stream over every screen. Drag it anywhere, pull its corner to
/// resize it, and double-click to go back to full size.
class PopOutLayer extends StatefulWidget {
  const PopOutLayer({super.key, required this.child, required this.onExpand});
  final Widget child;
  final ValueChanged<PoppedOut> onExpand;
  @override
  State<PopOutLayer> createState() => _PopOutLayerState();
}

class _PopOutLayerState extends State<PopOutLayer> {
  Offset? _at;
  double _w = _startW;
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    popOut.addListener(_changed);
    final s = context.storeOnce;
    _w = (double.tryParse(s.pref('popout.w') ?? '') ?? _startW).clamp(_minW, _maxW);
    final x = double.tryParse(s.pref('popout.x') ?? '');
    final y = double.tryParse(s.pref('popout.y') ?? '');
    if (x != null && y != null) _at = Offset(x, y);
  }

  @override
  void dispose() {
    popOut.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _save() {
    final s = context.storeOnce;
    final at = _at;
    if (at != null) {
      s.setPref('popout.x', at.dx.toStringAsFixed(0));
      s.setPref('popout.y', at.dy.toStringAsFixed(0));
    }
    s.setPref('popout.w', _w.toStringAsFixed(0));
  }

  // Two clicks on the picture go back to full size. Counted here, because a
  // double tap detector would hold every click on the keys back (DESIGN.md).
  DateTime? _clickAt;
  void _click() {
    final now = DateTime.now();
    final last = _clickAt;
    _clickAt = now;
    if (last == null || now.difference(last) > kDoubleTapTimeout) return;
    _clickAt = null;
    _expand();
  }

  void _expand() {
    final g = popOut.guest;
    if (g != null) return g.expand();
    final p = popOut.handBack();
    if (p != null) widget.onExpand(p);
  }

  // The level unmuting goes back to.
  double _popHeard = 100;

  // The live stream's title and keys.
  Widget _liveKeys(PoppedOut p) {
    final player = p.engine.player;
    return Stack(
      children: [
        Positioned(
          left: 12,
          right: 204,
          top: 13,
          child: Text(p.now.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: popOutTitle),
        ),
        Positioned(
          right: 8,
          top: 8,
          child: Row(
            children: [
              // Mute, and a bar for the level. Unmuting goes back to the level before.
              StreamBuilder(
                stream: player.stream.volume,
                initialData: player.state.volume,
                builder: (context, v) {
                  final level = (v.data ?? 100).clamp(0.0, 100.0);
                  final off = level == 0;
                  if (!off) _popHeard = level;
                  return Row(
                    children: [
                      PopOutKey(off ? Icons.volume_off_rounded : Icons.volume_up_rounded, off ? 'Turn sound on' : 'Mute', () => player.setVolume(off ? _popHeard : 0)),
                      SizedBox(
                        width: 80,
                        height: 30,
                        child: SliderTheme(
                          data: SliderTheme.of(context)
                              .copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6), overlayShape: const RoundSliderOverlayShape(overlayRadius: 12)),
                          child: Slider(value: level, max: 100, semanticFormatterCallback: (x) => 'Volume ${x.round()}', onChanged: (x) => unawaited(player.setVolume(x))),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(width: 6),
              PopOutKey(Icons.open_in_full_rounded, 'Back to full size', _expand),
              const SizedBox(width: 6),
              PopOutKey(Icons.close_rounded, 'Close', popOut.close),
            ],
          ),
        ),
      ],
    );
  }

  Widget _window(Widget picture, Widget keys, Size size, Size window) {
    return Material(
      type: MaterialType.transparency,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onPanUpdate: (d) => setState(() => _at = keepOnScreen((_at ?? Offset.zero) + d.delta, window, size)),
          onPanEnd: (_) => _save(),
          onTap: _click,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.9, end: 1),
            duration: motion(context, glide),
            curve: ease,
            builder: (_, t, c) => Opacity(
              opacity: ((t - 0.9) * 10).clamp(0, 1),
              child: Transform.scale(scale: t, child: c),
            ),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: squircle(16),
                shadows: [BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 34, offset: const Offset(0, 14))],
              ),
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    picture,
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: squircle(16, side: BorderSide(color: Ink0.text.withValues(alpha: 0.18), width: 1)),
                        ),
                      ),
                    ),
                    AnimatedOpacity(
                      opacity: _hover ? 1 : 0,
                      duration: quick,
                      child: IgnorePointer(
                        ignoring: !_hover,
                        child: Stack(
                          children: [
                            Positioned.fill(child: keys),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanUpdate: (d) => setState(() => _w = (_w + d.delta.dx).clamp(_minW, (window.width - _edge * 2).clamp(_minW, _maxW))),
                                onPanEnd: (_) => _save(),
                                child: const MouseRegion(
                                  cursor: SystemMouseCursors.resizeDownRight,
                                  child: SizedBox.square(
                                    dimension: 28,
                                    child: Align(
                                      alignment: Alignment(0.5, 0.5),
                                      child: Icon(Icons.south_east_rounded, size: 13, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = popOut.current;
    final g = popOut.guest;
    return LayoutBuilder(
      builder: (_, box) {
        final window = box.biggest;
        final size = Size(_w, _w / _aspect);
        final corner = Offset(window.width - size.width - 20, window.height - size.height - 20);
        final at = keepOnScreen(_at ?? corner, window, size);
        _at ??= at;
        return Stack(
          children: [
            Positioned.fill(child: widget.child),
            if (g != null)
              Positioned(
                left: at.dx,
                top: at.dy,
                width: size.width,
                height: size.height,
                child: _window(g.picture(), g.controls(expand: _expand, close: popOut.close), size, window),
              )
            else if (p != null)
              Positioned(
                left: at.dx,
                top: at.dy,
                width: size.width,
                height: size.height,
                child: _window(p.engine.player.view(fill: Colors.black), _liveKeys(p), size, window),
              ),
          ],
        );
      },
    );
  }
}

/// Whether a stream may go on in the pop-out. A TV, and any Android box, has
/// no mouse to move or close it with, and a stream carried under the browsing
/// screens is too much for a cheap box, so there a preview simply stops with
/// its page (docs/TV.md, Pop-out is off).
bool get canPopOut => hasWindow && !isTv;

/// Set for a moment while the user leaves a page by its back key or the side
/// menu, so a preview that closes with it can tell leaving from switching.
bool leavingPage = false;
Timer? _leftAt;

/// Runs [go], a way off this page, with [leavingPage] set for a second.
void leavePage(VoidCallback go) {
  leavingPage = true;
  _leftAt?.cancel();
  _leftAt = Timer(const Duration(seconds: 1), () => leavingPage = false);
  go();
}

/// A preview with its sound on, closing because its page was left by its
/// back key or the side menu, carries on in the pop-out, small and movable,
/// instead of stopping. True when it did, so the preview must not close its
/// stream. Not on a TV or Android box, where nothing could move or close it.
bool popOutHeardPreview(Engine? e, String? channel, Store? store, {WatchingGame? game}) {
  if (!canPopOut || !leavingPage || e == null || store == null || popOut.active || e.failed.value || e.current == null || e.player.state.volume <= 0) return false;
  // The preview closes while the screen is being torn down, when nothing may
  // be rebuilt, so the pop-out takes the stream a moment later.
  final now = e.current!;
  scheduleMicrotask(() {
    try {
      popOut.take(PoppedOut(engine: e, now: now, channel: channel, home: channel, game: game), store);
    } catch (_) {
      // A stream nobody can see or close is worse than none.
      unawaited(e.dispose());
    }
  });
  return true;
}


/// Opens the full player from the pop-out with [open]. A game page's preview
/// keeps its game, so the player has the same keys as from the scores: its
/// feeds, languages and the other games. Closed with its close key, it goes
/// back to the pop-out.
Future<void> expandPopOut(PoppedOut p, Future<void> Function() open) async {
  final g = p.game;
  if (g == null) return open();
  watchingGame = g;
  try {
    await open();
  } finally {
    if (identical(watchingGame, g)) watchingGame = null;
    closeRound();
    final e = g.handed;
    g.handed = null;
    final s = popOut.store;
    final now = e?.current;
    if (e != null) {
      if (s != null && now != null && !popOut.active) {
        popOut.take(PoppedOut(engine: e, now: now, channel: g.backTo, home: g.backTo, game: g), s);
      } else {
        unawaited(e.dispose());
      }
    }
  }
}
