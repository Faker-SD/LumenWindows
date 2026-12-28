import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack, Tracks;
import 'package:window_manager/window_manager.dart';

import '../core/addons/stream_headers.dart' show playAddon; import '../core/data/our_addons.dart' show kindOf;
import '../core/data/player_prefs.dart';
import '../core/device.dart' show hasWindow, isTv;
import '../core/engine.dart';
import '../core/knobs.dart' show playerOnTop; import '../core/lights/lights_watch.dart';
import '../core/sources/skip_segments.dart' show SkipPart;
import '../core/sources/stremio.dart';
import '../core/sources/tmdb_more.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show isBack, isOk;
import 'addon_multi_keys.dart' show MultiStart, openAddonMulti, liveKind;
import 'addon_play_overlay.dart';
import 'addon_player_bar.dart';
import 'addon_player_settings.dart';
import 'addon_player_sheets.dart'; import 'send_report.dart' show didntWork;
import 'space_key.dart';
import 'player_panels.dart' show applySavedTracks, subtitleLook, trackKey;
import 'watch/watch_our_subs.dart' show OurSubs;

/// The player's gold, where Nuvio uses blue.
Color get gold => accentNow;

const _fits = {'Fit': BoxFit.contain, 'Fill': BoxFit.cover, 'Stretch': BoxFit.fill};
const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// The player for the addons' films and series, laid out as in Nuvio: the
/// picture, at the top right the small window, full screen and close keys,
/// at the foot the title and stream, the progress bar, and the keys for
/// play, picture size, speed, subtitles, audio, sources and details, with the
/// volume and the time on the right. Episodes, skipping and the next episode
/// come from [PlayOverlay], drawn over it.
class AddonPlayerScreen extends StatefulWidget {
  const AddonPlayerScreen({super.key, required this.engine, required this.store, required this.item, required this.kind, required this.stream, required this.now, required this.titleOf, this.video, this.onTmdb, this.subs, this.findNext, this.onDownload, this.onPopOut, this.pauseExtra, this.keepEngine, this.pauseSide, this.nextByAddon = false});
  final Engine engine;
  final Store store;
  final AddonItem item;
  final String kind;
  final AddonStream stream;
  final Playable now;
  final AddonVideo? video;
  final String Function(AddonVideo v) titleOf;
  final void Function(TmdbTitle t)? onTmdb;

  /// Movies & Shows' subtitles, used in place of our own when given.
  final OurSubs? subs;

  /// How the next episode's stream is found, for Movies & Shows.
  final Future<AddonStream?> Function(AddonVideo v, AddonStream now)? findNext;

  /// Movies & Shows: Download, picture-in-picture, and the cast while paused.
  final String Function()? onDownload;
  final VoidCallback? onPopOut;
  /// True once the pop-out took the engine, so leaving does not stop it.
  final bool Function()? keepEngine;
  final Widget Function(AddonVideo? v)? pauseExtra;
  final Widget Function(AddonVideo? v)? pauseSide;
  final bool nextByAddon;
  @override
  State<AddonPlayerScreen> createState() => _AddonPlayerScreenState();
}

class _AddonPlayerScreenState extends State<AddonPlayerScreen> {
  Engine get _e => widget.engine;
  String get _kind => kindOf(widget.item.type) == widget.item.type ? widget.item.type : widget.kind;
  late AddonStream _stream = widget.stream;
  late AddonVideo? _video = widget.video;
  final _panel = ValueNotifier<String?>(null);
  final _subs = <StreamSubscription<Object?>>[];
  final _focus = FocusNode();
  // On a TV, where the remote lands when the controls come up.
  final _playNode = FocusNode(debugLabel: 'play');

  bool _shown = true;
  Timer? _hide;
  String? _sheet;
  String _fit = 'Fit';
  double _speed = 1;
  bool _full = false;
  bool _wasFull = false;
  bool _tracksSet = false;
  Duration? _dragTo;
  double _subDelay = 0;

  // mpv is told to play as the stream opens, before media_kit hears of it,
  // so its playing flag can stay false: mpv's own pause is asked instead.
  bool _playing = true;
  Timer? _ask; LightsWatch? _lights;

  // Until the first picture, the title's backdrop shows, as in Nuvio.
  late bool _begun = _e.player.state.position > Duration.zero;

  late final _space = SpaceKey(() => unawaited(_toggle()), _focus);

  @override
  void initState() {
    super.initState();
    if (!isTv) _space.start();
    // As the live player does: the pages under it wait, so nothing there holds up the picture.
    playerOnTop = true;
    _subs.add(_e.player.stream.tracks.listen(_tracks));
    _subs.add(_e.player.stream.playing.listen((on) {
      if (mounted) setState(() => _playing = on);
    }));
    _subs.add(_e.player.stream.position.listen((p) {
      if (p > Duration.zero && !_begun && mounted) setState(() => _begun = true);
    }));
    _ask = Timer.periodic(const Duration(seconds: 1), (_) => _readPause());
    _lights = LightsWatch(film: !liveKind(_kind), playing: () => _playing);
    _panel.addListener(_redraw);
    // The position redraws only the foot (see build), not the picture and all over it.
    for (final st in [_e.player.stream.duration, _e.player.stream.buffering, _e.player.stream.volume]) {
      _subs.add(st.listen((_) {
        if (mounted) setState(() {});
      }));
    }
    _e.failed.addListener(_redraw);
    _e.status.addListener(_redraw);
    _wake();
    // On a TV the remote must reach the player whatever held focus before it
    // opened (the owner's Google TV, 2026-11-11: no arrow brought the controls
    // up). It takes focus as it opens, and hears the remote itself while focus
    // is anywhere outside it.
    if (isTv) {
      HardwareKeyboard.instance.addHandler(_remote);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_focus.hasFocus) _focus.requestFocus();
      });
    }
    // A TV has no window to make full screen (window_manager is desktop only).
    if (hasWindow) {
      unawaited(windowManager.isFullScreen().then((v) {
        _wasFull = v;
        if (mounted) setState(() => _full = v);
      }));
    }
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  void _tracks(Tracks t) {
    // Movies & Shows' subtitles choose audio and subtitles themselves.
    if (_tracksSet || widget.subs != null) return;
    // Remembered per title, as a channel's are, else the preferred languages.
    _tracksSet = applySavedTracks(widget.store, _e, 'addon:${widget.item.id}', t);
  }

  // The controls show on any move and hide three seconds after, while playing.
  void _wake() {
    _hide?.cancel();
    if (!_shown) setState(() => _shown = true);
    _hide = Timer(Duration(seconds: isTv ? 5 : 3), () {
      if (mounted && _playing && _sheet == null && _panel.value == null && _dragTo == null) {
        setState(() => _shown = false);
        // The remote goes back to the picture, where its arrows skip.
        if (isTv && _inControls) _focus.requestFocus();
      }
    });
  }

  // Play or pause, told to mpv straight, as media_kit may think it paused.
  Future<void> _toggle() async {
    final n = _e.player.mpv;
    final to = !_playing;
    setState(() => _playing = to);
    _wake();
    if (n == null) return _e.player.playOrPause();
    try {
      await n.setProperty('pause', to ? 'no' : 'yes');
    } on Object {
      await _e.player.playOrPause();
    }
  }

  static void _end(StreamSubscription<Object?> s) => unawaited(s.cancel());
  Future<void> _readPause() async {
    final n = _e.player.mpv;
    if (n == null) return;
    try {
      final on = await n.getProperty('pause') != 'yes';
      if (mounted && on != _playing) setState(() => _playing = on);
    } on Object {
      // Closing: nothing to ask.
    }
  }

  Future<void> _setDelay(double v) async {
    setState(() => _subDelay = v);
    try {
      await _e.player.mpv?.setProperty('sub-delay', '$v');
    } on Object {
      // A player without mpv keeps its timing.
    }
  }

  Future<void> _toggleFull() async {
    final to = !_full;
    await windowManager.setFullScreen(to);
    if (mounted) setState(() => _full = to);
  }

  void _close() => Navigator.of(context).maybePop();

  void _seekBy(int s) {
    final p = _e.player.state.position + Duration(seconds: s);
    final d = _e.player.state.duration;
    unawaited(_e.player.seek(p < Duration.zero ? Duration.zero : (d > Duration.zero && p > d ? d : p)));
    _wake();
  }

  void _volumeBy(double v) {
    unawaited(_e.player.setVolume((_e.player.state.volume + v).clamp(0, 100).toDouble()));
    _wake();
  }

  Future<void> _setSpeed(double v) async {
    setState(() {
      _speed = v;
      _sheet = null;
    });
    try {
      await _e.player.mpv?.setProperty('speed', '$v');
    } on Object {
      // A player without mpv keeps normal speed.
    }
  }

  // The remote, heard before focus has a say, only while focus is outside the
  // player; inside it, the player's own Focus below hears it.
  bool _remote(KeyEvent k) {
    if (!mounted || _focus.hasFocus) return false;
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    _focus.requestFocus();
    return _tvKey(k) == KeyEventResult.handled;
  }

  // Focus is on a key of the controls, not on the picture.
  bool get _inControls {
    final p = FocusManager.instance.primaryFocus;
    return p != null && p != _focus && _focus.hasFocus;
  }

  void _showControls() {
    _wake();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _playNode.requestFocus();
    });
  }

  // The remote (the owner's Google TV, 2026-11-11: no way to reach pause, next
  // episode, subtitles or sources). On the picture, Left and Right skip 10 s,
  // and OK, Up or Down bring the controls up with Play lit. With the controls
  // up, the arrows move between keys and OK presses one. Back closes a panel,
  // then puts the controls away, then leaves.
  KeyEventResult? _tvKey(KeyEvent k) {
    final key = k.logicalKey;
    if (isBack(key)) {
      if (k is! KeyDownEvent) return KeyEventResult.handled;
      if (_sheet != null || _panel.value != null) {
        setState(() => _sheet = null);
        _panel.value = null;
        _showControls();
      } else if (_shown && _inControls) {
        _hide?.cancel();
        setState(() => _shown = false);
        _focus.requestFocus();
      } else {
        _close();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlayPause || key == LogicalKeyboardKey.mediaPlay || key == LogicalKeyboardKey.mediaPause) {
      if (k is KeyDownEvent) unawaited(_toggle());
      _wake();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward || key == LogicalKeyboardKey.mediaRewind) {
      _seekBy(key == LogicalKeyboardKey.mediaFastForward ? 30 : -10);
      _wake();
      return KeyEventResult.handled;
    }
    // A panel or sheet, or the controls, take the arrows and OK themselves.
    if (_sheet != null || _panel.value != null || (_shown && _inControls)) {
      _wake();
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      _seekBy(key == LogicalKeyboardKey.arrowLeft ? -10 : 10);
      _wake();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown || isOk(key)) {
      if (k is KeyDownEvent) _showControls();
      return KeyEventResult.handled;
    }
    return null;
  }

  KeyEventResult _key(FocusNode _, KeyEvent k) {
    if (isTv) {
      final r = _tvKey(k);
      if (r != null) return r;
    }
    if (k is! KeyDownEvent && k is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = k.logicalKey;
    if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.keyK) {
      unawaited(_toggle());
    } else if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyJ) {
      _seekBy(-10);
    } else if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.keyL) {
      _seekBy(10);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _volumeBy(5);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      _volumeBy(-5);
    } else if (key == LogicalKeyboardKey.keyM) {
      unawaited(_e.player.setVolume(_e.player.state.volume > 0 ? 0 : 100));
    } else if (key == LogicalKeyboardKey.keyF) {
      unawaited(_toggleFull());
    } else if (key == LogicalKeyboardKey.escape) {
      if (_sheet != null || _panel.value != null) {
        setState(() => _sheet = null);
        _panel.value = null;
      } else if (_full && !_wasFull) {
        unawaited(_toggleFull());
      } else {
        _close();
      }
    } else {
      return KeyEventResult.ignored;
    }
    _wake();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _space.stop();
    if (isTv) HardwareKeyboard.instance.removeHandler(_remote);
    playerOnTop = false;
    Future.microtask(widget.store.caughtUp);
    _hide?.cancel();
    _ask?.cancel(); _lights?.stop();
    _subs.forEach(_end);
    _e.failed.removeListener(_redraw);
    _e.status.removeListener(_redraw);
    _panel.removeListener(_redraw);
    _focus.dispose();
    _playNode.dispose();
    _panel.dispose();
    _parts.dispose();
    _toastEnd?.cancel();
    _thumbs0?.dispose();
    // Kept once the page is gone: a pref tells every screen, which must not
    // happen while the tree is closing (it froze the app, 2026-11-09).
    if (widget.store.keepVolume) {
      final (store, volume) = (widget.store, _e.player.state.volume);
      Future.microtask(() => store.setPref(volumePref, '$volume'));
    }
    if (hasWindow && _full && !_wasFull) unawaited(windowManager.setFullScreen(false));
    if (!(widget.keepEngine?.call() ?? false)) unawaited(_e.dispose());
    super.dispose();
  }

  static String _clock(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  Widget _btn(IconData icon, String tip, VoidCallback onTap, {bool on = false}) => Tooltip(
    message: tip,
    // A clear ring on the key the remote is on.
    child: IconButton(onPressed: onTap, focusColor: Colors.white30, icon: Icon(icon, color: on ? gold : Colors.white, size: 26)),
  );

  @override
  Widget build(BuildContext context) {
    final st = _e.player.state;
    final v = _video;
    final title = v == null ? widget.item.name : '${widget.item.name}  ·  S${v.season} E${v.episode}${v.title.isEmpty ? '' : '  ${v.title}'}';
    final line = _stream.name.split('\n').where((x) => x.trim().isNotEmpty).join('  ');
    final loading = st.buffering || _e.status.value == 'Opening';
    // Sources and Episodes take the right side; the controls step back for them.
    final side = _panel.value == 'sources' || _panel.value == 'episodes';
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _key,
      child: MouseRegion(
        cursor: _shown ? SystemMouseCursors.basic : SystemMouseCursors.none,
        onHover: (_) => _wake(),
        child: Material(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                onTap: () => unawaited(_toggle()),
                onDoubleTap: _toggleFull,
                child: _e.player.view(key: ValueKey(_fit), fit: _fits[_fit]!, subtitles: subtitleLook(widget.store)),
              ),
              if (!_begun && !_e.failed.value) LoadingBackdrop(item: widget.item, label: v == null ? 'Buffering…' : 'Buffering S${v.season} E${v.episode}…'),
              if (_begun && _playing && loading && !_e.failed.value) Center(child: SizedBox(width: 56, height: 56, child: CircularProgressIndicator(color: gold, strokeWidth: 3))),
              if (_e.failed.value)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('This stream did not play.', style: ts(22, w: FontWeight.w700)),
                      const SizedBox(height: 14),
                      FilledButton(style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: Colors.white), onPressed: () => _panel.value = 'sources', child: const Text('Try another source')),
                    ],
                  ),
                ),
              // Episodes, Sources, skipping, the next episode and the rest.
              PlayOverlay(
                engine: _e,
                store: widget.store,
                item: widget.item,
                kind: widget.kind,
                stream: widget.stream,
                video: widget.video,
                titleOf: widget.titleOf,
                onTmdb: widget.onTmdb,
                panel: _panel,
                pills: false,
                addonSubs: widget.subs == null,
                findNext: widget.findNext,
                partsOut: _parts,
                pauseExtra: widget.pauseExtra,
                pauseSide: widget.pauseSide,
                nextByAddon: widget.nextByAddon,
                onNow: (s, v) => setState(() {
                  widget.subs?.now(s, v);
                  _stream = s;
                  _video = v;
                  _tracksSet = false;
                }),
              ),
              IgnorePointer(
                ignoring: !_shown || side,
                child: AnimatedOpacity(
                  opacity: _shown && !side ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const Positioned(left: 0, right: 0, top: 0, height: 140, child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xAA000000), Color(0x00000000)]))))),
                      const Positioned(left: 0, right: 0, bottom: 0, height: 260, child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xDD000000), Color(0x00000000)]))))),
                      // Back closes the film; only live TV goes on in the small window.
                      // Clear of the side menu's edge, so the pointer is not over the menu when the page comes back.
                      Positioned(top: 34, left: 110, child: _btn(Icons.arrow_back_rounded, 'Back', _close)),
                      Positioned(
                        top: 18,
                        right: 18,
                        child: Row(
                          children: [
                            _btn(Icons.close_rounded, 'Close', _close),
                          ],
                        ),
                      ),
                      if (_begun || _e.failed.value)
                        Positioned(
                          left: 26,
                          right: 26,
                          bottom: 18,
                          child: StreamBuilder<Duration>(
                            stream: _e.player.stream.position,
                            builder: (_, _) => _foot(title, line, _dragTo ?? _e.player.state.position, _e.player.state.duration),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // On a TV the remote goes straight into a sheet as it opens. The
              // sheets place themselves (Positioned), so they sit in a Stack of
              // their own inside the scope: wrapped bare, they drew a white
              // screen (the owner's Google TV, 2026-11-11).
              if (_begun) Positioned.fill(child: AddonPlayerClock(left: () => _e.player.state.duration - _e.player.state.position)),
              if (_sheet != null) Positioned.fill(child: FocusScope(autofocus: isTv, child: Stack(fit: StackFit.expand, children: [_sheetView()]))),
              if (_toast case final t?)
                Positioned(
                  top: 26,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Material(
                      color: const Color(0xEE1F2025),
                      shape: const StadiumBorder(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.download_done_rounded, color: gold, size: 20), const SizedBox(width: 10), Text(t, style: ts(15, w: FontWeight.w600))]),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _foot(String title, String line, Duration pos, Duration dur) {
    final st = _e.player.state;
    final series = _video != null && widget.item.videos.length > 1;
    final total = dur.inMilliseconds <= 0 ? 1.0 : dur.inMilliseconds.toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(26, w: FontWeight.w700)),
        if (line.isNotEmpty) Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, c: Ink0.dim)),
        const SizedBox(height: 10),
        // The part playing now on the left, the time on the right, as Nuvio.
        PartLine(parts: _parts, pos: pos, time: '${_clock(pos)} / ${_clock(dur)}'),
        const SizedBox(height: 4),
        // On a TV, Left and Right on the picture skip instead: a slider in the
        // way would trap the remote.
        ExcludeFocus(
          excluding: isTv,
          child: ScrubHover(
          thumbs: _thumbs,
          total: total,
          clock: _clock,
          child: Stack(
          alignment: Alignment.center,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 5,
                activeTrackColor: gold,
                inactiveTrackColor: Colors.white24,
                thumbColor: gold,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              ),
              child: Slider(
                value: pos.inMilliseconds.clamp(0, total).toDouble(),
                max: total,
                onChangeStart: (x) => setState(() => _dragTo = Duration(milliseconds: x.round())),
                onChanged: (x) => setState(() => _dragTo = Duration(milliseconds: x.round())),
                onChangeEnd: (x) {
                  unawaited(_e.player.seek(Duration(milliseconds: x.round())));
                  setState(() => _dragTo = null);
                  _wake();
                },
              ),
            ),
            Positioned.fill(child: PartMarks(parts: _parts, total: total)),
          ],
        ),
        ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Material(
              color: gold,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                focusNode: _playNode,
                focusColor: Colors.white54,
                onTap: _toggle,
                child: SizedBox(width: 52, height: 52, child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 32)),
              ),
            ),
            const SizedBox(width: 12),
            // The owner's order (2026-11-10): play, previous, next, then
            // subtitles, audio, episodes and sources; the rest under More.
            if (series) ...[
              _btn(Icons.skip_previous_rounded, 'Previous episode', () => _panel.value = 'prev'),
              _btn(Icons.skip_next_rounded, 'Next episode', () => _panel.value = 'next'),
            ],
            _btn(Icons.closed_caption_rounded, 'Subtitles', () => setState(() => _sheet = 'subs')),
            _btn(Icons.graphic_eq_rounded, 'Audio', () => setState(() => _sheet = 'audio')),
            // the same order on the TV, the phone and here (the owner, 2026-12-03): sources, the episodes, then "…" holding the picture's size, the speed, download and details, for films too
            _btn(Icons.cloud_outlined, 'Sources', () => _panel.value = 'sources'),
            if (series) _btn(Icons.filter_none_rounded, 'Episodes', () => _panel.value = 'episodes'),
            if (!series && liveKind(_kind)) ...[_btn(Icons.refresh_rounded, 'Reload, when it froze', () => _e.current == null ? null : unawaited(playAddon(_e, _e.current!, fresh: true))), _btn(Icons.grid_view_rounded, 'Multi', () => openAddonMulti(context, MultiStart(widget.item.name, _stream.url, _kind, _video?.id ?? widget.item.id)))],
            PopupMenuButton<String>(
              tooltip: 'More',
              color: const Color(0xF0141416),
              surfaceTintColor: Colors.transparent,
              position: PopupMenuPosition.over,
              offset: const Offset(0, -200),
              icon: Icon(Icons.more_horiz_rounded, color: _fit != 'Fit' || _speed != 1 ? gold : Colors.white, size: 26),
              onSelected: (k) {
                if (k == 'download') {
                  final said = widget.onDownload!();
                  if (said.isNotEmpty) _say(said);
                  return;
                }
                setState(() => _sheet = k);
              },
              itemBuilder: (_) => [
                for (final (k, icon, name, on) in [
                  if (widget.onDownload != null) ('download', Icons.download_rounded, 'Download', false),
                  ('fit', Icons.aspect_ratio_rounded, 'Picture size', _fit != 'Fit'),
                  ('speed', Icons.speed_rounded, 'Speed', _speed != 1),
                  ('info', Icons.info_outline_rounded, 'Details', false),
                  ('settings', Icons.settings_rounded, 'Player settings', false), // all of them, at the right (the owner, 2026-12-23)
                ])
                  PopupMenuItem(
                    value: k,
                    child: Row(children: [Icon(icon, size: 20, color: on ? gold : Colors.white), const SizedBox(width: 12), Text(name, style: ts(15, w: FontWeight.w600))]),
                  ),
              ],
            ),
            const Spacer(),
            _btn(Icons.flag_outlined, 'Didn\'t work', () => didntWork(context)),
            _btn(st.volume <= 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, 'Sound', () => _e.player.setVolume(st.volume > 0 ? 0 : 100)),
            // The TV's own remote sets the volume; no slider to trap it.
            if (!isTv) SizedBox(
              width: 160,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(trackHeight: 4, overlayShape: SliderComponentShape.noOverlay, thumbColor: Colors.white, activeTrackColor: gold, inactiveTrackColor: Colors.white24),
                child: Slider(value: st.volume.clamp(0, 100).toDouble(), max: 100, onChanged: (x) => _e.player.setVolume(x)),
              ),
            ),
            const SizedBox(width: 6),
            if (widget.onPopOut case final pip? when !isTv) _btn(Icons.picture_in_picture_alt_rounded, 'Picture in picture', pip),
            if (hasWindow) _btn(_full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, _full ? 'Leave full screen' : 'Full screen', _toggleFull),
          ],
        ),
      ],
    );
  }

  void _shut() => setState(() => _sheet = null);

  // A word at the top for a few seconds, such as where a download goes.
  String? _toast;
  Timer? _toastEnd;
  void _say(String text) {
    _toastEnd?.cancel();
    setState(() => _toast = text);
    _toastEnd = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  final _parts = ValueNotifier<List<SkipPart>>(const []);

  // Pictures over the bar while it hovers: a film's own stream, a second
  // quiet player. Remade when the source or episode changes.
  ScrubThumbs? _thumbs0;
  ScrubThumbs? get _thumbs {
    final url = _stream.url;
    if (url.isEmpty || url.startsWith('file:') || !url.startsWith('http')) return null;
    if (_thumbs0?.url != url) {
      _thumbs0?.dispose();
      _thumbs0 = ScrubThumbs(url);
    }
    return _thumbs0;
  }

  Widget _sheetView() {
    final t = _e.player.state.tracks;
    final now = _e.player.state.track;
    if (_sheet == 'subs') {
      return SubtitleSheet(engine: _e, store: widget.store, itemId: widget.item.id, delay: _subDelay, onDelay: _setDelay, onSynced: (v) => setState(() => _subDelay = v), onClose: _shut, picker: widget.subs?.picker(onOff: _shut));
    }
    return switch (_sheet) {
      'fit' => PlayerListSheet(title: 'Picture Size', onClose: _shut, rows: [
          for (final f in _fits.keys)
            SheetRow(f, on: _fit == f, onTap: () => setState(() {
                  _fit = f;
                  _sheet = null;
                })),
        ]),
      'speed' => PlayerListSheet(title: 'Playback Speed', onClose: _shut, rows: [for (final x in _speeds) SheetRow(x == 1 ? 'Normal' : '${x}x', on: _speed == x, onTap: () => _setSpeed(x))]),
      'audio' => PlayerListSheet(title: 'Audio Tracks', onClose: _shut, rows: [
          for (final AudioTrack x in t.audio.where((x) => x.id != 'no' && x.id != 'auto'))
            SheetRow(x.title ?? languageName(x.language), note: languageName(x.language), on: now.audio.id == x.id, onTap: () {
              _e.player.setAudioTrack(x);
              widget.store.setPref('audio.addon:${widget.item.id}', trackKey(x.id, x.title, x.language));
              _shut();
            }),
        ]),
      'settings' => AddonPlayerSettings(onClose: _shut),
      _ => addonDetailsSheet(_stream, _shut),
    };
  }
}
