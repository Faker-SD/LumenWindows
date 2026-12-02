import 'dart:async';
import 'dart:io' show pid;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' show NativePlayer;
import 'package:path/path.dart' as path;

import 'clip_relay.dart';
import 'engine_types.dart';
import 'data/play_data.dart';
import 'data/player_prefs.dart';
import 'device.dart';
import 'knobs.dart';
import 'log.dart';
import 'net/live_proxy.dart' show liveProxyAddress;
import 'playback.dart';
import 'sources/failure.dart';
import 'store.dart';

export 'engine_types.dart';

// How fast start on heavy HLS, channel changes, live rewind and passwords in
// stream URLs work here: docs/ENGINE_NOTES.md.

int get _tileForwardMb => budget.tileForwardMb;
int get _tileBackMb => budget.tileBackMb;
const _tileMaxHeight = 720;

/// Reconnects on the same feed before asking for another, and in total.
const _triesBeforeFeed = 2;
const _triesBeforeGivingUp = 4;

/// Playback has to hold this long before a stream counts as recovered, so a
/// feed that plays for a second and drops still runs out of tries.
const _stableAfter = Duration(seconds: 20);

/// The most a live stream will hold after repeated gaps. It stays under the
/// 12 seconds that count as a stall.
const _mostCushionS = 8;

/// One stream playing, on libmpv or a TV's own player. Live streams reconnect
/// on their own when they stall or drop, then ask [fallback] for another feed.
class Engine {
  Engine({bool muted = false, this.tile = false}) : player = Playback(muted: muted, tile: tile, forwardBytes: (tile ? _tileForwardMb : budget.playerForwardMb) * 1048576) {
    if (!tile) playersOpen++;
    _ready = _setup();
    _subs
      ..add(player.stream.log.listen((l) {
        vlog.detail('mpv', '${l.prefix}: ${l.text}');
        if (isNoVideoOutput(l.text)) {
          _noPicture = true;
          status.value = noVideoOutputText;
        }
      }))
      ..add(player.stream.error.listen((_) => _onError()))
      ..add(player.stream.buffering.listen(_onBuffering))
      ..add(player.stream.completed.listen((d) {
        if (d && current?.live == true) _recover();
      }))
      ..add(player.stream.position.listen((p) {
        if (p != _last) {
          _last = p;
          _moved = DateTime.now();
          if (p > Duration.zero) {
            // Sound carries on without a picture, and the note has to stay.
            if (!_noPicture) status.value = null;
            _started = true;
            _goodSince ??= DateTime.now();
          }
        }
      }));
    _watch = Timer.periodic(const Duration(seconds: 1), (_) => _check());
    if (!tile) _meter = Timer.periodic(const Duration(seconds: 1), (_) => _measure());
  }

  final Playback player;

  /// Decoding for a small tile: little buffer, and no more than 720p from HLS.
  /// A preview's tile becomes a full player when it is opened full screen.
  bool tile;

  final status = ValueNotifier<String?>(null);
  final failed = ValueNotifier<bool>(false);
  final rewind = ValueNotifier<Rewind>(const Rewind());

  /// Goes up each time a playing stream stalls, for the player to judge.
  final stalls = ValueNotifier<int>(0);
  Playable? current;

  /// The Playback page, as it stood when this stream opened.
  PlayerPrefs prefs = const PlayerPrefs();

  /// mpv and FFmpeg as this build reports them, once any stream has started up.
  static String? versions;

  /// Called after repeated failure. Returns another feed, or null for none.
  Future<Playable?> Function()? fallback;

  int reconnects = 0;

  /// Choices for the Quality menu, when the stream offers any.
  List<HlsVariant> variants = const [];
  int? pinnedHeight;
  bool allTracks = false;
  BufferSize buffer = BufferSize.standard;

  final _subs = <StreamSubscription<dynamic>>[];
  late final Timer _watch;
  Timer? _meter;
  late final Future<void> _ready;
  Playable? _lastPlayed;
  Duration _last = Duration.zero;
  DateTime _moved = DateTime.now();

  // The last picture shown and when it changed. A live stream can keep its
  // clock running while the picture stays put, so the frames are watched too.
  String _frame = '';
  DateTime _framed = DateTime.now();
  DateTime? _goodSince;
  int _tries = 0;
  int _gen = 0;
  bool _busy = false;
  bool _started = false;
  bool _noPicture = false;
  bool _gone = false;
  bool _wholeMaster = false;
  String? _probeInfo;
  String _proxyNow = '';
  int _cushion = liveCushionS;
  int _waits = 0;
  DateTime? _waitFrom;
  final _masters = MasterCache();
  final _applied = <String, String>{};

  // Live channels play through this so the last few minutes can be clipped.
  // Not for a grid tile, nor for a Samsung TV, whose player is not mpv.
  ClipRelay? _relayMade;
  ClipRelay? get _relay => tile || isTizen ? null : _relayMade ??= ClipRelay(path.join(clipRoot, '$pid-${identityHashCode(this)}'));
  bool _relayed = false;

  // Set when a channel would not play through the relay, so it plays directly until the next channel.
  bool _relayOff = false;

  /// True once this stream has shown a moving picture.
  bool get started => _started;

  // Live position. Offset from the broadcast comes from the wall clock, not the
  // buffer's end: HLS segments arrive in bursts, so the end jumps by many seconds.
  bool _atLive = true;
  DateTime _leftAt = DateTime.now();
  double _leftPos = 0;
  double _edgeGap = 1.5;
  (double, double)? _span;

  NativePlayer? get _native => player.mpv;
  double get _pos => player.state.position.inMilliseconds / 1000;

  Future<void> _setup() async {
    final n = _native;
    if (n == null) return;
    await n.setProperty('cache-on-disk', 'no');
    await n.setProperty('force-seekable', 'yes');
    await n.setProperty('demuxer-seekable-cache', 'yes');
    await n.setProperty('demuxer-lavf-analyzeduration', '2');
    await (isTv ? _lightenForTv(n) : (!tile && videoSmooth ? smoothMotion(n) : Future<void>.value()));
    versions ??= [await n.getProperty('mpv-version'), await n.getProperty('ffmpeg-version')].where((v) => v.isNotEmpty).join('\n');
    if (tile) {
      await _setCache(_tileForwardMb, _tileBackMb);
    } else {
      await _setCache(buffer.forwardMb, buffer.backMb);
    }
  }

  // mpv's default scalers are too much for a weak GPU. Its fast profile drops
  // them. Losing it costs a little sharpness on a strong box, never playback.
  Future<void> _lightenForTv(NativePlayer n) async {
    try {
      await n.command(['apply-profile', 'fast']);
    } catch (_) {}
  }

  Future<void> _setCache(int forwardMb, int backMb) async {
    final n = _native;
    if (n == null) return;
    await n.setProperty('demuxer-max-bytes', '${forwardMb * 1048576}');
    await n.setProperty('demuxer-max-back-bytes', '${backMb * 1048576}');
  }

  Future<void> setBuffer(BufferSize b) async {
    buffer = b;
    await _setCache(b.forwardMb, b.backMb);
  }

  // Settings apply to the next stream. Only what moved is sent again, because
  // changing some of these reconfigures mpv mid-stream.
  Future<void> _applyProps(bool live) async {
    final n = _native;
    if (n == null) return;
    final wanted = {if (!tile) ...prefs.engineProps(live: live), 'user-agent': engineAgent};
    for (final e in wanted.entries) {
      if (_applied[e.key] == e.value) continue;
      _applied[e.key] = e.value;
      // One option this build refuses must not stop a stream from opening.
      try {
        await n.setProperty(e.key, e.value);
      } catch (_) {
        vlog.info('player', 'This build refused ${e.key}');
      }
    }
  }

  Future<void> play(Playable p, {Duration? from, bool fresh = false}) async {
    vlog.info('player', 'Opening ${p.live ? 'a live channel' : 'a title'}');
    current = p;
    _lastPlayed = p;
    _tries = 0;
    _relayOff = false;
    reconnects = 0;
    pinnedHeight = null;
    allTracks = false;
    failed.value = false;
    status.value = 'Opening';
    await _load(p, from: from, ahead: !fresh);
  }

  /// Reads a stream's master ahead of [play], when it has one worth reading.
  void warm(String url) {
    if (hlsWorthProbing(url)) _masters.warm(url);
  }

  /// Plays the last stream again after a failure.
  Future<void> retry() async {
    final p = _lastPlayed;
    if (p != null) await play(p, fresh: true);
  }

  /// A height from [variants], or null for the best, or every track together.
  Future<void> setQuality(int? height, {bool all = false}) async {
    final p = current;
    pinnedHeight = height;
    allTracks = all;
    if (p == null) return;
    status.value = 'Opening';
    await _load(p, from: p.live ? null : player.state.position);
  }

  Future<void> _load(Playable p, {Duration? from, bool ahead = false}) async {
    _lastPos = _lastEnd = null;
    if (_gone) return;
    _noPicture = false;
    final gen = ++_gen;
    _started = false;
    _goodSince = null;
    _moved = DateTime.now();
    _atLive = true;
    _span = null;
    rewind.value = const Rewind();
    _cushion = liveCushionS;
    _waits = 0;
    _waitFrom = null;
    _applied.remove('cache-pause-wait');
    await _ready;
    await _applyProps(p.live);
    final url = await _throughRelay(p, await _resolve(p, ahead));
    if (gen != _gen || _gone) return;
    final probe = _wholeMaster ? 'nostreams' : 'auto';
    if (probe != _probeInfo) {
      _probeInfo = probe;
      await _native?.setProperty('demuxer-lavf-probe-info', probe);
      if (gen != _gen || _gone) return;
    }
    _moved = DateTime.now();
    _frame = '';
    _framed = DateTime.now();
    // Live TV through a VPN's proxy, when it is on; the bridge sends this
    // computer's own addresses, the clip relay's, straight through.
    final proxy = liveProxyAddress == null ? '' : 'http://${liveProxyAddress!}';
    if (proxy != _proxyNow) {
      _proxyNow = proxy;
      try {
        await _native?.setProperty('http-proxy', proxy);
      } on Object {
        vlog.info('proxy', 'The player has no http-proxy setting');
      }
      if (gen != _gen || _gone) return;
    }
    await player.open(url, start: from);
  }

  /// A live MPEG-TS channel goes through the clip relay; anything else, or a
  /// channel the relay could not play, goes to the player directly as before.
  Future<String> _throughRelay(Playable p, String url) async {
    final r = _relay;
    _relayed = false;
    if (r == null) return url;
    final hls = variants.isNotEmpty || _wholeMaster || hlsWorthProbing(url) || (Uri.tryParse(url)?.path.toLowerCase().endsWith('.m3u8') ?? false);
    if (!p.live || !prefs.clipBuffer || _relayOff || hls) {
      await r.drop();
      return url;
    }
    try {
      final local = await r.serve(url);
      _relayed = true;
      return local;
    } catch (_) {
      vlog.info('relay', 'The relay could not start, so this channel plays directly');
      return url;
    }
  }

  /// True when the channel playing can be clipped now.
  bool get canClip => _relayed && current?.live == true && (_relay?.clippable ?? false);

  // Seconds of picture the player holds beyond what is on screen. A clip ends
  // at what was on screen, not at the newest bytes.
  double get _aheadOfView {
    final span = _span;
    if (span == null) return 0;
    final a = span.$2 - _pos;
    return a < 0 ? 0 : a;
  }

  /// How long a clip can be: what is kept, up to what is on screen.
  Duration get clipReach {
    final b = _relay?.buffer;
    if (!canClip || b == null) return Duration.zero;
    final ms = b.reach.inMilliseconds - (_aheadOfView * 1000).round();
    return Duration(milliseconds: ms < 0 ? 0 : ms);
  }

  /// Saves the last [length] of what was on screen to [out]. False when it
  /// could not, such as on a channel with no clips.
  Future<bool> saveClip(Duration length, String out) async {
    final b = _relay?.buffer;
    final newest = b?.newestAt;
    if (!canClip || b == null || newest == null) return false;
    final end = newest - (_aheadOfView * 1000).round();
    return b.save(end - length.inMilliseconds, end, out);
  }

  Future<String> _resolve(Playable p, bool ahead) async {
    variants = const [];
    _wholeMaster = false;
    if (!hlsWorthProbing(p.url)) return p.url;
    final master = await _masters.read(p.url, fresh: !ahead);
    if (master == null) return p.url;
    variants = master.variants.where((v) => v.hasVideo).toList()..sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    final one = allTracks ? null : master.choose(live: p.live, maxHeight: tile ? _tileMaxHeight : null, pinned: pinnedHeight);
    _wholeMaster = one == null;
    return one?.url ?? p.url;
  }

  void _onBuffering(bool on) {
    if (tile || !_started) return;
    if (on) {
      _waitFrom = DateTime.now();
      return;
    }
    final from = _waitFrom;
    _waitFrom = null;
    if (from != null) _noteWait(DateTime.now().difference(from));
  }

  // A live stream only arrives as fast as it plays, so the buffer never grows on
  // its own. Each gap waits longer before resuming, which leaves more in hand for
  // the next. The log says whether delivery could keep up, and holds no address.
  Future<void> _noteWait(Duration took) async {
    final n = _native;
    if (n == null || _gone) return;
    _waits++;
    Future<String> mbps(String k, double scale) async => ((double.tryParse(await n.getProperty(k)) ?? 0) * scale / 1e6).toStringAsFixed(1);
    final arriving = await mbps('cache-speed', 8);
    final needs = await mbps('video-bitrate', 1);
    if (_gone) return;
    vlog.info('player', 'Paused to buffer for ${took.inMilliseconds} ms, gap $_waits. Arriving at $arriving Mbps, video needs $needs Mbps');
    if (current?.live != true || prefs.bufferSeconds > 0 || _cushion >= _mostCushionS) return;
    _cushion = min(_cushion * 2, _mostCushionS);
    await n.setProperty('cache-pause-wait', '$_cushion');
  }

  void _onError() {
    // media_kit reports any error-level line, including a single bad frame.
    // While the picture is moving that is noise, and reconnecting would throw
    // away the rewind buffer. A real stall is caught by [_check].
    if (_started && DateTime.now().difference(_moved).inSeconds < 4) return;
    _recover();
  }

  void _check() {
    final good = _goodSince;
    if (good != null && DateTime.now().difference(good) > _stableAfter) _tries = 0;
    if (current?.live != true) return;
    if (!player.state.playing && !player.state.completed) {
      // Paused on purpose: nothing should move, and that is not a stall. A
      // stream that ended also reports not playing, so it is ruled out here.
      _moved = DateTime.now();
      return;
    }
    // A picture still for 12 seconds reconnects (3 reconnected too often, the
    // owner found); one that has not started in 9 goes to its next feed.
    final limit = _started ? 12 : 9;
    if (DateTime.now().difference(_moved).inSeconds >= limit) {
      if (_started) stalls.value++;
      vlog.info('player', _started ? 'The stream stalled' : 'The stream did not start');
      _recover();
    } else if (_started && !_noPicture && (player.state.width ?? 0) > 0) {
      unawaited(_checkFrames());
    }
  }

  // The clock moves but no new picture has come for 12 seconds: a frozen
  // picture, which reconnects like any stall. `video-pts` is the time of the
  // last frame shown; the clock follows the sound, so it runs on without one.
  // A stream that gives no frame time is left to the clock alone.
  Future<void> _checkFrames() async {
    final n = _native;
    if (n == null || _busy || _gone) return;
    final f = await n.getProperty('video-pts');
    if (f.isEmpty || _gone) return;
    if (f != _frame) {
      _frame = f;
      _framed = DateTime.now();
    } else if (DateTime.now().difference(_framed).inSeconds >= 12) {
      _framed = DateTime.now();
      stalls.value++;
      vlog.info('player', 'The picture froze while the stream went on');
      _recover();
    }
  }

  Future<void> _recover() async {
    final p = current;
    if (p == null || _busy || _gone) return;
    _busy = true;
    try {
      _tries++;
      reconnects++;
      // Twice failing through the relay, the channel tries the direct way before another feed.
      if (_tries >= _triesBeforeFeed && _relayed && !_relayOff) {
        _relayOff = true;
        vlog.info('relay', 'This channel failed through the relay, so it now plays directly');
      }
      if ((_tries > _triesBeforeFeed || (p.live && !_started)) && fallback != null) {
        status.value = 'Trying another feed';
        final next = await fallback!();
        if (!identical(current, p)) return;
        if (next != null) {
          current = next;
          _lastPlayed = next;
          _tries = 0;
          await _load(next);
          return;
        }
      }
      if (_tries > _triesBeforeGivingUp) {
        vlog.info('player', 'Gave up after $_tries tries');
        status.value = null;
        current = null;
        failed.value = true;
        await player.stop();
        return;
      }
      status.value = 'Reconnecting';
      _started = false;
      await Future<void>.delayed(Duration(seconds: _tries));
      if (!identical(current, p) || _gone) return;
      await _load(p, from: p.live ? null : _last);
    } finally {
      _busy = false;
    }
  }

  Future<void> togglePlay() async {
    if (player.state.playing) _leaveLive();
    await player.playOrPause();
  }

  void _leaveLive() {
    if (!_atLive || current?.live != true || !_started) return;
    _atLive = false;
    _leftAt = DateTime.now();
    _leftPos = _pos;
  }

  Duration get _behind {
    if (_atLive) return Duration.zero;
    final s = DateTime.now().difference(_leftAt).inMilliseconds / 1000 - (_pos - _leftPos);
    return Duration(milliseconds: (s < 0 ? 0 : s * 1000).round());
  }

  // A live channel that went back on its own (the owner asked for this by name, 2026-12-02): the provider
  // dropped the connection, the quiet reconnect underneath picked it up from the provider's own buffer,
  // and the game jumped back about 30 seconds. It reopens at the live point, as a reload does. A seek
  // of the user's, in the rewind buffer, is not this.
  double? _lastPos, _lastEnd;
  DateTime _userSeek = DateTime.fromMillisecondsSinceEpoch(0);

  bool _wentBack(double pos, double end) {
    final was = _lastPos, wasEnd = _lastEnd;
    _lastPos = pos;
    _lastEnd = end;
    if (was == null || wasEnd == null || _busy || !player.state.playing) return false;
    if (DateTime.now().difference(_userSeek).inSeconds < 4) return false;
    return pos < was - 5 || end < wasEnd - 5;
  }

  Future<void> _measure() async {
    final p = current;
    final n = _native;
    if (p == null || !p.live || n == null || !_started || _gone) return;
    final pos = _pos;
    final span = cacheSpan(await n.getProperty('demuxer-cache-state'), pos);
    if (span == null || _gone) return;
    if (_wentBack(pos, span.$2)) {
      vlog.info('player', 'The live picture went back by itself, so the channel opens again at live');
      _lastPos = _lastEnd = null;
      _atLive = true;
      await _load(p);
      return;
    }
    _span = span;
    if (_atLive) {
      final gap = span.$2 - pos;
      _edgeGap = gap < 1.5 ? 1.5 : (gap > 60 ? 60 : gap);
    } else if (player.state.playing && _behind.inMilliseconds < 1500) {
      _atLive = true;
    }
    final behind = _behind;
    final back = pos - span.$1;
    rewind.value = Rewind(ready: true, atLive: _atLive, behind: behind, reach: behind + Duration(milliseconds: ((back < 0 ? 0 : back) * 1000).round()));
  }

  /// Plays from this far behind the broadcast, as far as the buffer allows.
  Future<void> rewindTo(Duration target) async {
    _userSeek = DateTime.now();
    final span = _span;
    if (span == null || current?.live != true) return;
    if (target.inMilliseconds <= 1000) return backToLive();
    final to = _pos + (_behind - target).inMilliseconds / 1000;
    _leaveLive();
    final newest = span.$2 - _edgeGap;
    await player.seek(Duration(milliseconds: (to.clamp(span.$1 + 0.3, newest < span.$1 + 0.3 ? span.$1 + 0.3 : newest) * 1000).round()));
  }

  /// Moves within the current title or, on live, within the buffer.
  Future<void> seekBy(Duration d) async {
    final p = current;
    if (p == null) return;
    if (p.live) return rewindTo(_behind - d);
    final st = player.state;
    final to = st.position + d;
    await player.seek(to < Duration.zero ? Duration.zero : (to > st.duration ? st.duration : to));
  }

  /// Back to the broadcast. If the buffer itself has fallen behind, because a
  /// long pause filled it and the provider dropped us, only a reopen gets there.
  Future<void> backToLive() async {
    _userSeek = DateTime.now();
    final p = current;
    final span = _span;
    if (p == null || !p.live) return;
    final newest = span == null ? 0.0 : span.$2 - _edgeGap;
    final short = _behind.inMilliseconds / 1000 - (newest - _pos);
    if (span == null || short > 8) {
      await _load(p);
    } else {
      _atLive = true;
      if (!player.state.playing) await player.play();
      await player.seek(Duration(milliseconds: (newest * 1000).round()));
    }
    await _measure();
  }

  /// Moves one frame while paused. Pausing first, as mpv's own key does.
  Future<void> stepFrame(bool ahead) async => _native?.command([ahead ? 'frame-step' : 'frame-back-step']);

  /// Previews start silent. This turns their sound on and off.

  Future<StreamStats> stats() async {
    final n = _native;
    if (n == null) return StreamStats(reconnects: reconnects);
    Future<String?> text(String k) async {
      final v = await n.getProperty(k);
      return v.isEmpty ? null : v;
    }

    Future<double?> number(String k) async => double.tryParse(await n.getProperty(k));
    final drops = (await number('frame-drop-count') ?? 0) + (await number('decoder-frame-drop-count') ?? 0);
    return StreamStats(
      width: (await number('width'))?.toInt(),
      height: (await number('height'))?.toInt(),
      fps: await number('estimated-vf-fps') ?? await number('container-fps'),
      codec: await text('video-codec'),
      audio: await text('audio-codec-name'),
      hardware: await text('hwdec-current'),
      bitrate: await number('video-bitrate'),
      buffered: await number('demuxer-cache-duration'),
      dropped: drops.toInt(),
      reconnects: reconnects,
      container: await text('file-format'),
      engine: await text('mpv-version'),
    );
  }

  /// A preview's stream taken over by the full player, still playing, so going
  /// full screen costs no new connection or wait. It takes on the player's
  /// buffer and settings now, and clips from the next channel, which opens through the relay.
  Future<void> promote() async {
    if (!tile) return;
    tile = false;
    playersOpen++;
    _meter = Timer.periodic(const Duration(seconds: 1), (_) => _measure());
    await _setCache(buffer.forwardMb, buffer.backMb);
    final p = current;
    if (p != null) await _applyProps(p.live);
  }

  Future<void> dispose() async {
    if (!_gone && !tile) playersOpen--;
    _gone = true;
    _gen++;
    _watch.cancel();
    _meter?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    await _ready;
    await player.dispose();
    await _relayMade?.close();
    status.dispose();
    failed.dispose();
    rewind.dispose();
    stalls.dispose();
  }
}
