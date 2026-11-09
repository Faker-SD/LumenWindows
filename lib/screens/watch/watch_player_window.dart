part of 'watch_player.dart';

// Pop out, on Windows: the film or episode moves to its own small window, a
// second Vesper that floats over every app (watch_popout_window.dart, ADR
// 0017). Unlike the small window inside Vesper (watch_player_popout.dart), the
// playback cannot be handed over: the window opens the stream again, at the
// same place, and this side keeps everything else. It saves Continue watching
// from what the window reports, picks the next episode, tries another stream
// once if one fails, and opens the full player again on Back to full player.

/// Tests choose which pop-out to use. Null leaves it to the device.
bool? popOutWindowChoice;

/// The one place that decides: the pop-out's own window on a Windows PC, the
/// small window inside Vesper everywhere else, and no pop-out on a TV.
bool get popOutAsWindow => popOutWindowChoice ?? (Platform.isWindows && canPopOut);

/// Starts the pop-out window. Tests put a stand-in here, since the real one is a second Vesper.
Future<PopLink> Function() startPopOutWindow = PopChild.start;

/// Where the pop-out window was last, as "x,y,width,height".
const popWindowPlacePref = 'popout.window';

/// The Movies & Shows pop-out window, for the whole app: one at a time.
final watchWindow = WatchWindow._();

// Set by Back to full player for the full player it opens, which knows it by its args.
(WatchPlayArgs, _WindowOut)? _windowBack;

extension _WindowKeys on _WatchPlayerState {
  /// Starts the window first, so the full player stays if it cannot. The
  /// stream reopens there at the same place, a second or two later.
  Future<void> _popOutWindow() async {
    if (!_canPopOut || watchWindow._starting) return;
    _save();
    final sub = _d.subtitleId;
    final addon = sub == null ? null : _tracks.addon.where((a) => a.key == sub).firstOrNull;
    final own = sub == null ? null : _d.subtitles.where((t) => t.id == sub).firstOrNull;
    final audio = _d.audioTrack;
    final out = _WindowOut(_s, GoRouter.of(context), WatchPlayArgs(meta: _a.meta, videoId: _a.videoId, stream: _stream, label: _a.label, episodeTitle: _a.episodeTitle, streams: _a.streams))
      ..meta = _meta
      ..next = _next
      ..nextStreams = _nextStreams
      ..nextDone = _nextDone
      ..nextOff = _nextOff
      ..autoUsed = _autoUsed
      ..at = _at
      ..length = _d.time.value.duration
      ..volume = _d.volume
      ..unmuted = _unmuted
      ..touched = _touched
      ..speed = _tune.speed
      ..shape = _tune.shape
      ..subDelay = _tune.subDelay
      ..audioDelay = _tune.audioDelay
      ..night = _tune.night
      ..audio = audio == null ? null : PopTrack(lang: audio.lang, label: audio.label)
      ..subtitlesOff = sub == null
      ..subtitle = own == null ? null : PopTrack(lang: own.lang, label: own.label)
      ..addonSub = addon == null ? null : PopAddonSub(key: addon.key, url: addon.url, lang: addon.lang)
      ..tried.addAll(_tried);
    if (!await watchWindow._show(out)) {
      // No window: the small one inside Vesper takes it instead.
      if (mounted && !_leaving) _popOut(inside: true);
      return;
    }
    if (mounted && !_leaving) _leave();
  }

  /// Back from the window's Back to full player: its speed, shape and delays.
  void _fromWindow() {
    final b = _windowBack;
    if (b == null || !identical(b.$1, widget.args)) return;
    _windowBack = null;
    final o = b.$2;
    if (o.speed != 1) _tune.setSpeed(o.speed);
    if (o.shape != WShape.fit) _tune.setShape(o.shape);
    if (o.subDelay != Duration.zero) unawaited(_d.setSubtitleDelay(_tune.subDelay = o.subDelay));
    if (o.audioDelay != _tune.audioDelay) unawaited(_d.setAudioDelay(_tune.audioDelay = o.audioDelay));
    if (o.night) _tune.toggleNight();
    _touched = o.touched;
  }
}

/// What the window is playing, and everything this side keeps about it.
class _WindowOut {
  _WindowOut(this.s, this.router, this.args);
  final Store s;
  final GoRouter router;
  WatchPlayArgs args;
  Meta? meta;
  MetaVideo? next;
  List<WatchStream>? nextStreams;
  bool nextDone = false;
  bool nextOff = false;
  bool autoUsed = false;
  final tried = <WatchStream>[];
  Duration at = Duration.zero;
  Duration length = Duration.zero;
  double volume = 100;
  double unmuted = 100;
  bool touched = false;
  double speed = 1;
  WShape shape = WShape.fit;
  Duration subDelay = Duration.zero;
  Duration audioDelay = Duration.zero;
  bool night = false;
  PopTrack? audio;
  PopTrack? subtitle;
  bool subtitlesOff = false;
  PopAddonSub? addonSub;

  /// The main window's handle, so the pop-out window can hand the keyboard back.
  int? mainWindow;

  bool get series => args.meta.type != 'movie' && args.videoId != args.meta.id;

  PopMsg openMsg() {
    final place = s.pref(popWindowPlacePref)?.split(',').map(double.tryParse).toList();
    final m = args.meta;
    return PopOpen(
      url: args.stream.url ?? '',
      headers: args.stream.headers,
      title: m.name,
      line: args.label,
      from: at,
      art: m.background ?? m.poster,
      audio: audio,
      subtitle: subtitle,
      subtitlesOff: subtitlesOff,
      addonSub: addonSub,
      subStyle: s.subtitleStyle.forTitle(anime: isAnime(meta ?? m)),
      volume: volume,
      unmuted: unmuted,
      speed: speed,
      shape: shape.name,
      subDelay: subDelay,
      audioDelay: audioDelay,
      night: night,
      props: s.playerPrefs.engineProps(live: false),
      hwdec: videoHwdec,
      output: videoOutput,
      simple: videoSimple,
      buffer: s.pref('player.buffer') ?? BufferSize.standard.name,
      place: place != null && place.length == 4 && !place.contains(null) ? place.cast<double>() : null,
      main: mainWindow,
      tint: (s.watchLook.accent == WAccent.white ? accentFrom(s.pref('accent')) : s.watchLook.accent.color).toARGB32(),
    ).toMsg();
  }

  /// Where playback got to, from a message. A place of nothing, such as after
  /// a failure, keeps the last one.
  void heard(PopMsg m) {
    final ms = m.integer('ms') ?? 0;
    final len = m.integer('len') ?? 0;
    if (ms > 0) at = Duration(milliseconds: ms);
    if (len > 0) length = Duration(milliseconds: len);
    final v = m.number('vol');
    if (v != null) volume = v;
    final u = m.number('unmuted');
    if (u != null && u > 0) unmuted = u;
    if (volume > 0) unmuted = volume;
  }

  void save() {
    if (length <= Duration.zero || at <= Duration.zero) return;
    s.saveWatchProgress(meta: args.meta, videoId: args.videoId, posMs: keptAt(at, length), lenMs: length.inMilliseconds, pick: StreamPick.of(args.stream), label: args.label);
  }

  Future<void> loadMeta() async {
    if (!series || meta != null) return;
    Meta? m;
    try {
      m = await s.loadMeta(args.meta.type, args.meta.id);
    } catch (_) {}
    if (m == null) return;
    meta = m;
    next = nextVideo(m.videos, args.videoId);
  }

  /// Once, as the full player does: the next stream in the list, from the same place.
  bool another() {
    if (autoUsed) return false;
    final n = nextRanked(args.streams, [args.stream, ...tried]);
    if (n == null) return false;
    autoUsed = true;
    tried.add(args.stream);
    args = WatchPlayArgs(meta: args.meta, videoId: args.videoId, stream: n, label: args.label, episodeTitle: args.episodeTitle, streams: args.streams);
    return true;
  }

  /// The next episode on the same source, as the full player's Up next picks
  /// it. Null stops there, keeping the place: no next episode, a film, no
  /// stream on that source, or three episodes with nothing pressed.
  Future<bool> moveOn() async {
    final n = next;
    if (n == null || nextOff) return false;
    if (!touched) watchQuietEpisodes++;
    if (watchQuietEpisodes >= stillWatchingAfter) return false;
    final list = await _streamsFor(n);
    final pick = pickNext(args.stream, list);
    if (pick == null) return false;
    final m = meta ?? args.meta;
    args = WatchPlayArgs(meta: m, videoId: n.id, stream: pick.$1, label: episodeCode(n), episodeTitle: n.title.isEmpty ? null : n.title, streams: list);
    next = meta == null ? null : nextVideo(meta!.videos, n.id);
    nextStreams = null;
    nextDone = false;
    tried.clear();
    autoUsed = false;
    at = Duration.zero;
    length = Duration.zero;
    touched = false;
    // An addon's subtitle file belongs to one episode. The next one takes its
    // own track in the same language, when it has one.
    final sub = addonSub;
    if (sub != null) {
      addonSub = null;
      subtitle = PopTrack(lang: sub.lang);
    }
    return true;
  }

  Future<List<WatchStream>> _streamsFor(MetaVideo n) async {
    if (nextDone && nextStreams != null) return nextStreams!;
    var list = const <WatchStream>[];
    try {
      await s.loadStreams(args.meta.type, n.id, (groups) => list = rankStreams([for (final g in groups) ...g.streams]));
    } catch (_) {}
    return list;
  }

  /// Back to the full player at the window's place, with its volume and settings.
  void expand() {
    final a = WatchPlayArgs(meta: meta ?? args.meta, videoId: args.videoId, stream: args.stream, label: args.label, episodeTitle: args.episodeTitle, streams: args.streams, from: at);
    _handVolume = volume;
    _windowBack = (a, this);
    unawaited(router.push('/watch/play', extra: a));
    unawaited(_toFront());
  }

  void closed() {
    save();
    // Silent only because live TV played is not a volume to keep.
    if (s.keepVolume) s.db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [volumePref, '${volume > 0 ? volume : unmuted}']);
    // Continue watching reads the new place.
    Future.microtask(s.changed);
  }
}

Future<void> _toFront() async {
  if (!hasWindow) return;
  try {
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowManager.show();
    await windowManager.focus();
  } catch (_) {}
}

/// One run of the window: its pipe, and what it plays.
class _Run {
  _Run(this.link, this.out);
  final PopLink link;
  _WindowOut out;
  StreamSubscription<PopMsg>? sub;
  bool closing = false;
  final ended = Completer<void>();
}

/// Holds the pop-out window: starts it, tells it what to play, and acts on
/// what it says. Only the open message carries the link, and the log gets
/// message types alone.
class WatchWindow {
  WatchWindow._() {
    soundStarts.addListener(_heardSound);
  }

  _Run? _run;
  bool _starting = false;
  int? _main;

  Future<int?> _mainWindow() async {
    if (!hasWindow) return null;
    try {
      return await windowManager.getId();
    } catch (_) {
      return null;
    }
  }

  /// A title is playing in the window.
  bool get active => _run != null || _starting;

  Future<bool> _show(_WindowOut out) async {
    final now = _run;
    if (now != null && !now.closing) {
      // The same window plays the new title.
      out.mainWindow = _main;
      now.out.save();
      now.out = out;
      _send(now, out.openMsg());
      return true;
    }
    _starting = true;
    popOut.windowed = true;
    final PopLink link;
    try {
      out.mainWindow = _main ??= await _mainWindow();
      link = await startPopOutWindow();
    } catch (_) {
      vlog.info('popout', 'The pop-out window would not start');
      _starting = false;
      popOut.windowed = _run != null;
      return false;
    } finally {
      _starting = false;
    }
    final run = _run = _Run(link, out);
    run.sub = link.messages.listen((m) => unawaited(_heard(run, m)), onDone: () => _gone(run), onError: (_) => _gone(run));
    _send(run, out.openMsg());
    unawaited(out.loadMeta());
    return true;
  }

  void _send(_Run run, PopMsg m) {
    vlog.info('popout', 'Sent ${m.type}');
    run.link.send(m);
  }

  Future<void> _heard(_Run run, PopMsg m) async {
    final o = run.out;
    if (m.type != PopFrom.at) vlog.info('popout', 'Heard ${m.type}');
    switch (m.type) {
      case PopFrom.at:
        o.heard(m);
        o.save();
      case PopFrom.touched:
        o.touched = true;
        watchQuietEpisodes = 0;
      case PopFrom.place:
        final v = [
          for (final k in const ['x', 'y', 'w', 'h']) m.number(k),
        ];
        // Quietly: nothing on screen shows it, so nothing needs to redraw.
        if (!v.contains(null)) o.s.db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [popWindowPlacePref, v.map((x) => x!.toStringAsFixed(0)).join(',')]);
      case PopFrom.ended:
        o.heard(m);
        o.save();
        if (run.closing) return;
        await o.loadMeta();
        if (!identical(run.out, o) || run.closing) return;
        if (await o.moveOn() && identical(run.out, o) && !run.closing) return _send(run, o.openMsg());
        _close(run);
      case PopFrom.failed:
        if (!run.closing && o.another()) return _send(run, o.openMsg());
        _close(run);
      case PopFrom.expand:
        o.heard(m);
        o.save();
        _forget(run);
        o.expand();
      case PopFrom.closed:
        o.heard(m);
        _forget(run);
        o.closed();
    }
  }

  void _close(_Run run) {
    if (run.closing) return;
    run.closing = true;
    _send(run, const PopMsg(PopTo.close));
  }

  void _forget(_Run run) {
    if (identical(_run, run)) {
      _run = null;
      popOut.windowed = false;
    }
    if (!run.ended.isCompleted) run.ended.complete();
  }

  // The window ended without saying so. The last place it reported is kept.
  void _gone(_Run run) {
    final was = identical(_run, run);
    _forget(run);
    unawaited(run.sub?.cancel());
    if (was) Future.microtask(run.out.s.changed);
  }

  // Live TV or Multi started making sound here, so the window goes quiet.
  void _heardSound() {
    final run = _run;
    if (run != null && !run.closing) _send(run, const PopMsg(PopTo.mute));
  }

  /// Stops the window, keeping its place. Waits a moment for it to say where
  /// it got to, then stops it outright.
  Future<void> close() async {
    final run = _run;
    if (run == null) return;
    _close(run);
    await run.ended.future.timeout(
      const Duration(milliseconds: 1500),
      onTimeout: () {
        run.link.kill();
        _forget(run);
      },
    );
  }
}
