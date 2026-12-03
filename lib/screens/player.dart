import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart' show SubtitleTrack, Tracks;
import 'package:window_manager/window_manager.dart';

import '../core/data/capture_data.dart';
import '../core/data/channel_data.dart';
import '../core/data/key_data.dart';
import '../core/data/play_data.dart';
import '../core/data/player_prefs.dart';
import '../core/data/watch_data.dart';
import '../core/db.dart';
import '../core/engine.dart';
import '../core/knobs.dart';
import '../core/recorder.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/controls.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'player_clip.dart';
import 'player_dock.dart';
import 'player_guide.dart';
import 'player_languages.dart';
import 'player_panels.dart';
import 'player_remote.dart';
import 'popout.dart';
import 'space_key.dart';

/// A past programme, played from its start.
class CatchUp {
  const CatchUp(this.channel, this.start, this.end, this.title);
  final String channel;
  final int start;
  final int end;
  final String title;
}

class PlayArgs {
  const PlayArgs({this.channel, this.movie, this.episode, this.clip, this.instant = false, this.popped, this.catchup, this.within, this.warm});

  /// A preview of [channel], already playing, carried on without a new connection.
  final Engine? warm;

  /// The list this was opened from, which channel up and down keep to.
  final ChannelView? within;
  final String? channel;
  final CatchUp? catchup;
  final String? movie;
  final Row0? episode;

  /// A finished recording, by its capture id.
  final int? clip;

  /// Opened by Vesper at launch rather than by the user, so a channel that will
  /// not start goes quietly back to Home.
  final bool instant;

  /// A stream coming back from the pop-out, already playing.
  final PoppedOut? popped;
}

/// Completes when the player closes. A preview hands over [warm], its stream of
/// [id], so the picture carries on; one that does not lets its connection go first.
Future<void> playChannel(BuildContext c, String id, {ChannelView? within, Engine? warm}) => c.push<void>(
  '/play',
  extra: PlayArgs(channel: id, within: within, warm: warm),
);
Future<void> playFromStart(BuildContext c, CatchUp p) => c.push<void>('/play', extra: PlayArgs(catchup: p));
void playMovie(BuildContext c, String id) => c.push('/play', extra: PlayArgs(movie: id));
void playEpisode(BuildContext c, Row0 e) => c.push('/play', extra: PlayArgs(episode: e));
void playClip(BuildContext c, int id) => c.push('/play', extra: PlayArgs(clip: id));

enum _Panel { none, guide, more }

const popOutPref = 'player.popout';

/// Seconds before the end that the next-episode card appears. It counts down
/// to the end of the episode, so the credits are not cut short.
const _nextLead = 20;

const _digitWait = Duration(milliseconds: 1300);
const _maxDigits = 6;

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.args});
  final PlayArgs args;
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  /// The volume the last player closed at, this run: what full screen from a preview opens at.
  static double? _heard;

  late final Engine _e = widget.args.popped?.engine ?? widget.args.warm ?? Engine();
  bool _handed = false;
  final _focus = FocusNode();
  late final Store _s = context.storeOnce;
  late final StreamSubscription<Tracks> _tracks;
  Timer? _hide;
  Timer? _beat;
  Timer? _noteOff;
  Timer? _warm;
  int _ticks = 0;
  late bool _instant = widget.args.instant;
  bool _chrome = !isTv;
  late bool _full = takeWholeScreen();

  /// How the window was when the player opened (made whole for it: windowed), and so how it's left.
  bool _restore = false;
  bool _stats = false;
  _Panel _panel = _Panel.none;
  int? _captureId;
  StreamGrab? _grab;
  String? _channel;
  String? _home;
  String? _previous;
  Row0? _info;
  Row0? _episode;
  Row0? _next;
  bool _nextOff = false;
  int? _nextLeft;
  Playable? _now;
  String? _note;
  Diagnosis? _why;
  String _picture = 'Fit';
  double _zoom = 1;
  bool _applied = false;
  final _tried = <String>{};

  // The Playback page, read when the player opens.
  late final PlayerPrefs _p = _s.playerPrefs;
  final _freezes = FreezeWatch();
  Row0? _offer;
  String? _readout;
  bool _versionSaved = false;

  // On a remote: the channel being zapped to, the number being typed, and where
  // focus goes when the controls or a card come up.
  final _playKey = FocusNode(debugLabel: 'player play');
  final _panelScope = FocusScopeNode(debugLabel: 'player panel');
  final _cardScope = FocusScopeNode(debugLabel: 'player card');
  String? _zapTo;
  Timer? _zapWait;
  String _digits = '';
  Timer? _digitTimer;

  late final _space = SpaceKey(() => _e.togglePlay());

  @override
  void initState() {
    super.initState();
    if (!isTv) _space.start();
    playerOnTop = true;
    // not made whole for it: as the window is now is how it's left, and F starts from there
    if (!_full && hasWindow) {
      windowManager.isFullScreen().then((v) {
        if (mounted) _full = _restore = v;
      });
    }
    final back = widget.args.popped;
    _channel = back?.channel ?? widget.args.channel;
    _home = back?.home ?? widget.args.channel;
    _episode = back?.episode ?? widget.args.episode;
    _captureId = back?.captureId;
    _grab = back?.grab;
    _now = back?.now;
    if (_home != null) _tried.add(_home!);
    _e.fallback = _nextFeed;
    _e.prefs = _p;
    _e.stalls.addListener(_stalled);
    _picture = pictures.containsKey(_p.picture) ? _p.picture : 'Fit';
    _zoom = _p.zoom;
    // A stream back from the pop-out keeps the volume it has; a preview's was the preview's.
    // Full screen from a preview takes the volume last listened at, not all the way up (the owner, 2026-12-02).
    if (back == null && (_s.keepVolume || widget.args.warm != null)) _e.player.setVolume(_s.keepVolume ? double.tryParse(_s.pref(volumePref) ?? '') ?? 100 : ((_heard ?? 0) > 0 ? _heard! : 100));
    if (widget.args.warm != null) unawaited(_e.promote());
    _e.failed.addListener(_failed);
    _e.setBuffer(BufferSize.named(_s.pref('player.buffer')));
    _tracks = _e.player.stream.tracks.listen((t) {
      if (_home != null && !_applied) _applied = applySavedTracks(_s, _e, _home!, t);
    });
    if (back == null) {
      _begin();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _readInfo();
        if (mounted && _home != null) _usePicture(_home!);
      });
    }
    if (!isTv) _poke();
    _beat = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  Future<void> _begin() async {
    final a = widget.args;
    // One stream at a time: a new one replaces whatever is popped out.
    await popOut.close();
    if (!mounted) return;
    final Playable? pl;
    if (a.channel != null) {
      _usePicture(_channel!);
      pl = a.warm?.current != null ? _s.watching(_channel!, a.warm!.current!) : await _s.playChannel(_channel!);
    } else if (a.catchup != null) {
      pl = await _s.playCatchup(a.catchup!.channel, a.catchup!.start, a.catchup!.end, a.catchup!.title);
    } else if (a.movie != null) {
      pl = await _s.playMovie(a.movie!);
    } else if (a.clip != null) {
      pl = await _s.clipPlayable(a.clip!);
    } else {
      pl = await _s.playEpisode(_episode!);
    }
    if (!mounted) return;
    if (pl == null) {
      if (_instant) return _toHome();
      return setState(() => _why = a.clip != null ? _clipGone : _s.cannotOpen(_channel));
    }
    if (_episode != null) _next = _s.nextEpisode(_episode!);
    await _start(pl);
  }

  static const _clipGone = Diagnosis('This recording cannot be opened', 'The file may have been moved or deleted.');

  /// Launch opened a channel that will not play, so Home takes over and says why.
  void _toHome() {
    final say = ScaffoldMessenger.maybeOf(context);
    _instant = false;
    context.pop();
    say?.showSnackBar(const SnackBar(content: Text('Your last channel did not open.'), width: 420));
  }

  Future<void> _start(Playable pl) async {
    setState(() {
      _now = pl;
      _why = null;
    });
    _readInfo();
    final at = pl.live || pl.itemId == null ? 0 : _s.resumePoint(pl.itemId!);
    if (at > 0) _say('Picking up at ${span(Duration(milliseconds: at))}');
    if (_channel != null) _warmNeighbours(_channel!);
    if (!identical(_e.current, pl)) await _e.play(pl, from: at > 0 ? Duration(milliseconds: at) : null);
  }

  /// Reads the channels either side ahead of time, so Up and Down skip that
  /// wait. It waits until the stream has had its turn, stops on a new tune, and
  /// stays off an account known to allow one stream, where any extra request
  /// can take the only slot.
  void _warmNeighbours(String id) {
    _warm?.cancel();
    _warm = Timer(const Duration(seconds: 2), () {
      final src = _s.item(id)?['source_id'] as int?;
      if (src == null || _s.multiLimit(src) == 1) return;
      for (final step in const [1, -1]) {
        final next = _s.neighbourChannel(id, step, within: _within);
        final url = next == null ? null : _s.item(next)?['url'] as String?;
        if (url != null) _e.warm(url);
      }
    });
  }

  void _usePicture(String id) {
    final p = _s.pictureFor(id);
    setState(() {
      _picture = p.shape;
      _zoom = p.zoom;
    });
  }

  void _keepPicture() {
    final id = _home;
    if (id != null) _s.savePicture(id, PictureChoice(_picture, _zoom));
  }

  void _readInfo() {
    final info = _channel == null ? null : _s.channel(_channel!);
    if (mounted) setState(() => _info = info);
  }

  void _tick() {
    _ticks++;
    final n = _now;
    if (n == null) return;
    if (_e.started) {
      _instant = false;
      _saveVersions();
    }
    if (_p.details && _chrome && _ticks % 2 == 0) _readDetails();
    if (n.live) {
      if (_ticks % 20 == 0) _readInfo();
      return;
    }
    if (_ticks % 15 == 0) {
      _remember();
      _s.changed();
    }
    _watchEnd();
  }

  void _saveVersions() {
    final v = Engine.versions;
    if (_versionSaved || v == null || v.isEmpty) return;
    _versionSaved = true;
    _s.db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', ['about.engine', v]);
  }

  Future<void> _readDetails() async {
    final st = await _e.stats();
    final text = [if (st.width != null) '${st.width} x ${st.height}', ?st.codec, ?st.audio, if (st.buffered != null) '${st.buffered!.toStringAsFixed(1)} s buffered'].join('  ·  ');
    if (mounted && text != _readout) setState(() => _readout = text);
  }

  void _watchEnd() {
    final st = _e.player.state;
    final len = st.duration.inSeconds;
    if (_next == null || len < 60) return;
    final rem = len - st.position.inSeconds;
    final step = nextStep(prefs: _p, leftS: rem, ended: st.completed, leadS: _nextLead, cancelled: _nextOff);
    if (step == NextStep.playNext) {
      _playNext();
      return;
    }
    final left = step == NextStep.showCard ? rem : null;
    if (left != _nextLeft) {
      final shown = _nextLeft != null;
      setState(() => _nextLeft = left);
      if (left != null && !shown) _grabCard();
    }
  }

  Future<void> _playNext() async {
    final ep = _next;
    if (ep == null) return;
    _remember();
    _s.changed();
    setState(() {
      _episode = ep;
      _next = _s.nextEpisode(ep);
      _nextOff = false;
      _nextLeft = null;
    });
    final pl = await _s.playEpisode(ep);
    if (pl != null && mounted) await _start(pl);
  }

  void _remember() {
    final n = _now;
    if (n == null || n.live || n.itemId == null) return;
    final st = _e.player.state;
    if (st.duration > Duration.zero) _s.noteProgress(n.itemId!, st.position.inMilliseconds, st.duration.inMilliseconds);
  }

  // A double tap detector would hold every single click back to see if a second
  // one follows, so two clicks are counted here.
  void _pictureTap(bool free) {
    final now = DateTime.now();
    final last = _pictureAt;
    _pictureAt = now;
    free ? _poke() : _openPanel(_panel);
    if (last != null && now.difference(last) < const Duration(milliseconds: 300)) {
      _pictureAt = null;
      _fullscreen();
    }
  }

  void _poke() {
    if (!_chrome) setState(() => _chrome = true);
    _hide?.cancel();
    final after = _p.hideAfter;
    if (after == null) return;
    _hide = Timer(after, () {
      // On a remote, a panel opened over the player, such as Other languages,
      // keeps the controls and their focus for when it closes.
      if (!mounted || (isTv && !(ModalRoute.of(context)?.isCurrent ?? true))) return;
      if (_panel == _Panel.none) setState(() => _chrome = false);
      if (isTv && _panel == _Panel.none && _why == null) _focus.requestFocus();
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
      if (!mounted) return;
      final hit = tvStartIn(_cardScope);
      if (hit != null) hit.requestFocus();
    });
  }

  void _dropCard() {
    if (isTv) _focus.requestFocus();
  }

  void _cancelNext() {
    setState(() {
      _nextOff = true;
      _nextLeft = null;
    });
    _dropCard();
  }

  /// Watching a game: the next of its feeds, in the game page's order, round at the ends (the owner,
  /// 2026-12-02: Up and Down go through the game's feeds); null when this channel isn't one of them.
  String? _gameNeighbour(String from, int step) {
    final w = watchingGame;
    if (w == null || w.feeds.length < 2) return null;
    final ids = [for (final f in w.feeds) f.id];
    final at = ids.indexOf(from);
    if (at < 0) return null;
    return ids[(at + step) % ids.length];
  }

  void _zapBy(int step) {
    final from = _zapTo ?? _channel;
    if (from == null) return;
    final next = _gameNeighbour(from, step) ?? _s.neighbourChannel(from, step, within: _within);
    if (next == null) return;
    _zapTo = next;
    final c = _s.channelRow(next);
    _say([?c?['number'], ?c?['label']].join('  '));
    _zapWait?.cancel();
    _zapWait = Timer(zapWait(_p, tv: isTv) ?? Duration.zero, () {
      final to = _zapTo;
      _zapTo = null;
      if (to != null && mounted) _tune(to);
    });
  }

  late ChannelView? _within = widget.args.within;

  // Round the lists that make sense from here: all, Starred, and where this began.
  void _nextWithin() {
    const stars = ChannelView(starred: true);
    final began = widget.args.within;
    final lists = <ChannelView?>[null, stars, if (began != null && !began.isAll && !began.starred) began];
    final at = lists.indexWhere(
      (v) => (v?.starred ?? false) == (_within?.starred ?? false) && v?.group == _within?.group && v?.myGroup == _within?.myGroup && (v?.recent ?? false) == (_within?.recent ?? false),
    );
    setState(() => _within = lists[(at + 1) % lists.length]);
    _say('Channel + and - stay in ${withinName(_within)}');
  }

  void _digit(int d) {
    _digitTimer?.cancel();
    setState(() => _digits = '$_digits$d');
    if (_digits.length >= _maxDigits) return _commitDigits();
    _digitTimer = Timer(_digitWait, _commitDigits);
  }

  void _commitDigits() {
    _digitTimer?.cancel();
    if (!mounted || _digits.isEmpty) return;
    final number = int.parse(_digits);
    setState(() => _digits = '');
    final hit = _s.channelJump(number, const ChannelView());
    if (hit == null) return _say('No channel $number');
    _tune(hit.id);
  }

  void _remote(RemoteAct act, int held) {
    switch (act) {
      case RemoteAct.channelUp:
        _zapBy(channelUpStep);
      case RemoteAct.channelDown:
        _zapBy(-channelUpStep);
      case RemoteAct.rewind:
        _seekRemote(-seekStep(held));
      case RemoteAct.forward:
        _seekRemote(seekStep(held));
      case RemoteAct.playPause:
        _e.togglePlay();
      case RemoteAct.play:
        if (!_e.player.state.playing) _e.togglePlay();
      case RemoteAct.pause:
        if (_e.player.state.playing) _e.togglePlay();
      case RemoteAct.stop:
        _leave();
      case RemoteAct.skipAhead:
        if (_channel != null) {
          _zapBy(channelUpStep);
        } else {
          _playNext();
        }
      case RemoteAct.skipBack:
        if (_channel != null) _zapBy(-channelUpStep);
      case RemoteAct.guide:
        if (_channel != null) _openPanel(_Panel.guide);
      case RemoteAct.more:
        _openPanel(_Panel.more);
      case RemoteAct.stats:
        setState(() => _stats = !_stats);
      case RemoteAct.lastChannel:
        if (_previous != null) _tune(_previous!);
      case RemoteAct.subtitles:
        _subtitles();
      case RemoteAct.audio:
        _nextAudio();
      case RemoteAct.record:
        _toggleCapture();
      case RemoteAct.shape:
        _nextShape();
    }
  }

  void _seekRemote(Duration d) {
    _e.seekBy(d);
    final s = d.inSeconds;
    _say(s < 0 ? 'Back ${-s} seconds' : 'Forward $s seconds');
  }

  // Back closes one thing at a time, and leaves when nothing is left open.
  void _tvBack() {
    if (_digits.isNotEmpty) {
      _digitTimer?.cancel();
      return setState(() => _digits = '');
    }
    if (_panel != _Panel.none) return _openPanel(_panel);
    if (_chrome) return _hideControls();
    if (_nextLeft != null) return _cancelNext();
    if (_offer != null) return _stay();
    _leave();
  }

  void _say(String text) {
    _noteOff?.cancel();
    setState(() => _note = text);
    _noteOff = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _note = null);
    });
  }

  Future<void> _zap(int step) async {
    final id = _channel;
    if (id == null) return;
    if (zapWait(_p, tv: isTv) != null) return _zapBy(step);
    final next = _gameNeighbour(id, step) ?? _s.neighbourChannel(id, step, within: _within);
    if (next != null) await _tune(next);
  }

  Future<void> _tune(String id) async {
    if (id == _channel && !_e.failed.value) return;
    await _stopCapture();
    _instant = false;
    _offer = null;
    _freezes.reset();
    if (_home != id) _previous = _home;
    _zapTo = null;
    _channel = _home = id;
    _applied = false;
    _usePicture(id);
    _tried
      ..clear()
      ..add(id);
    final pl = await _s.playChannel(id);
    if (pl == null || !mounted) return;
    setState(() {
      _now = pl;
      _why = null;
    });
    _readInfo();
    _warmNeighbours(id);
    await _e.play(pl);
    // On a remote Up and Down keep zapping, so the controls stay away.
    if (!isTv) _poke();
  }

  // The engine's own retries reset once a stream holds for a while, so a stream
  // that plays for a minute and freezes again never reaches them. This does.
  Future<void> _stalled() async {
    if (!_freezes.note(DateTime.now()) || _offer != null) return;
    final home = _home;
    if (_p.offerSwitch && home != null) {
      final next = await _s.feedToOffer(home, _tried, check: _p.checkFeeds);
      if (!mounted) return;
      if (next != null) {
        setState(() => _offer = next);
        return _grabCard();
      }
    }
    final lower = _p.lowerQuality ? lowerHeight(_e.variants, _e.pinnedHeight) : null;
    if (lower == null) return;
    _freezes.reset();
    _say('Dropped to ${lower}p so the stream can keep up');
    await _e.setQuality(lower);
  }

  void _stay() {
    _freezes.reset();
    setState(() => _offer = null);
    _dropCard();
  }

  void _subtitles() {
    final st = _e.player.state;
    final tracks = st.tracks.subtitle.where((t) => t.id != 'no' && t.id != 'auto').toList();
    if (tracks.isEmpty) return _say('This stream has no subtitles');
    _e.player.setSubtitleTrack(st.track.subtitle.id == 'no' ? tracks.first : SubtitleTrack.no());
  }

  void _nextAudio() {
    final st = _e.player.state;
    final tracks = st.tracks.audio.where((t) => t.id != 'no' && t.id != 'auto').toList();
    if (tracks.length < 2) return _say('This stream has one audio track');
    final next = tracks[(tracks.indexOf(st.track.audio) + 1) % tracks.length];
    _e.player.setAudioTrack(next);
    _say(trackLabel(next.id, next.title, next.language));
  }

  void _nextShape() {
    final names = pictures.keys.toList();
    setState(() => _picture = names[(names.indexOf(_picture) + 1) % names.length]);
    _say(_picture);
  }

  void _stepZoom(int by) {
    final at = pictureZooms.indexOf(_zoom);
    final to = (at < 0 ? 0 : at) + by;
    if (to >= 0 && to < pictureZooms.length) setState(() => _zoom = pictureZooms[to]);
  }

  void _stepVolume(double by) {
    final v = (_e.player.state.volume + by).clamp(0.0, 100.0);
    _e.player.setVolume(v);
    _say('Volume ${v.round()}');
  }

  void _edge({required bool last}) {
    final id = _channel;
    final to = id == null ? null : _s.edgeChannel(id, last: last);
    if (to != null) _tune(to);
  }

  /// Called by the engine after repeated failure on this feed.
  Future<Playable?> _nextFeed() async {
    final home = _home;
    if (home == null) return null;
    final next = await _s.fallbackFeed(home, _tried);
    if (next == null || !mounted) return null;
    _channel = next.itemId;
    setState(() => _now = next);
    _readInfo();
    _say('Switched to ${_s.item(next.itemId!)?['name'] ?? next.title}. The last feed stopped responding.');
    return next;
  }

  Future<void> _failed() async {
    final p = _now;
    if (!_e.failed.value || p == null) return;
    if (_instant) return _toHome();
    // A recording has no provider to ask about.
    if (widget.args.clip != null) {
      return setState(() => _why = const Diagnosis('This recording will not play', 'The file may be damaged. Try it again, or use Show in folder on the Recordings page to open it in another app.'));
    }
    setState(() => _why = const Diagnosis('Checking what went wrong', ''));
    _poke();
    final d = await _s.diagnose(p);
    if (mounted && _e.failed.value) setState(() => _why = d);
    _grabCard();
  }

  Future<void> _retry() async {
    setState(() => _why = null);
    _dropCard();
    final home = _home;
    if (home != null) return _tune(home);
    await _e.retry();
  }

  void _star() {
    final id = _channel;
    if (id == null) return;
    _s.toggleStar(id);
    _readInfo();
    _say(_info?['starred'] == 1 ? 'Starred' : 'Star removed');
  }

  void _openPanel(_Panel p) {
    setState(() => _panel = _panel == p ? _Panel.none : p);
    if (_panel == _Panel.none) _focus.requestFocus();
    if (isTv && _panel != _Panel.none) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _panelScope.requestFocus();
      });
    }
    // A panel closed on a remote goes back to the picture, not to the controls.
    if (isTv) {
      if (_panel == _Panel.none) _hideControls();
      return;
    }
    _poke();
  }

  void _openMulti() {
    final id = _channel;
    if (id != null) context.go('/multiview?add=${Uri.encodeQueryComponent(id)}');
  }

  void _escape() {
    if (_panel != _Panel.none) {
      _openPanel(_panel);
    } else {
      _leave();
    }
  }

  // Leaving keeps the stream playing in a pop-out, or from a game's page or Live in its preview, unless it has failed or the setting is off.
  // A remote has no way to move a floating window, and a TV box should not carry
  // a stream under the browsing screens, so on a TV it stops unless a preview takes it back.
  void _leave() {
    if (!isTv && watchingGame == null && _now != null && _why == null && !_e.failed.value && _s.pref(popOutPref) != '0') return _popOut();
    _handed = closePlayer(context, _channel, _captureId == null && !_e.failed.value ? _e : null);
  }

  void _popOut() {
    final n = _now;
    if (n == null) return;
    _handed = true;
    _e.fallback = null;
    popOut.take(PoppedOut(engine: _e, now: n, channel: _channel, home: _home, episode: _episode, clip: widget.args.clip, captureId: _captureId, grab: _grab), _s);
    context.pop();
  }

  void _clip() => saveClipFrom(context, _e, _s, itemId: _now?.itemId, title: _now?.title ?? 'Live');

  Future<void> _toggleCapture() async {
    if (_captureId != null) return _stopCapture();
    final n = _now;
    if (n == null || !n.live || n.itemId == null) return;
    final path = await _s.capturePath(n.title, nowS());
    final grab = StreamGrab(n.url, path);
    final id = _s.beginCapture(n.itemId!, n.title, path);
    _grab = grab;
    if (mounted) setState(() => _captureId = id);
    if (await grab.start()) return;
    // Most often the provider allows one stream, and the player is using it.
    await _stopCapture();
    if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('This channel can\'t be recorded while it plays. Your account may allow one stream.'), width: 460));
  }

  Future<void> _stopCapture() async {
    final id = _captureId;
    if (id == null) return;
    _captureId = null;
    final grab = _grab;
    _grab = null;
    await grab?.stop();
    _s.endCapture(id, state: grab?.wrote ?? false ? 'done' : 'failed');
    if (mounted) setState(() {});
  }

  DateTime? _pictureAt;

  Future<void> _fullscreen() async {
    if (!hasWindow) return;
    _full = !_full;
    await windowManager.setFullScreen(_full);
  }

  Future<void> _close() async {
    await _stopCapture();
    await _e.dispose();
  }

  @override
  void dispose() {
    _space.stop();
    playerOnTop = false;
    Future.microtask(_s.caughtUp);
    _remember();
    // A stream handed back to a preview is muted there, which is not the volume to keep.
    if (!_handed || popOut.active) _heard = _e.player.state.volume;
    if (_s.keepVolume && (!_handed || popOut.active)) _s.db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [volumePref, '${_e.player.state.volume}']);
    _hide?.cancel();
    _beat?.cancel();
    _noteOff?.cancel();
    _warm?.cancel();
    _zapWait?.cancel();
    _digitTimer?.cancel();
    _tracks.cancel();
    _e.failed.removeListener(_failed);
    _e.stalls.removeListener(_stalled);
    _focus.dispose();
    _playKey.dispose();
    _panelScope.dispose();
    _cardScope.dispose();
    if (_full != _restore) windowManager.setFullScreen(_restore);
    if (!_handed) _close();
    // Listeners cannot rebuild during teardown, so this waits for the next task.
    Future.microtask(_s.changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final free = _panel == _Panel.none;
    final screen = Scaffold(
      backgroundColor: Colors.black,
      body: MouseRegion(
        cursor: _chrome ? MouseCursor.defer : SystemMouseCursors.none,
        onHover: (_) => _poke(),
        child: GestureDetector(
          onTap: () => _pictureTap(free),
          // The picture is the window's handle: press and drag anywhere on it to move the
          // window, out of maximized too, as a title bar would. A click still shows the
          // controls, and the timeline, sliders and panels keep their own dragging.
          onPanStart: hasWindow && !_full ? (_) => windowManager.startDragging() : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRect(
                child: Transform.scale(
                  scale: _zoom,
                  // Keyed by shape: media_kit cannot clear an aspect ratio once set.
                  child: _e.player.view(key: ValueKey(_picture), fit: pictures[_picture]!.$1, aspectRatio: pictures[_picture]!.$2, subtitles: subtitleLook(_s)),
                ),
              ),
              // The picture runs to the edge of the set. Everything on it stays inside the safe area.
              Padding(
                padding: isTv ? tvSafe : EdgeInsets.zero,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ValueListenableBuilder(
                      valueListenable: _e.status,
                      builder: (_, msg, _) => msg == null || _why != null ? const SizedBox.shrink() : Center(child: NotePill(msg)),
                    ),
                    if (_captureId != null)
                      Positioned(
                        top: 18,
                        right: 22,
                        child: Row(
                          children: [
                            const Icon(Icons.circle, size: 11, color: Ink0.live),
                            const SizedBox(width: 7),
                            Text('Recording', style: ts(14, w: FontWeight.w500)),
                          ],
                        ),
                      ),
                    if (_note != null) Positioned(top: 18, left: 0, right: 0, child: Center(child: NotePill(_note!))),
                    if (_digits.isNotEmpty) Positioned(top: 14, right: 22, child: DigitBadge(_digits)),
                    AnimatedOpacity(
                      opacity: _chrome ? 1 : 0,
                      duration: motion(context, quick),
                      curve: ease,
                      child: AnimatedSlide(
                        offset: _chrome ? Offset.zero : const Offset(0, 0.03),
                        duration: motion(context, quick),
                        curve: ease,
                        child: ExcludeFocus(
                          excluding: isTv && !(_chrome && free),
                          child: IgnorePointer(ignoring: !_chrome, child: _bar(context)),
                        ),
                      ),
                    ),
                    if (_stats) Positioned(top: 66, left: 16, child: StatsPanel(_e, onClose: () => setState(() => _stats = false))),
                    if (_nextLeft != null && _next != null)
                      Positioned(
                        right: 24,
                        bottom: _aboveDock,
                        child: FocusScope(
                          node: _cardScope,
                          child: NextCard(title: _nextName(), seconds: _nextLeft!, counts: _p.autoNext, onPlay: _playNext, onCancel: _cancelNext),
                        ),
                      ),
                    if (_offer != null)
                      Positioned(
                        right: 24,
                        bottom: _aboveDock,
                        child: FocusScope(
                          node: _cardScope,
                          child: OfferCard(name: '${_offer!['name']}', onSwitch: () => _tune(_offer!['id'] as String), onStay: _stay),
                        ),
                      ),
                    if (_why != null)
                      FocusScope(
                        node: _cardScope,
                        child: FailCard(why: _why!, onRetry: _retry, onBack: () => context.pop()),
                      ),
                    if (_panel != _Panel.none)
                      Positioned(
                        right: 14,
                        top: 14,
                        bottom: 14,
                        width: 392,
                        child: SlideIn(
                          key: ValueKey(_panel),
                          child: GestureDetector(
                            onTap: () {},
                            child: Glass0(
                              radius: 22,
                              blur: 26,
                              child: isTv ? FocusScope(node: _panelScope, child: _panelBody()) : _panelBody(),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (isTv) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) _tvBack();
        },
        child: PlayerRemote(
          focusNode: _focus,
          // A card on screen has buttons of its own, so the arrows go to them.
          controls: _chrome || _why != null || _nextLeft != null || _offer != null,
          panel: !free,
          live: _channel != null,
          onAct: _remote,
          onDigit: _digit,
          onOk: () => _digits.isNotEmpty ? _commitDigits() : _showControls(),
          onAnyKey: () {
            if (_chrome && free) _poke();
          },
          child: screen,
        ),
      );
    }
    return CallbackShortcuts(
      bindings: keyBindings(
        _s.keys,
        {
          Cmd.closePlayer: _escape,
          Cmd.playPause: _e.togglePlay,
          Cmd.channelUp: () => free ? _zap(-1) : null,
          Cmd.channelDown: () => free ? _zap(1) : null,
          Cmd.channelFirst: () => _edge(last: false),
          Cmd.channelLast: () => _edge(last: true),
          Cmd.back10: () => free ? _e.seekBy(const Duration(seconds: -10)) : null,
          Cmd.forward10: () => free ? _e.seekBy(const Duration(seconds: 10)) : null,
          Cmd.back60: () => free ? _e.seekBy(const Duration(seconds: -60)) : null,
          Cmd.forward60: () => free ? _e.seekBy(const Duration(seconds: 60)) : null,
          Cmd.previousChannel: () => _previous == null ? null : _tune(_previous!),
          Cmd.toLive: _e.backToLive,
          Cmd.fullscreen: _fullscreen,
          Cmd.popOut: _popOut,
          Cmd.record: _toggleCapture,
          Cmd.guidePanel: () => _channel == null ? null : _openPanel(_Panel.guide),
          Cmd.more: () => _openPanel(_Panel.more),
          Cmd.stats: () => setState(() => _stats = !_stats),
          Cmd.mute: () => _e.player.setVolume(_e.player.state.volume == 0 ? 100 : 0),
          Cmd.volumeUp: () => _stepVolume(5),
          Cmd.volumeDown: () => _stepVolume(-5),
          Cmd.subtitles: _subtitles,
          Cmd.nextAudio: _nextAudio,
          Cmd.aspect: _nextShape,
          Cmd.zoomIn: () => _stepZoom(1),
          Cmd.zoomOut: () => _stepZoom(-1),
          Cmd.frameNext: () => _e.stepFrame(true),
          Cmd.framePrevious: () => _e.stepFrame(false),
          Cmd.star: _star,
        },
        once: const {Cmd.channelUp, Cmd.channelDown},
      ),
      child: Focus(focusNode: _focus, autofocus: true, child: screen),
    );
  }

  String _nextName() {
    final n = _next!;
    final name = n['title'] as String?;
    return ['S${n['season']} E${n['number']}', if (name != null && name.isNotEmpty) name].join(' · ');
  }

  Widget _panelBody() {
    if (_panel == _Panel.guide) {
      return GuideOverlay(store: _s, current: _channel, onTune: _tune, onClose: () => _openPanel(_Panel.guide));
    }
    return MorePanel(
      e: _e,
      store: _s,
      channel: _channel,
      home: _home,
      picture: _picture,
      zoom: _zoom,
      statsOn: _stats,
      onPicture: (m) {
        setState(() => _picture = m);
        _keepPicture();
      },
      onZoom: (z) {
        setState(() => _zoom = z);
        _keepPicture();
      },
      within: withinName(_within),
      onWithin: _channel == null ? null : _nextWithin,
      onPrevious: _previous == null ? null : () => _tune(_previous!),
      onStar: _star,
      onStats: () => setState(() => _stats = !_stats),
      onMulti: _openMulti,
      onFeed: _tune,
      onChanged: () {
        if (mounted) setState(() {});
      },
      onClose: () => _openPanel(_Panel.more),
    );
  }

  Widget _bar(BuildContext context) {
    final live = _now?.live ?? true;
    final c = _info;
    final start = c?['now_start'] as int?;
    final end = c?['now_end'] as int?;
    return Column(
      children: [
        // A remote has a Back key of its own.
        if (!isTv)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                GlassKey(Icons.chevron_left_rounded, tip: 'Back', onTap: _leave),
                const Spacer(),
                ?closeKey(_leave),
              ],
            ),
          ),
        const Spacer(),
        if (!isTv)
          _dock(context, live, c, start, end)
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: Glass0(
              radius: 24,
              blur: 30,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (c != null) ...[Logo0(c['logo'] as String?, c['title'] as String, size: 44), const SizedBox(width: 12)],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _now?.title ?? '',
                                overflow: TextOverflow.ellipsis,
                                style: ts(19, w: FontWeight.w600),
                              ),
                              if (c?['now_title'] != null)
                                Text(
                                  '${c!['now_title']} · ${left(end! - nowS())} left',
                                  overflow: TextOverflow.ellipsis,
                                  style: ts(14, c: Ink0.dim),
                                ),
                              if (_p.details && _readout != null)
                                Text(
                                  _readout!,
                                  overflow: TextOverflow.ellipsis,
                                  style: ts(12.5, c: Ink0.faint),
                                ),
                            ],
                          ),
                        ),
                        if (live) ValueListenableBuilder(valueListenable: _e.rewind, builder: (_, r, _) => LiveTag(r, _e.backToLive)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (!live)
                      // Left and Right seek on a remote, so the bar is only there to read.
                      ExcludeFocus(excluding: isTv, child: VodScrub(_e))
                    else
                      ValueListenableBuilder(
                        valueListenable: _e.rewind,
                        builder: (_, r, _) => LiveScrub(rewind: r, start: start, end: end, onSeek: _e.rewindTo),
                      ),
                    const SizedBox(height: 2),
                    Padding(padding: const EdgeInsets.only(top: 6, bottom: 8), child: _remoteKeys()),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _dock(BuildContext context, bool live, Row0? c, int? start, int? end) {
    final wide = MediaQuery.sizeOf(context).width >= _roomyDock;
    final line = [if (c?['now_title'] != null) '${c!['now_title']} · ${left(end! - nowS())} left', if (_p.details && _readout != null) _readout!].join(' · ');
    return PlayerDock(
      transport: [
        StreamBuilder(
          stream: _e.player.stream.playing,
          initialData: true,
          builder: (_, s) => DockKey(s.data == true ? Icons.pause_rounded : Icons.play_arrow_rounded, 'Play or pause (Space)', _e.togglePlay, main: true),
        ),
        if (_channel != null) DockKey(Icons.refresh_rounded, 'Reload this channel, when it froze', () => _now == null ? null : _e.play(_now!, fresh: true)),
        DockKey(Icons.replay_10_rounded, 'Back 10 seconds (Left)', () => _e.seekBy(const Duration(seconds: -10))),
        DockKey(Icons.forward_10_rounded, 'Forward 10 seconds (Right)', () => _e.seekBy(const Duration(seconds: 10))),
        StreamBuilder(
          stream: _e.player.stream.volume,
          initialData: 100.0,
          builder: (_, s) {
            final v = (s.data ?? 100).clamp(0.0, 100.0);
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DockKey(v == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, 'Mute (M)', () => _e.player.setVolume(v == 0 ? 100 : 0)),
                if (wide)
                  SizedBox(
                    width: 84,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                        overlayShape: SliderComponentShape.noOverlay,
                        activeTrackColor: Ink0.text,
                        inactiveTrackColor: Ink0.hover,
                        thumbColor: Ink0.text,
                      ),
                      child: Slider(value: v, max: 100, onChanged: _e.player.setVolume),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
      info: DockInfo(
        logo: c == null ? null : Logo0(c['logo'] as String?, c['title'] as String, size: 44),
        title: _now?.title ?? '',
        line: line.isEmpty ? null : line,
        tag: live ? ValueListenableBuilder(valueListenable: _e.rewind, builder: (_, r, _) => LiveTag(r, _e.backToLive)) : null,
      ),
      tools: [
        if (_channel != null) ...[
          if (wide) ...[
            DockKey(Icons.keyboard_arrow_up_rounded, _gameNeighbour(_channel!, -1) != null ? 'Previous feed of this game' : 'Previous channel', () => _zap(-1)),
            DockKey(Icons.keyboard_arrow_down_rounded, _gameNeighbour(_channel!, 1) != null ? 'Next feed of this game' : 'Next channel', () => _zap(1)),
          ],
          ?languageKey(context, _channel, _tune),
          ?roundKey(context, _tune, () => _e),
          DockKey(c?['starred'] == 1 ? Icons.star_rounded : Icons.star_outline_rounded, 'Star', _star),
          DockKey(Icons.view_list_rounded, 'Guide (G)', () => _openPanel(_Panel.guide)),
          DockKey(_captureId == null ? Icons.fiber_manual_record_outlined : Icons.stop_rounded, 'Record (R)', _toggleCapture),
          if (live) DockKey(Icons.content_cut_rounded, 'Clip what you just watched', _clip),
        ],
        DockKey(Icons.more_horiz_rounded, 'More (O)', () => _openPanel(_Panel.more)),
        DockKey(Icons.picture_in_picture_alt_rounded, 'Pop out (P)', _popOut),
        DockKey(Icons.fullscreen_rounded, 'Full screen (F)', _fullscreen),
      ],
      scrub: !live
          ? VodScrub(_e)
          : ValueListenableBuilder(
              valueListenable: _e.rewind,
              builder: (_, r, _) => LiveScrub(rewind: r, start: start, end: end, onSeek: _e.rewindTo),
            ),
    );
  }
}

const _roomyDock = 1060.0;

// Cards over the picture sit clear of the dock's top edge.
const _aboveDock = 160.0;

extension on _PlayerScreenState {
  Widget _remoteKeys() => RemoteKeyRow(
    start: [
      StreamBuilder(
        stream: _e.player.stream.playing,
        initialData: true,
        builder: (_, s) => RemoteKey(s.data == true ? Icons.pause_rounded : Icons.play_arrow_rounded, s.data == true ? 'Pause' : 'Play', _e.togglePlay, focusNode: _playKey),
      ),
      if (_now?.live == true) RemoteKey(Icons.refresh_rounded, 'Reload', () => _e.play(_now!, fresh: true)),
      RemoteKey(Icons.replay_10_rounded, 'Back', () => _e.seekBy(const Duration(seconds: -10))),
      RemoteKey(Icons.forward_10_rounded, 'Forward', () => _e.seekBy(const Duration(seconds: 10))),
    ],
    end: [
      if (_channel != null) ...[
        ...gameRemoteKeys(context, _channel, _tune, () => _e),
        RemoteKey(Icons.view_list_rounded, 'Guide', () => _openPanel(_Panel.guide)),
        RemoteKey(_captureId == null ? Icons.fiber_manual_record_outlined : Icons.stop_rounded, _captureId == null ? 'Record' : 'Stop', _toggleCapture),
        if (_now?.live == true) RemoteKey(Icons.content_cut_rounded, 'Clip', _clip),
      ],
      RemoteKey(Icons.more_horiz_rounded, 'More', () => _openPanel(_Panel.more)),
    ],
  );
}
