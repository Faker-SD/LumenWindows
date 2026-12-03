part of 'watch_player.dart';

// Pop out: the film or episode carries on in Vesper's small floating window,
// the same one the live player uses (screens/popout.dart), while the person
// browses. The playback itself moves over, so nothing reopens: the deck, its
// tracks and the More panel's settings go to the window, and come back to a
// full player on Expand. The window floats over every Vesper screen, inside
// Vesper's own window, so it does not stay over other apps (ADR 0016).

const _outSaveEvery = 10;

// Set by Expand for the full player it opens, which knows it by its args.
_WatchPopOut? _comingBack;

_WatchPopOut? _claimBack(WatchPlayArgs a) {
  final c = _comingBack;
  if (c == null || !identical(c.backArgs, a)) return null;
  _comingBack = null;
  return c;
}

extension _PopOutKeys on _WatchPlayerState {
  /// On a PC, once the picture is up, and never over a failed stream.
  bool get _canPopOut => canPopOut && _d.started && !_d.failed && !_failCard && !_leaving;

  void _popOut({bool inside = false}) {
    if (!_canPopOut) return;
    // On a Windows PC, its own window over every app (watch_player_window.dart).
    if (popOutAsWindow && !inside) return unawaited(_popOutWindow());
    _save();
    final out =
        _WatchPopOut(
            _s,
            GoRouter.of(context),
            WatchPlayArgs(meta: _a.meta, videoId: _a.videoId, stream: _stream, label: _a.label, episodeTitle: _a.episodeTitle, streams: _a.streams),
            _d,
            _tracks,
            _tune,
          )
          ..meta = _meta
          ..next = _next
          ..nextStreams = _nextStreams
          ..nextDone = _nextDone
          ..nextOff = _nextOff
          ..autoUsed = _autoUsed
          ..at = _at
          ..unmuted = _unmuted
          ..touched = _touched
          ..tried.addAll(_tried);
    _out = out;
    out.start();
    popOut.host(out);
    // Closing the player leaves full screen, since this player hands on to no other.
    _leave();
  }

  /// Takes over from the pop-out's Expand, with the same playback. A player
  /// opened any other way replaces what the pop-out is playing.
  bool _fromPopOut() {
    final b = _back;
    if (b == null) {
      // After this frame: the pop-out redraws as it closes. The pop-out window
      // closes too, keeping its place.
      Future.microtask(() async {
        await popOut.close();
        await watchWindow.close();
      });
      return false;
    }
    _tried.addAll(b.tried);
    _autoUsed = b.autoUsed;
    _meta = b.meta;
    _next = b.next;
    _nextStreams = b.nextStreams;
    _nextDone = b.nextDone;
    if (b.nextDone) _nextLoad = Future<void>.value();
    _nextOff = b.nextOff;
    _unmuted = b.unmuted;
    _touched = b.touched;
    _wasPlaying = _d.playing;
    _wasEnded = _d.ended;
    return true;
  }

  /// Closing: the playback goes on in the pop-out, or ends here.
  void _letGo() {
    _tracks.removeListener(_redraw);
    _tune.removeListener(_redraw);
    _d.removeListener(_onDeck);
    _d.time.removeListener(_onTime);
    if (_out != null) return;
    _d.stuck = null;
    _tracks.dispose();
    _tune.dispose();
    _d.dispose();
  }
}

/// A Movies & Shows title playing in the pop-out. It keeps the place every 10
/// seconds and on pause, tries the next stream once if this one fails, and at
/// the end of an episode plays the next one on the same source, as the full
/// player's Up next does. With no stream on that source, or after three
/// episodes with nothing pressed, it stops there and keeps the place: the small
/// window has no room to ask Still watching?
class _WatchPopOut extends ChangeNotifier implements PopOutGuest {
  _WatchPopOut(this.s, this.router, this.args, this.deck, this.tracks, this.tune);
  final Store s;
  final GoRouter router;
  WatchPlayArgs args;
  final WatchDeck deck;
  WatchTracks tracks;
  final WatchTune tune;
  Meta? meta;
  MetaVideo? next;
  List<WatchStream>? nextStreams;
  bool nextDone = false;
  bool nextOff = false;
  bool autoUsed = false;
  final tried = <WatchStream>[];
  Duration at = Duration.zero;
  double unmuted = 100;
  bool touched = false;

  /// The args Expand opened the full player with.
  WatchPlayArgs? backArgs;

  Timer? _beat;
  int _played = 0;
  bool _wasPlaying = false;
  bool _wasEnded = false;
  bool _moving = false;
  bool _gone = false;

  bool get _series => args.meta.type != 'movie' && args.videoId != args.meta.id;

  void start() {
    _wasPlaying = deck.playing;
    _wasEnded = deck.ended;
    deck.addListener(_onDeck);
    deck.time.addListener(_onTime);
    deck.stuck = () async => _another();
    _beat = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    if (_series && meta == null) unawaited(_loadMeta());
  }

  void _stop() {
    _beat?.cancel();
    deck.removeListener(_onDeck);
    deck.time.removeListener(_onTime);
    deck.stuck = null;
  }

  Future<void> _loadMeta() async {
    final m = await s.loadMeta(args.meta.type, args.meta.id);
    if (_gone || m == null) return;
    meta = m;
    next = nextVideo(m.videos, args.videoId);
  }

  void _onTime() {
    final p = deck.time.value.position;
    if (deck.started && p > Duration.zero) at = p;
  }

  void _onDeck() {
    if (_gone) return;
    if (_wasPlaying && !deck.playing && deck.started) _save();
    _wasPlaying = deck.playing;
    tracks.onDeck();
    // After the deck has told everyone: closing disposes it.
    if (deck.failed && !_moving) Future.microtask(_failed);
    if (deck.ended && !_wasEnded) Future.microtask(_ended);
    _wasEnded = deck.ended;
  }

  void _tick() {
    if (!_gone && deck.playing && ++_played % _outSaveEvery == 0) _save();
  }

  void _save() {
    final t = deck.time.value;
    if (t.duration <= Duration.zero) return;
    final pos = at > Duration.zero ? at : t.position;
    s.saveWatchProgress(meta: args.meta, videoId: args.videoId, posMs: keptAt(pos, t.duration, chapter: chapterAt(deck.chapters, pos)?.title), lenMs: t.duration.inMilliseconds, pick: StreamPick.of(args.stream), label: args.label);
  }

  /// Once, as the full player does: the next stream in the list, from the same place.
  Future<bool> _another() async {
    if (autoUsed || _gone) return false;
    final n = nextRanked(args.streams, [args.stream, ...tried]);
    if (n == null) return false;
    autoUsed = true;
    tried.add(args.stream);
    args = WatchPlayArgs(meta: args.meta, videoId: args.videoId, stream: n, label: args.label, episodeTitle: args.episodeTitle, streams: args.streams);
    _moving = true;
    tracks.open(n);
    await deck.open(n, args.meta.name, from: at);
    _moving = false;
    return true;
  }

  Future<void> _failed() async {
    if (await _another()) return;
    await _finish();
  }

  // Stops, keeping the place, if this is still what the pop-out holds.
  Future<void> _finish() async {
    if (identical(popOut.guest, this)) await popOut.close();
  }

  Future<void> _ended() async {
    _save();
    final n = next;
    if (n == null || nextOff) return _finish();
    if (!touched) watchQuietEpisodes++;
    if (watchQuietEpisodes >= stillWatchingAfter) return _finish();
    _moving = true;
    final list = await _streamsFor(n);
    if (_gone) return;
    final pick = pickNext(args.stream, list);
    if (pick == null) {
      _moving = false;
      return _finish();
    }
    final m = meta ?? args.meta;
    tracks.dispose();
    tracks = WatchTracks(s, deck, type: m.type, videoId: n.id, showId: m.id, anime: animatedShow(m));
    args = WatchPlayArgs(meta: m, videoId: n.id, stream: pick.$1, label: episodeCode(n), episodeTitle: n.title.isEmpty ? null : n.title, streams: list);
    next = meta == null ? null : nextVideo(meta!.videos, n.id);
    nextStreams = null;
    nextDone = false;
    tried.clear();
    autoUsed = false;
    at = Duration.zero;
    touched = false;
    _played = 0;
    tracks.open(pick.$1);
    notifyListeners();
    await deck.open(pick.$1, m.name);
    _moving = false;
  }

  Future<List<WatchStream>> _streamsFor(MetaVideo n) async {
    if (nextDone && nextStreams != null) return nextStreams!;
    var list = const <WatchStream>[];
    try {
      await s.loadStreams(args.meta.type, n.id, (groups) => list = rankStreams([for (final g in groups) ...g.streams]));
    } catch (_) {}
    return list;
  }

  // A press on the window counts as someone watching, as one in the full player does.
  void _touch() {
    touched = true;
    watchQuietEpisodes = 0;
  }

  void _toggle() {
    _touch();
    unawaited(deck.togglePlay());
  }

  void _seekBy(Duration d) {
    _touch();
    unawaited(deck.seekBy(d));
  }

  void _seek(Duration to) {
    _touch();
    unawaited(deck.seek(to));
  }

  void _volume(double v) {
    _touch();
    unawaited(deck.setVolume(v.clamp(0, 100)));
  }

  void _mute() {
    if (deck.volume > 0) {
      unmuted = deck.volume;
      _volume(0);
    } else {
      _volume(unmuted);
    }
  }

  @override
  void expand() {
    if (!identical(popOut.guest, this)) return;
    popOut.letGo();
    _stop();
    final a = WatchPlayArgs(meta: meta ?? args.meta, videoId: args.videoId, stream: args.stream, label: args.label, episodeTitle: args.episodeTitle, streams: args.streams, from: at);
    backArgs = a;
    _comingBack = this;
    unawaited(router.push('/watch/play', extra: a));
  }

  @override
  Future<void> close() async {
    if (_gone) return;
    _save();
    _stop();
    _gone = true;
    if (s.keepVolume) s.db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [volumePref, '${deck.volume}']);
    tracks.dispose();
    tune.dispose();
    deck.dispose();
    // Continue watching reads the new place, once the pop-out has gone.
    Future.microtask(s.changed);
  }

  @override
  Widget picture() => ColoredBox(
    color: Colors.black,
    child: Stack(
      fit: StackFit.expand,
      children: [
        LiveSubtitles(
          adjust: tune.look,
          anime: isAnime(meta ?? args.meta),
          view: (look) => deck.view(look, fit: tune.shape.box),
        ),
        Center(
          child: IgnorePointer(
            child: ListenableBuilder(
              listenable: deck,
              builder: (_, _) => WatchStall(on: !deck.started || (deck.buffering && deck.playing), size: 34),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget controls({required VoidCallback expand, required VoidCallback close}) => _OutControls(out: this, expand: expand, close: close);
}

/// The pop-out's keys, shared with the pop-out's own window (watch_popout_keys.dart).
class _OutControls extends StatelessWidget {
  const _OutControls({required this.out, required this.expand, required this.close});
  final _WatchPopOut out;
  final VoidCallback expand;
  final VoidCallback close;

  @override
  Widget build(BuildContext context) => WatchOutKeys(
    deck: out.deck,
    also: out,
    title: () => [out.args.meta.name, ?out.args.label].join(' · '),
    onMute: out._mute,
    onToggle: out._toggle,
    onSeekBy: out._seekBy,
    onSeek: out._seek,
    onVolume: out._volume,
    expand: expand,
    close: close,
  );
}
