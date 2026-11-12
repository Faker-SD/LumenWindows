import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'device.dart';
import 'knobs.dart';
import 'log.dart';
import 'playback_tizen.dart';

// The player underneath Engine. mpv everywhere it runs, which is Windows and
// Android. A Samsung TV can't run mpv, so it plays through the TV's own player
// instead, behind the same face (see playback_tizen.dart and ADR 0011).
//
// State and events keep media_kit's own types, which are plain Dart and need
// no mpv, so the screens read every player the same way.

/// Goes up each time a player here starts making sound: it opens a stream with
/// the volume up, or is turned up from silent while one is open. The Movies &
/// Shows pop-out window, a separate Vesper, goes quiet then (ADR 0017).
final soundStarts = ValueNotifier<int>(0);

/// What Engine and the screens ask of a player.
abstract class Playback {
  /// mpv on Windows and Android, the TV's own player on a Samsung TV.
  factory Playback({required bool muted, required bool tile, required int forwardBytes}) => isTizen ? TizenPlayback(muted: muted) : MpvPlayback(muted: muted, tile: tile, forwardBytes: forwardBytes);

  PlayerState get state;
  PlayerStream get stream;

  /// mpv itself, for everything only mpv can do: live rewind, the cache, stats
  /// and frame steps. Null on a player that isn't mpv, where those are off.
  NativePlayer? get mpv;

  /// Opens a stream, from [start] when given, or [share] of the way in, 0 to
  /// 1, which needs no length known beforehand.
  Future<void> open(String url, {Duration? start, double? share});
  Future<void> play();
  Future<void> playOrPause();
  Future<void> seek(Duration to);
  Future<void> stop();
  Future<void> setVolume(double volume);
  Future<void> setAudioTrack(AudioTrack track);
  Future<void> setSubtitleTrack(SubtitleTrack track);
  Future<void> dispose();

  /// The picture, to put on screen.
  Widget view({Key? key, BoxFit fit = BoxFit.contain, double? aspectRatio, Color fill = Colors.black, SubtitleViewConfiguration subtitles = const SubtitleViewConfiguration()});
}

/// libmpv, through media_kit.
class MpvPlayback implements Playback {
  MpvPlayback({required bool muted, required bool tile, required int forwardBytes})
    : _player = Player(
        configuration: PlayerConfiguration(title: 'Vesper', bufferSize: forwardBytes, muted: muted, logLevel: vlog.detailed ? MPVLogLevel.info : MPVLogLevel.error),
      ) {
    _video = VideoController(
      _player,
      configuration: VideoControllerConfiguration(vo: videoOutput, hwdec: videoHwdec, enableHardwareAcceleration: !videoSimple),
    );
    _volume = muted ? 0 : 100;
    _heard = _player.stream.volume.listen((v) {
      _volume = v;
      _hear();
    });
  }

  final Player _player;
  late final VideoController _video;
  late final StreamSubscription<double> _heard;
  double _volume = 100;
  bool _open = false;
  bool _loud = false;

  // Counts a start of sound, once until it goes quiet again. Pausing does not
  // count as quiet, so a pause and play, or a channel change, is not a new start.
  void _hear() {
    final loud = _open && _volume > 0;
    if (loud && !_loud) soundStarts.value++;
    _loud = loud;
  }

  @override
  PlayerState get state => _player.state;
  @override
  PlayerStream get stream => _player.stream;
  @override
  NativePlayer? get mpv => _player.platform is NativePlayer ? _player.platform! as NativePlayer : null;

  // player.open() writes the URL to a temp file for a few seconds, and an Xtream
  // URL holds the password (rule 3). loadfile hands it to libmpv in memory instead.
  @override
  Future<void> open(String url, {Duration? start, double? share}) async {
    final n = mpv;
    if (n == null) return;
    await n.setProperty('start', share != null && share > 0 ? '${(share * 100).toStringAsFixed(1)}%' : (start == null || start == Duration.zero ? 'none' : '${start.inMilliseconds / 1000}'));
    // media_kit only reports playing, paused and the end of a file once its own
    // open or play has run, and loadfile skips both. Without this, a stream says
    // it is paused while it plays, and its end goes unheard, until the first pause.
    n.isPlayingStateChangeAllowed = true;
    if (Platform.isAndroid && !_androidSound) {
      _androidSound = true;
      await androidSound(n);
    }
    await n.command(['loadfile', url, 'replace']);
    await n.setProperty('pause', 'no');
    _open = true;
    _hear();
    if (Platform.isAndroid) unawaited(_reportSound(n, ++_opens));
  }

  bool _androidSound = false;
  int _opens = 0;

  // What the sound is doing a few seconds into a stream, for the log: the
  // owner's Google TV played pictures with no sound (2026-11-11), and this says
  // where it stops. No link or name of the stream is in it (rule 3).
  Future<void> _reportSound(NativePlayer n, int open) async {
    await Future<void>.delayed(const Duration(seconds: 4));
    if (open != _opens || !_open) return;
    // Once more after 15 s, when the stream has settled.
    unawaited(Future<void>.delayed(const Duration(seconds: 11), () async {
      if (open == _opens && _open) {
        vlog.info('picture', 'after 15 s: shown ${await n.getProperty('estimated-vf-fps')} fps, dropped ${await n.getProperty('frame-drop-count')} + ${await n.getProperty('decoder-frame-drop-count')}, a/v ${await n.getProperty('avsync')}');
      }
    }));
    Future<String> read(String k) async {
      try {
        final v = await n.getProperty(k);
        return v.isEmpty ? '-' : v;
      } on Object {
        return '?';
      }
    }

    vlog.info(
      'sound',
      'output ${await read('current-ao')}, track ${await read('aid')}, codec ${await read('audio-codec-name')}, '
          'format ${await read('audio-params/format')} ${await read('audio-params/samplerate')} Hz ${await read('audio-params/channel-count')} ch, '
          'out ${await read('audio-out-params/format')} ${await read('audio-out-params/channel-count')} ch, '
          'volume ${await read('volume')}, mute ${await read('mute')}, Vesper volume ${_volume.round()}',
    );
    // Channels looked slowed down, about 0.75 speed, on the same TV: what the
    // picture is doing, to tell a decoder that can't keep up from a wrong clock.
    vlog.info(
      'picture',
      'decoder ${await read('hwdec-current')}, codec ${await read('video-codec')} ${await read('width')}x${await read('height')}, '
          'file ${await read('container-fps')} fps, shown ${await read('estimated-vf-fps')} fps, screen ${await read('display-fps')} Hz, '
          'dropped ${await read('frame-drop-count')} + ${await read('decoder-frame-drop-count')}, speed ${await read('speed')}, '
          'sync ${await read('video-sync')}, sound speed fix ${await read('audio-speed-correction')}, a/v ${await read('avsync')}',
    );
  }

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> playOrPause() => _player.playOrPause();
  @override
  Future<void> seek(Duration to) => _player.seek(to);
  @override
  Future<void> stop() {
    _open = false;
    _hear();
    return _player.stop();
  }

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);
  @override
  Future<void> setAudioTrack(AudioTrack track) => _player.setAudioTrack(track);
  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) => _player.setSubtitleTrack(track);
  @override
  Future<void> dispose() {
    _open = false;
    unawaited(_heard.cancel());
    return _player.dispose();
  }

  @override
  Widget view({Key? key, BoxFit fit = BoxFit.contain, double? aspectRatio, Color fill = Colors.black, SubtitleViewConfiguration subtitles = const SubtitleViewConfiguration()}) =>
      _MpvView(key: key, controller: _video, fit: fit, aspectRatio: aspectRatio, fill: fill, subtitles: subtitles);
}

/// media_kit's picture. Its subtitles read their style every frame but keep the
/// padding they started with, so a new padding is handed to them here. That
/// moves them on the next frame with nothing asked of the player.
class _MpvView extends StatefulWidget {
  const _MpvView({super.key, required this.controller, required this.fit, required this.aspectRatio, required this.fill, required this.subtitles});
  final VideoController controller;
  final BoxFit fit;
  final double? aspectRatio;
  final Color fill;
  final SubtitleViewConfiguration subtitles;
  @override
  State<_MpvView> createState() => _MpvViewState();
}

class _MpvViewState extends State<_MpvView> {
  final _video = GlobalKey<VideoState>();

  @override
  void didUpdateWidget(_MpvView old) {
    super.didUpdateWidget(old);
    final to = widget.subtitles.padding;
    if (to == old.subtitles.padding) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _video.currentState?.setSubtitleViewPadding(to, duration: Duration.zero);
    });
  }

  @override
  Widget build(BuildContext context) =>
      Video(key: _video, controller: widget.controller, controls: NoVideoControls, fit: widget.fit, aspectRatio: widget.aspectRatio, fill: widget.fill, subtitleViewConfiguration: widget.subtitles);
}

/// Sound and frame dropping on an Android box, set once per player before its first stream.
/// AudioTrack first, then OpenSL ES, and 16-bit samples rather than mpv's
/// float, which some TV boxes take without a sound coming out. Stereo or 5.1
/// as the box offers; passthrough stays off unless chosen in Playback.
Future<void> androidSound(NativePlayer n) async {
  try {
    await n.setProperty('ao', 'audiotrack,opensles,');
    await n.setProperty('audiotrack-pcm-float', 'no');
    await n.setProperty('audio-channels', 'auto-safe');
    // A box whose decoder copies each frame back (mediacodec-copy) fell behind
    // the sound by 1 to 6 seconds, so channels looked slowed down (the owner's
    // Google TV, 2026-11-11: 423 frames dropped in 15 s). Dropping at the
    // decoder as well skips that copy for frames that would be late anyway.
    await n.setProperty('framedrop', 'decoder+vo');
  } on Object catch (e) {
    vlog.info('sound', 'Android sound settings were refused (${e.runtimeType})');
  }
}

/// Smooth motion for a full player: mpv shows each frame at the screen's own
/// beat, nudging the sound a hair to keep step, and blends frames between, so
/// 24 frames on a 60 Hz screen run evenly instead of in small jumps.
Future<void> smoothMotion(NativePlayer n) async {
  try {
    final hz = ui.PlatformDispatcher.instance.displays.map((d) => d.refreshRate).where((r) => r > 20).firstOrNull;
    if (hz != null) await n.setProperty('override-display-fps', hz.toStringAsFixed(3));
    // With -vdrop, should the sound drift off the picture, frames are dropped or
    // shown twice to bring them back together, so the two never part.
    await n.setProperty('video-sync', 'display-resample-vdrop');
    await n.setProperty('video-sync-max-audio-change', '0.05');
    await n.setProperty('interpolation', 'yes');
    await n.setProperty('tscale', 'oversample');
  } on Object {
    // An mpv without these keeps its own timing.
  }
}
