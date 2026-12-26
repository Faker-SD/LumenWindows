import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/data/player_prefs.dart';
import '../../core/engine.dart';
import '../../core/knobs.dart';
import '../../core/popout_open.dart';
import '../../core/popout_wire.dart';
import '../../ui/look.dart';
import '../../ui/subtitle_look.dart' show subtitleLookOf;
import 'watch_player_controls.dart' show WatchStall;
import 'watch_player_deck.dart';
import 'watch_popout_keys.dart';
import 'watch_popout_os.dart';

// Vesper started as the Movies & Shows pop-out window (ADR 0017). It is its
// own small window, over every app, so the person can watch while doing
// anything. It opens no database and no profile, and runs nothing in the
// background: it plays what the main Vesper sends it over stdin, and reports
// the place back over stdout. When the main Vesper goes, stdin ends, and so
// does this.

const _startSize = Size(480, 270);
const _gameSize = Size(720, 405);
const _leastSize = Size(240, 135);
const _margin = 24.0;
const _reportEvery = 10;

/// The pop-out window's whole life. Returns only if the main Vesper sent nothing.
Future<void> runPopOutWindow() async {
  MediaKit.ensureInitialized();
  await windowManager.ensureInitialized();
  final inbox = _Inbox(PopParent());
  final first = await inbox.firstOpen;
  if (first == null) exit(0);
  // Decoding as the main Vesper decodes, set before the first player is made.
  videoHwdec = first.hwdec;
  videoOutput = first.output;
  videoSimple = first.simple;
  final place = first.place;
  await windowManager.setPreventClose(true);
  await windowManager.waitUntilReadyToShow(
    WindowOptions(
      size: place != null ? Size(place[2], place[3]) : first.game ? _gameSize : _startSize,
      minimumSize: _leastSize,
      title: 'Lumen',
      titleBarStyle: TitleBarStyle.hidden,
      backgroundColor: Colors.black,
      alwaysOnTop: !first.game,
    ),
    () async {
      await windowManager.setAspectRatio(16 / 9);
      if (place != null) {
        await windowManager.setPosition(Offset(place[0], place[1]));
        // that screen isn't there any more: back to this one
        if (await offEveryScreen()) await windowManager.setAlignment(first.game ? Alignment.center : Alignment.bottomRight);
      } else if (first.game) {
        // a game: in the middle, to be dragged to the other screen
        await windowManager.setAlignment(Alignment.center);
      } else {
        // The bottom right of the screen the person is on, a little in from the edges.
        await windowManager.setAlignment(Alignment.bottomRight);
        final b = await windowManager.getBounds();
        await windowManager.setPosition(b.topLeft - const Offset(_margin, _margin));
      }
      // Shown without taking the keyboard from the main window, then taken off
      // the taskbar, which works only once the window is up.
      await showPopWindowQuietly(first.main);
      if (!first.game) await windowManager.setSkipTaskbar(true);
    },
  );
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Lumen',
      // The main window's progress color, so the timeline matches it.
      theme: buildTheme(first.tint == null ? accentFrom(null) : Color(first.tint!)),
      home: _PopWindow(inbox: inbox, first: first),
    ),
  );
}

/// Every message from the main Vesper, held until the window is ready for it.
class _Inbox {
  _Inbox(this.link) {
    link.messages.listen(
      (m) {
        final o = m.type == PopTo.open ? PopOpen.fromMsg(m) : null;
        if (!_first.isCompleted) {
          if (o != null) _first.complete(o);
          return;
        }
        final to = _to;
        to == null ? _held.add(m) : to(m);
      },
      onDone: _gone,
      onError: (_) => _gone(),
    );
  }

  final PopLink link;
  final _first = Completer<PopOpen?>();
  final _held = <PopMsg>[];
  void Function(PopMsg)? _to;

  /// Null if the main Vesper ended before sending anything.
  Future<PopOpen?> get firstOpen => _first.future;

  void deliver(void Function(PopMsg) to) {
    _to = to;
    for (final m in _held) {
      to(m);
    }
    _held.clear();
  }

  // The main Vesper has gone, so this goes too, at once.
  void _gone() {
    if (!_first.isCompleted) _first.complete(null);
    exit(0);
  }
}

/// The Playback page's mpv options, as the main Vesper worked them out.
class _SentPrefs extends PlayerPrefs {
  const _SentPrefs(this.props);
  final Map<String, String> props;
  @override
  Map<String, String> engineProps({required bool live}) => props;
}

class _PopWindow extends StatefulWidget {
  const _PopWindow({required this.inbox, required this.first});
  final _Inbox inbox;
  final PopOpen first;
  @override
  State<_PopWindow> createState() => _PopWindowState();
}

class _PopWindowState extends State<_PopWindow> with WindowListener {
  late final EngineDeck _d = EngineDeck.bare(_SentPrefs(widget.first.props), BufferSize.named(widget.first.buffer));
  late PopOpen _now = widget.first;
  late double _unmuted = widget.first.unmuted;
  final _redraw = ValueNotifier(0);
  bool _hover = false;
  bool _wasPlaying = false;
  bool _wasEnded = false;
  bool _wasFailed = false;
  bool _tracksDone = false;
  bool _going = false;
  int _played = 0;
  String? _note;
  Timer? _beat, _noteOff, _placeWait;
  DateTime? _clickAt;

  PopLink get _link => widget.inbox.link;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _d.addListener(_onDeck);
    HardwareKeyboard.instance.addHandler(_key);
    _beat = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    unawaited(_open(widget.first));
    widget.inbox.deliver(_onMessage);
  }

  @override
  void dispose() {
    for (final t in [_beat, _noteOff, _placeWait]) {
      t?.cancel();
    }
    windowManager.removeListener(this);
    HardwareKeyboard.instance.removeHandler(_key);
    _d.removeListener(_onDeck);
    _d.dispose();
    _redraw.dispose();
    super.dispose();
  }

  void _onMessage(PopMsg m) {
    switch (m.type) {
      case PopTo.open:
        final o = PopOpen.fromMsg(m);
        if (o != null) unawaited(_open(o));
      case PopTo.mute:
        if (_d.volume > 0) {
          _unmuted = _d.volume;
          unawaited(_d.setVolume(0));
          _say('Sound off while live TV plays');
        }
      case PopTo.close:
        unawaited(_end(PopFrom.closed));
    }
  }

  Future<void> _open(PopOpen o) async {
    setState(() {
      _now = o;
      _tracksDone = false;
      _played = 0;
      _wasEnded = false;
      _wasFailed = false;
    });
    _redraw.value++;
    if (o.volume > 0) _unmuted = o.volume;
    await _d.setVolume(o.volume);
    await _d.openLink(o.url, o.headers, o.title, from: o.from);
    await _d.setSpeed(o.speed);
    await _d.setSubtitleDelay(o.subDelay);
    await _d.setAudioDelay(o.audioDelay);
    if (o.night) await _d.setNight(true);
  }

  void _onDeck() {
    if (!mounted || _going) return;
    if (_d.started && !_tracksDone) _tracks();
    if (_wasPlaying && !_d.playing && _d.started && !_d.ended) _report(PopFrom.at);
    _wasPlaying = _d.playing;
    if (_d.ended && !_wasEnded) _report(PopFrom.ended);
    _wasEnded = _d.ended;
    if (_d.failed && !_wasFailed) _link.send(const PopMsg(PopFrom.failed));
    _wasFailed = _d.failed;
    setState(() {});
  }

  // The tracks the full player had, found again by language and name.
  void _tracks() {
    _tracksDone = true;
    final o = _now;
    final a = _match(_d.audio, o.audio);
    if (a != null && a != _d.audioId) unawaited(_d.setAudio(a));
    final sub = o.addonSub;
    if (sub != null) {
      unawaited(_d.addSubtitle(sub.key, sub.url, language: sub.lang));
    } else if (o.subtitlesOff) {
      unawaited(_d.setSubtitle(null));
    } else {
      final s = _match(_d.subtitles, o.subtitle);
      if (s != null && s != _d.subtitleId) unawaited(_d.setSubtitle(s));
    }
  }

  static String? _match(List<WTrack> tracks, PopTrack? want) {
    if (want == null) return null;
    return tracks.where((t) => t.label == want.label && t.lang == want.lang).firstOrNull?.id ?? tracks.where((t) => want.lang != null && t.lang == want.lang).firstOrNull?.id;
  }

  void _tick() {
    if (_going || !_d.playing) return;
    if (++_played % _reportEvery == 0) _report(PopFrom.at);
  }

  PopMsg _place(String type) {
    final t = _d.time.value;
    final m = popPlace(type, at: t.position, length: t.duration, playing: _d.playing, volume: _d.volume);
    return PopMsg(m.type, {...m.data, 'unmuted': _unmuted});
  }

  void _report(String type) => _link.send(_place(type));

  void _touch() => _link.send(const PopMsg(PopFrom.touched));

  void _say(String text) {
    _noteOff?.cancel();
    setState(() => _note = text);
    _noteOff = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _note = null);
    });
  }

  void _toggle() {
    _touch();
    unawaited(_d.togglePlay());
  }

  void _seekBy(Duration by) {
    _touch();
    unawaited(_d.seekBy(by));
  }

  void _seek(Duration to) {
    _touch();
    unawaited(_d.seek(to));
  }

  void _volume(double v) {
    _touch();
    unawaited(_d.setVolume(v.clamp(0, 100)));
  }

  void _mute() {
    if (_d.volume > 0) {
      _unmuted = _d.volume;
      _volume(0);
    } else {
      _volume(_unmuted > 0 ? _unmuted : 100);
    }
  }

  /// Tells the main Vesper where playback got to, and closes.
  Future<void> _end(String type) async {
    if (_going) return;
    _going = true;
    _link.send(_place(type));
    unawaited(_d.setVolume(0).catchError((_) {}));
    await stdout.flush().catchError((_) {});
    exit(0);
  }

  /// A game's window: the screen it is on, filled, or back to a window.
  Future<void> _fill() async {
    final full = await windowManager.isFullScreen();
    await windowManager.setFullScreen(!full);
  }

  void _expand() {
    if (_now.game) return unawaited(_fill());
    // Windows lets only the window in front bring another forward, so this
    // one passes that on to the main Vesper before it goes.
    letOthersForward();
    unawaited(_end(PopFrom.expand));
  }

  bool _key(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted) return false;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.keyK) {
      _toggle();
    } else if (k == LogicalKeyboardKey.keyM) {
      _mute();
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _seekBy(const Duration(seconds: -10));
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _seekBy(const Duration(seconds: 10));
    } else if (k == LogicalKeyboardKey.keyF && _now.game) {
      unawaited(_fill());
    } else if (k == LogicalKeyboardKey.escape) {
      // a game's filled screen goes back to a window first
      if (_now.game) {
        unawaited(windowManager.isFullScreen().then((full) => full ? windowManager.setFullScreen(false) : _end(PopFrom.closed)));
      } else {
        unawaited(_end(PopFrom.closed));
      }
    } else {
      return false;
    }
    return true;
  }

  // Two clicks on the picture go back to the full player, as in the small
  // window inside Vesper. Counted by hand, so the keys answer at once.
  void _click() {
    final now = DateTime.now();
    final last = _clickAt;
    _clickAt = now;
    if (last == null || now.difference(last) > kDoubleTapTimeout) return;
    _clickAt = null;
    _expand();
  }

  // The window's place is kept by the main Vesper, once the moving stops.
  void _placeChanged() {
    _placeWait?.cancel();
    _placeWait = Timer(const Duration(milliseconds: 400), () async {
      // a game filling its screen isn't a place to open the next one at
      if (await windowManager.isFullScreen()) return;
      final b = await windowManager.getBounds();
      _link.send(PopMsg(PopFrom.place, {'x': b.left, 'y': b.top, 'w': b.width, 'h': b.height}));
    });
  }

  @override
  void onWindowMoved() => _placeChanged();
  @override
  void onWindowResized() => _placeChanged();
  @override
  void onWindowClose() => unawaited(_end(PopFrom.closed));

  @override
  Widget build(BuildContext context) {
    final o = _now;
    final art = o.art;
    final look = subtitleLookOf(o.subStyle);
    final fit = switch (o.shape) {
      'fill' => BoxFit.fill,
      'crop' => BoxFit.cover,
      _ => BoxFit.contain,
    };
    // Material gives the words their style, as a page would.
    return Material(
      color: Colors.black,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onPanStart: (_) => unawaited(windowManager.startDragging()),
          onTap: _click,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _d.view(look, fit: fit),
              // Until the stream starts: the title's picture, or a dark frame.
              if (!_d.started && art != null)
                IgnorePointer(
                  child: Image.network(art, fit: BoxFit.cover, color: Colors.black45, colorBlendMode: BlendMode.darken, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                ),
              Center(
                child: IgnorePointer(child: WatchStall(on: !_d.started || (_d.buffering && _d.playing), size: 34)),
              ),
              if (_note != null)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 34,
                  child: IgnorePointer(
                    child: Center(
                      child: Glass0(
                        radius: 12,
                        blur: 12,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Text(_note!, style: ts(12.5, c: Ink0.text)),
                        ),
                      ),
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
                      Positioned.fill(
                        child: WatchOutKeys(
                          deck: _d,
                          also: _redraw,
                          title: () => [_now.title, ?_now.line].join(' · '),
                          onMute: _mute,
                          onToggle: _toggle,
                          onSeekBy: _seekBy,
                          onSeek: _seek,
                          onVolume: _volume,
                          expand: _expand,
                          close: () => unawaited(_end(PopFrom.closed)),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanStart: (_) => unawaited(windowManager.startResizing(ResizeEdge.bottomRight)),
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
    );
  }
}
