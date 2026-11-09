import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart' show SubtitleViewConfiguration;
import 'package:video_player_avplay/video_player.dart' as av;
import 'package:video_player_avplay/video_player_platform_interface.dart' show DisplayMode;

import 'data/player_prefs.dart' show engineAgent;
import 'log.dart';
import 'playback.dart';

/// A Samsung TV's own player, AVPlay. The TV draws the video on a plane of its
/// own beneath the app, and [view] cuts a window through to it.
///
/// It does less than mpv: no live rewind, no cache or stats, and one stream at
/// a time, since a TV has one video plane. Engine sees [mpv] is null and skips
/// those, and the screens say so where it matters.
class TizenPlayback implements Playback {
  TizenPlayback({required bool muted}) : _muted = muted {
    _state = PlayerState(volume: muted ? 0 : 100);
  }

  final bool _muted;
  av.VideoPlayerController? _c;
  late PlayerState _state;
  final _subtitles = ValueNotifier(true);
  bool _gone = false;

  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _volume = StreamController<double>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _track = StreamController<Track>.broadcast();
  final _tracks = StreamController<Tracks>.broadcast();
  final _log = StreamController<PlayerLog>.broadcast();
  final _error = StreamController<String>.broadcast();

  /// Repaints the picture's window when the controller changes.
  final _shown = ValueNotifier<av.VideoPlayerController?>(null);

  @override
  PlayerState get state => _state;

  @override
  late final PlayerStream stream = PlayerStream(
    const Stream.empty(),
    _playing.stream,
    _completed.stream,
    _position.stream,
    _duration.stream,
    _volume.stream,
    const Stream.empty(),
    const Stream.empty(),
    _buffering.stream,
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    _track.stream,
    _tracks.stream,
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    _log.stream,
    _error.stream,
  );

  @override
  NativePlayer? get mpv => null;

  @override
  Future<void> open(String url, {Duration? start, double? share}) async {
    await _close();
    if (_gone) return;
    // The URL can hold a password (rule 3). It goes to the TV's player in
    // memory and is never logged.
    final c = av.VideoPlayerController.network(url, httpHeaders: {'User-Agent': engineAgent});
    _c = c;
    c.addListener(() => _changed(c));
    try {
      await c.initialize();
      if (!identical(_c, c)) return;
      if (_muted || _state.volume == 0) await c.setVolume(0);
      if (start != null && start > Duration.zero) await c.seekTo(start);
      await c.play();
      _shown.value = c;
    } catch (e) {
      vlog.info('player', 'The TV player could not open the stream');
      _error.add('$e');
    }
  }

  void _changed(av.VideoPlayerController c) {
    if (!identical(_c, c) || _gone) return;
    final v = c.value;
    final was = _state;
    _state = was.copyWith(
      playing: v.isPlaying,
      completed: v.isCompleted,
      position: v.position,
      duration: v.duration.end,
      buffering: v.isBuffering,
      tracks: _tracksOf(v.tracks),
    );
    if (was.playing != _state.playing) _playing.add(_state.playing);
    if (was.completed != _state.completed) _completed.add(_state.completed);
    if (was.position != _state.position) _position.add(_state.position);
    if (was.duration != _state.duration) _duration.add(_state.duration);
    if (was.buffering != _state.buffering) _buffering.add(_state.buffering);
    if (was.tracks.audio.length != _state.tracks.audio.length || was.tracks.subtitle.length != _state.tracks.subtitle.length) _tracks.add(_state.tracks);
    final error = v.errorDescription;
    if (error != null) {
      _log.add(PlayerLog(prefix: 'avplay', level: 'error', text: error));
      _error.add(error);
    }
  }

  // Ids stay the TV's own track numbers, so a choice goes straight back to it.
  Tracks _tracksOf(List<av.Track> all) => Tracks(
    audio: [AudioTrack.auto(), AudioTrack.no(), for (final t in all.whereType<av.AudioTrack>()) AudioTrack('${t.trackId}', null, t.language)],
    subtitle: [SubtitleTrack.auto(), SubtitleTrack.no(), for (final t in all.whereType<av.TextTrack>()) SubtitleTrack('${t.trackId}', null, t.language)],
  );

  Future<void> _close() async {
    final c = _c;
    _c = null;
    _shown.value = null;
    if (c != null) await c.dispose();
  }

  @override
  Future<void> play() async => _c?.play();

  @override
  Future<void> playOrPause() async {
    final c = _c;
    if (c == null) return;
    await (c.value.isPlaying ? c.pause() : c.play());
  }

  @override
  Future<void> seek(Duration to) async => _c?.seekTo(to);

  @override
  Future<void> stop() => _close();

  @override
  Future<void> setVolume(double volume) async {
    _state = _state.copyWith(volume: volume);
    _volume.add(volume);
    await _c?.setVolume(volume / 100);
  }

  @override
  Future<void> setAudioTrack(AudioTrack track) => _choose(track.id, av.TrackType.audio, (t) => _state.copyWith(track: _state.track.copyWith(audio: track)));

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    _subtitles.value = track.id != 'no';
    if (_subtitles.value) return _choose(track.id, av.TrackType.text, (t) => _state.copyWith(track: _state.track.copyWith(subtitle: track)));
    _state = _state.copyWith(track: _state.track.copyWith(subtitle: track));
    _track.add(_state.track);
  }

  Future<void> _choose(String id, av.TrackType kind, PlayerState Function(av.Track) next) async {
    final c = _c;
    if (c == null) return;
    final t = c.value.tracks.where((t) => t.trackType == kind && '${t.trackId}' == id).firstOrNull;
    if (t == null) return;
    await c.setTrackSelection(t);
    _state = next(t);
    _track.add(_state.track);
  }

  @override
  Future<void> dispose() async {
    _gone = true;
    await _close();
    for (final s in [_playing, _completed, _position, _duration, _volume, _buffering, _track, _tracks, _log, _error]) {
      await s.close();
    }
    _shown.dispose();
    _subtitles.dispose();
  }

  // The TV fits the picture itself, inside the window. Cover crops, as Fill
  // does with mpv. Subtitles are drawn here, in Vesper's own style.
  @override
  Widget view({Key? key, BoxFit fit = BoxFit.contain, double? aspectRatio, Color fill = Colors.black, SubtitleViewConfiguration subtitles = const SubtitleViewConfiguration()}) => ColoredBox(
    key: key,
    color: fill,
    child: ListenableBuilder(
      listenable: Listenable.merge([_shown, _subtitles]),
      builder: (_, _) {
        final c = _shown.value;
        if (c == null) return const SizedBox.expand();
        unawaited(c.setDisplayMode(fit == BoxFit.cover ? DisplayMode.croppedFull : DisplayMode.letterBox));
        return Stack(
          fit: StackFit.expand,
          children: [
            av.VideoPlayer(c),
            if (_subtitles.value)
              ValueListenableBuilder(
                valueListenable: c,
                builder: (_, v, _) {
                  final text = [for (final t in v.captions.textCaptions ?? const <av.TextCaption>[]) t.text].where((t) => t.isNotEmpty).join('\n');
                  return text.isEmpty
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: subtitles.padding,
                          child: Align(alignment: Alignment.bottomCenter, child: Text(text, textAlign: subtitles.textAlign, style: subtitles.style)),
                        );
                },
              ),
          ],
        );
      },
    ),
  );
}
