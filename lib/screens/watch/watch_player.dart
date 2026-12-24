import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/addons/skip_learn.dart';
import '../../core/addons/skip_times.dart';
import '../../core/addons/streams.dart';
import '../../core/addons/watch_filler.dart' show isAnime;
import '../../core/addons/stremio.dart';
import '../../core/addons/watch_next.dart';
import '../../core/addons/watch_playing.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/addons/watch_streams.dart';
import '../../core/brain/addon_events.dart';
import '../../core/data/key_data.dart';
import '../../core/data/addon_data.dart' show AddonData;
import '../../core/data/cast_data.dart';
import '../../core/data/player_prefs.dart';
import '../../core/data/skip_data.dart';
import '../../core/data/subtitle_data.dart';
import '../../core/data/watch_look_data.dart' show WAccent, WatchLookData;
import '../../core/data/watch_progress_data.dart';
import '../../core/data/play_extras_data.dart' show PlayExtras;
import '../../core/downloads/downloader.dart' show canDownload;
import '../../core/engine_types.dart' show BufferSize;
import '../../core/knobs.dart';
import '../../core/log.dart';
import '../../core/playback.dart' show soundStarts;
import '../../core/popout_open.dart';
import '../../core/popout_wire.dart';
import '../../core/sources/failure.dart';
import '../../core/store.dart';
import '../../ui/controls.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import '../../core/sync/film_hold.dart';
import '../player_guide.dart' show span;
import '../player_panels.dart' show NotePill;
import '../player_remote.dart';
import '../popout.dart' show PopOutGuest, canPopOut, popOut;
import '../game_addon_events.dart' show addonGamePlaying;
import 'watch_play_args.dart';
import 'watch_cast.dart';
import 'watch_download_keys.dart' show startDownload;
import 'watch_player_cards.dart';
import 'watch_player_controls.dart';
import 'watch_player_deck.dart';
import 'watch_player_more.dart';
import 'watch_player_panels.dart';
import 'watch_go.dart' show watchPickPath, watchPlayPath;
import 'watch_loading.dart';
import 'watch_player_tracks.dart';
import 'watch_player_settings.dart';
import 'watch_popout_keys.dart';

import '../space_key.dart';

part 'watch_player_episodes.dart';
part 'watch_player_game.dart';
part 'watch_player_popout.dart';
part 'watch_player_skip.dart';
part 'watch_player_view.dart';
part 'watch_player_window.dart';

/// Makes the player's playback. Tests put a stand-in here, since the real one needs libmpv.
WatchDeck Function(Store s) makeWatchDeck = EngineDeck.new;

const _saveEverySeconds = 10;

// Double click goes full screen, so a single click waits this long to pause.
const _clickWait = Duration(milliseconds: 220);
const _pauseAfter = Duration(seconds: 5);

// Up next replaces one player with the next, which must not drop full screen
// in between, nor mark the player as closed while the next is on top.
int _players = 0;
bool _handFull = false;
// The volume handed to the next episode, so a binge keeps the level that was set.
double? _handVolume;

/// Episodes played to their end in a row with no key or mouse press. At
/// [PlayExtras.stillWatchingAfter], the player asks before starting the next.
int watchQuietEpisodes = 0;

/// The Movies & Shows player. It opens straight at [WatchPlayArgs.from], keeps
/// the place every 10 seconds, and finds the next episode's stream early.
class WatchPlayer extends StatefulWidget {
  const WatchPlayer({super.key, required this.args});
  final WatchPlayArgs args;
  @override
  State<WatchPlayer> createState() => _WatchPlayerState();
}

class _WatchPlayerState extends State<WatchPlayer> {
  late final Store _s = context.storeOnce;

  /// How long the controls stay up after the last move: the player setting
  /// once it is changed, else a little longer than Live on a PC. Null keeps
  /// them up.
  late final Duration? _hideAfter = _s.playerPrefs.hideAfterS == null && !isTv
      ? Duration(milliseconds: (watchHideDefaultS * 1000).round())
      : _s.playerPrefs.hideAfter;
  // Back from the pop-out, with its playback; or the pop-out this player went to.
  late final _back = _claimBack(widget.args);
  _WatchPopOut? _out;
  late final WatchDeck _d = _back?.deck ?? makeWatchDeck(_s);
  late WatchStream _stream = widget.args.stream;

  // Online streams, for the Sources list when the player opened with none,
  // as a downloaded file does: the file stays first, the addons' below it.
  List<WatchStream> _online = const [];
  List<WatchStream> get _sources => [
    ...(_a.streams.isNotEmpty ? _a.streams : [_a.stream, ..._online.where((s) => s.url != _a.stream.url)]),
    ..._more,
  ];
  // a game's other addon events' streams (watch_player_game.dart)
  List<WatchStream> _more = const [];
  bool _widening = false;
  final _tried = <WatchStream>[];
  bool _autoUsed = false;
  bool _failing = false;
  bool _failCard = false;
  bool _chrome = !isTv;
  WPanel _panel = WPanel.none;
  bool _full = false;
  Timer? _hide;
  Timer? _beat;
  Timer? _noteOff;
  Timer? _click;
  DateTime? _clickAt;
  String? _note;
  double _unmuted = 100;
  int _played = 0;
  late Duration _at = widget.args.from ?? Duration.zero;
  bool _wasPlaying = false;
  bool _wasEnded = false;
  Meta? _meta;
  MetaVideo? _next;
  MetaVideo? _prev;
  Future<void>? _nextLoad;
  List<WatchStream>? _nextStreams;
  bool _nextDone = false;
  bool _card = false;
  bool _nextOff = false;
  bool _leaving = false;
  // Each Up next start gets a number. Cancel, Back or a newer start moves it on,
  // so a start still waiting for streams knows it is no longer wanted.
  int _nextTry = 0;
  // Set once this player hands over to the next episode, which keeps full screen.
  bool _handedOn = false;
  late final WatchTracks _tracks = _back?.tracks ?? WatchTracks(_s, _d, type: _a.meta.type, videoId: _a.videoId, showId: _a.meta.id, anime: animatedShow(_a.meta));
  late final WatchTune _tune = _back?.tune ?? WatchTune(_s, _d);
  SkipSpot? _skip;
  SkipSpot? _skipUsed;
  final _skips = _SkipState();
  // A key or mouse press during this episode. Still watching? is asked only after quiet ones.
  bool _touched = false;
  bool _asking = false;
  bool _pauseScreen = false;
  // Who is in it, for the pause screen. Empty until TMDB answers, or for good.
  List<CastMember> _cast = const [];
  Timer? _pauseWait;
  final _focus = FocusNode(debugLabel: 'watch player');
  final _playKey = FocusNode(debugLabel: 'watch play');
  final _panelScope = FocusScopeNode(debugLabel: 'watch panel');
  final _cardScope = FocusScopeNode(debugLabel: 'watch card');

  WatchPlayArgs get _a => widget.args;

  // A film's one video has the film's own id.
  bool get _series => _a.meta.type != 'movie' && _a.videoId != _a.meta.id;

  late final _space = SpaceKey(_toggle, _focus);

  @override
  void initState() {
    filmPlaying = true;
    super.initState();
    if (!isTv) _space.start();
    _players++;
    playerOnTop = true;
    _full = _handFull;
    _handFull = false;
    if (!_full) unawaited(_readFull());
    if (!_fromPopOut()) {
      // The next episode keeps this one's volume; a fresh start takes the remembered one.
      unawaited(_d.setVolume(_handVolume ?? _s.openingVolume));
      // Opened before listening: nothing has played yet to hear about.
      _tracks.open(_stream);
      unawaited(_d.open(_stream, _a.meta.name, from: _a.from));
      if (_a.streams.isEmpty) unawaited(_findSources());
    }
    _handVolume = null;
    _fromWindow();
    _d.addListener(_onDeck);
    _tracks.addListener(_redraw);
    _tune.addListener(_redraw);
    HardwareKeyboard.instance.addHandler(_anyKey);
    _d.time.addListener(_onTime);
    _d.stuck = () async => _autoNext();
    if (_series) unawaited(_loadMeta());
    _loadSkips();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCast());
    _beat = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    if (!isTv) _poke();
  }

  Future<void> _readFull() async {
    if (!hasWindow) return;
    try {
      final v = await windowManager.isFullScreen();
      if (mounted) _full = _restore = v;
    } catch (_) {}
  }

  /// How the window was when the player opened, and so how it's left (Lumen in full screen stays so).
  bool _restore = false;

  Future<void> _loadMeta() async {
    final given = _a.meta;
    final m = given is Meta && given.videos.isNotEmpty ? given : await _s.loadMeta(given.type, given.id);
    if (!mounted || m == null) return;
    setState(() {
      _meta = m;
      _next = nextVideo(m.videos, _a.videoId);
      _prev = previousVideo(m.videos, _a.videoId);
    });
  }

  // Asked behind the picture once the first frame is up, so it is ready by the first pause.
  void _loadCast() {
    if (!mounted || (!_series && !_film)) return;
    unawaited(
      _s.watchCast(film: _film, videoId: _a.videoId).then((c) {
        if (mounted && c.isNotEmpty) setState(() => _cast = c);
      }),
    );
  }

  void _onTime() {
    final p = _d.time.value.position;
    if (_d.started && p > Duration.zero) _at = p;
    // its length comes with the time, not always with the deck's change (3.48 missed a 2-minute trailer)
    if (mounted) _checkClip();
  }

  void _onDeck() {
    if (!mounted) return;
    if (_wasPlaying && !_d.playing && _d.started) _save();
    if (_wasPlaying != _d.playing) _playingChanged();
    _wasPlaying = _d.playing;
    _tracks.onDeck();
    if (_d.failed && !_failCard && !_failing) {
      _failing = true;
      _onFailed().whenComplete(() => _failing = false);
    }
    _checkClip();
    if (_d.ended && !_wasEnded) _onEnded();
    _wasEnded = _d.ended;
    setState(() {});
  }

  Future<void> _onFailed() async {
    if (await _autoNext() || !mounted) return;
    setState(() => _failCard = true);
    _grabCard();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  // For the parts of this state in other files, which cannot call setState.
  void _update(VoidCallback f) => setState(f);

  // Any key at all, before the player's own keys see it.
  bool _anyKey(KeyEvent e) {
    if (e is KeyDownEvent && mounted) _input();
    return false;
  }

  void _input() {
    _touched = true;
    watchQuietEpisodes = 0;
    _wake();
  }

  void _wake() {
    if (_pauseScreen) {
      setState(() => _pauseScreen = false);
      if (!isTv) _poke();
    }
    _armPause();
  }

  // Paused with nothing pressed for a while, the picture gives way to the pause screen.
  void _armPause() {
    _pauseWait?.cancel();
    if (_d.playing || !_d.started || _d.ended) return;
    _pauseWait = Timer(_pauseAfter, () {
      if (!mounted || _d.playing || _d.ended || _panel != WPanel.none || _failCard || _asking || _card) return;
      _hide?.cancel();
      setState(() {
        _pauseScreen = true;
        _chrome = false;
      });
      if (isTv) _focus.requestFocus();
    });
  }

  Future<void> _findSources() async {
    final prefs = StreamPrefs.read(_s.watchPref);
    await _s.loadStreams(_a.meta.type, _a.videoId, (groups) {
      if (!mounted) return;
      setState(() => _online = rankStreams(prefs: prefs, [for (final g in groups) for (final s in g.streams) if (s.playable) s]));
    }).catchError((Object _) {});
  }

  /// Once per player: the next stream in the list takes over from a failed one.
  Future<bool> _autoNext() async {
    if (_autoUsed || !mounted) return false;
    final n = nextRanked(_sources, [_stream, ..._tried]);
    if (n == null) return false;
    _autoUsed = true;
    _say(watchTryingNext);
    await _switch(n);
    return true;
  }

  /// Plays [s] from where this one was.
  Future<void> _switch(WatchStream s) async {
    _tried.add(_stream);
    setState(() {
      _stream = s;
      _failCard = false;
    });
    _dropCard();
    _tracks.open(s);
    await _d.open(s, _a.meta.name, from: _at);
  }

  void _tick() {
    if (!mounted) return;
    if (_d.playing && ++_played % _saveEverySeconds == 0) _save();
    _upNext();
    _checkSkip();
    _settleJumps();
    if (_chrome || _card || _skip != null) setState(() {});
  }

  void _save() {
    final t = _d.time.value;
    if (t.duration <= Duration.zero) return;
    final pos = _at > Duration.zero ? _at : t.position;
    _s.saveWatchProgress(meta: _a.meta, videoId: _a.videoId, posMs: keptAt(pos, t.duration, chapter: chapterAt(_d.chapters, pos)?.title), lenMs: t.duration.inMilliseconds, pick: StreamPick.of(_stream), label: _a.label);
  }

  void _poke() {
    if (!_chrome) setState(() => _chrome = true);
    _hide?.cancel();
    final after = _hideAfter;
    if (after == null) return;
    _hide = Timer(after, () {
      // Paused, or with a panel open, the controls stay.
      if (!mounted || _panel != WPanel.none || !_d.playing) return;
      setState(() => _chrome = false);
      if (isTv) _focus.requestFocus();
    });
  }

  void _showControls() {
    _poke();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _playKey.requestFocus();
    });
  }

  void _hideControls() {
    _hide?.cancel();
    setState(() => _chrome = false);
    _focus.requestFocus();
  }

  // A card that needs an answer takes the remote until it is gone.
  void _grabCard() {
    if (!isTv) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) tvStartIn(_cardScope)?.requestFocus();
    });
  }

  void _dropCard() {
    if (isTv) _focus.requestFocus();
  }

  void _openPanel(WPanel p) {
    setState(() => _panel = _panel == p ? WPanel.none : p);
    if (_panel == WPanel.sources) _widenGame();
    if (_panel == WPanel.none) {
      if (isTv) return _failCard ? _grabCard() : _hideControls();
      _focus.requestFocus();
      return _poke();
    }
    _hide?.cancel();
    if (isTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _panelScope.focusedChild == null) tvStartIn(_panelScope)?.requestFocus();
      });
    }
  }

  void _closePanel() {
    if (_panel != WPanel.none) _openPanel(_panel);
  }

  void _say(String text) {
    _noteOff?.cancel();
    setState(() => _note = text);
    _noteOff = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _note = null);
    });
  }

  void _toggle() {
    unawaited(_d.togglePlay());
    if (!isTv || _chrome) _poke();
  }

  void _seekBy(Duration d) {
    final t = _d.time.value;
    _noteJump(t.position, t.position + d);
    unawaited(_d.seekBy(d));
    if (!isTv) return _poke();
    if (!_chrome) {
      final to = t.position + d;
      _say('${span(to < Duration.zero ? Duration.zero : (to > t.duration ? t.duration : to))} / ${span(t.duration)}');
    }
  }

  void _volume(double by) {
    final v = (_d.volume + by).clamp(0.0, 100.0);
    unawaited(_d.setVolume(v));
    _say('Volume ${v.round()}');
  }

  void _mute() {
    if (_d.volume > 0) {
      _unmuted = _d.volume;
      unawaited(_d.setVolume(0));
    } else {
      unawaited(_d.setVolume(_unmuted));
    }
  }

  Future<void> _fullscreen() async {
    if (!hasWindow) return;
    setState(() => _full = !_full);
    try {
      await windowManager.setFullScreen(_full);
    } catch (_) {}
  }

  @override
  void dispose() {
    filmPlaying = false;
    _space.stop();
    if (--_players == 0) playerOnTop = false;
    _save();
    _settleJumps(closing: true);
    // Muted on the way out is kept as the level before muting.
    if (_s.keepVolume) _s.db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [volumePref, '${_d.volume > 0 ? _d.volume : _unmuted}']);
    for (final t in [_hide, _beat, _noteOff, _click, _pauseWait]) {
      t?.cancel();
    }
    HardwareKeyboard.instance.removeHandler(_anyKey);
    _letGo();
    _focus.dispose();
    _playKey.dispose();
    _panelScope.dispose();
    _cardScope.dispose();
    if (_full != _restore && !_handedOn && hasWindow) unawaited(windowManager.setFullScreen(_restore).catchError((_) {}));
    // Continue watching reads the new place. Listeners cannot rebuild during teardown.
    Future.microtask(_s.changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _view(context);
}
