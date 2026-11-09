import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack, SubtitleTrack, Tracks, Track;
import 'package:media_kit_video/media_kit_video.dart' show SubtitleViewConfiguration;

import '../../core/addons/streams.dart';
import '../../core/addons/watch_next.dart';
import '../../core/addons/watch_subtitles.dart' show addonKeyHead;
import '../../core/data/play_data.dart' show StreamStats;
import '../../core/data/player_prefs.dart';
import '../../core/engine.dart';
import '../../core/store.dart';

// What the Movies & Shows player asks of playback, in one place, so the screen
// can be tested with a stand-in. The real one is Vesper's Engine, on libmpv.

/// One audio or subtitle track, by the engine's id.
class WTrack {
  const WTrack(this.id, this.label, {this.lang, this.codec, this.channels, this.title});
  final String id;
  final String label;

  /// The track's own title, such as "English SDH", when it has one.
  final String? title;

  /// The language code the track reports, such as "eng".
  final String? lang;

  /// The engine's codec name, and for audio its channel count.
  final String? codec;
  final int? channels;
}

/// Where playback stands, which changes many times a second.
class WatchTime {
  const WatchTime({this.position = Duration.zero, this.duration = Duration.zero, this.buffered = Duration.zero});
  final Duration position;
  final Duration duration;

  /// How far ahead is loaded, as a position.
  final Duration buffered;

  Duration get left => duration > position ? duration - position : Duration.zero;
}

abstract class WatchDeck extends ChangeNotifier {
  final time = ValueNotifier<WatchTime>(const WatchTime());
  bool playing = false;

  /// The first picture is up, or sound has started.
  bool started = false;

  /// Waiting on the network mid-play. The player shows it only while playing.
  bool buffering = false;

  /// The engine gave up on this stream.
  bool failed = false;
  bool ended = false;
  double volume = 100;
  List<WTrack> audio = const [];
  List<WTrack> subtitles = const [];
  String? audioId;

  /// Null while subtitles are off.
  String? subtitleId;
  List<WatchChapter> chapters = const [];

  /// A short line from the engine, such as Reconnecting. Never a link.
  String? note;

  /// Called when the engine is about to give up on the stream, so the player
  /// can try another one instead.
  Future<void> Function()? stuck;

  /// Opens [s] from [from], in one open: no seek after.
  Future<void> open(WatchStream s, String title, {Duration? from});
  Future<void> togglePlay();
  Future<void> seek(Duration to);
  Future<void> setVolume(double v);
  Future<void> setAudio(String id);
  Future<void> setSubtitle(String? id);

  /// Loads an addon's subtitle file and turns it on. [key] names it among the
  /// tracks afterwards, as [subtitleId]. The link is never kept or logged.
  Future<void> addSubtitle(String key, String url, {String? language});
  Future<void> setSpeed(double v);
  Future<void> setSubtitleDelay(Duration d);
  Future<void> setAudioDelay(Duration d);

  /// Softens loud scenes and lifts quiet speech, on Dolby sound.
  Future<void> setNight(bool on);
  Future<StreamStats> stats();
  Widget view(SubtitleViewConfiguration subtitles, {BoxFit fit = BoxFit.contain});

  /// The audio track playing.
  WTrack? get audioTrack => audio.where((t) => t.id == audioId).firstOrNull;

  Future<void> seekBy(Duration d) {
    final t = time.value;
    final to = t.position + d;
    return seek(to < Duration.zero ? Duration.zero : (t.duration > Duration.zero && to > t.duration ? t.duration : to));
  }

  @override
  void dispose() {
    time.dispose();
    super.dispose();
  }
}

/// The engine every Vesper player uses. Its status line only ever says
/// "Opening a title": the link holds the person's debrid key.
class EngineDeck extends WatchDeck {
  factory EngineDeck(Store s) => EngineDeck.bare(s.playerPrefs, BufferSize.named(s.pref('player.buffer')));

  /// With the Playback page given, for the pop-out window, which has no database.
  factory EngineDeck.bare(PlayerPrefs prefs, BufferSize buffer) {
    final d = EngineDeck._(Engine(), true);
    final e = d._e
      ..prefs = prefs
      ..setBuffer(buffer);
    // The engine asks for another stream after two tries on this one. The
    // player opens it itself, so the place is kept, and the engine stands down
    // because a new stream is playing.
    e.fallback = () async {
      await d.stuck?.call();
      return null;
    };
    return d;
  }

  /// Over an engine our movies player owns, for this module's subtitles
  /// (watch_our_subs.dart): it reads and sets tracks, and never closes [e].
  EngineDeck.over(Engine e) : this._(e, false);

  EngineDeck._(this._e, this._owns) {
    _e.failed.addListener(_failed);
    _e.status.addListener(_status);
    final st = _e.player.stream;
    _subs.addAll([
      st.position.listen((p) {
        _time(position: p);
        if (p > Duration.zero) _start();
      }),
      st.duration.listen((d) {
        _time(duration: d);
        if (d > Duration.zero) unawaited(_readChapters());
      }),
      st.buffer.listen((b) => _time(buffered: b)),
      st.width.listen((w) {
        if ((w ?? 0) > 0) _start();
      }),
      st.playing.listen((v) => _set(() => playing = v)),
      st.buffering.listen((v) => _set(() => buffering = v)),
      st.completed.listen((v) => _set(() => ended = v)),
      st.volume.listen((v) => _set(() => volume = v)),
      st.tracks.listen(_tracks),
      st.track.listen(_track),
    ]);
  }

  final Engine _e;
  final bool _owns;
  final _subs = <StreamSubscription<dynamic>>[];
  var _audio = <String, AudioTrack>{};
  var _subtitle = <String, SubtitleTrack>{};
  // Addon subtitles loaded into this file, by their key.
  var _added = <String, SubtitleTrack>{};
  bool _gone = false;

  void _set(VoidCallback f) {
    if (_gone) return;
    f();
    notifyListeners();
  }

  void _time({Duration? position, Duration? duration, Duration? buffered}) {
    if (_gone) return;
    final t = time.value;
    time.value = WatchTime(position: position ?? t.position, duration: duration ?? t.duration, buffered: buffered ?? t.buffered);
  }

  void _start() {
    if (!started) _set(() => started = true);
  }

  void _failed() => _set(() => failed = _e.failed.value);

  void _status() {
    final s = _e.status.value;
    _set(() => note = s == 'Opening' ? null : s);
  }

  void _tracks(Tracks t) {
    bool real(String id) => id != 'auto' && id != 'no';
    // An addon's file shows up as a track named by its key.
    bool added(SubtitleTrack s) => s.title?.startsWith(addonKeyHead) ?? false;
    _audio = {
      for (final a in t.audio)
        if (real(a.id)) a.id: a,
    };
    _subtitle = {
      for (final s in t.subtitle)
        if (real(s.id) && !s.uri && !added(s)) s.id: s,
    };
    _added = {
      ..._added,
      for (final s in t.subtitle)
        if (real(s.id) && !s.uri && added(s)) s.title!: s,
    };
    _set(() {
      audio = [for (final a in _audio.values) WTrack(a.id, _label(a.id, a.title, a.language), lang: a.language, codec: a.codec, channels: a.channelscount)];
      subtitles = [for (final s in _subtitle.values) WTrack(s.id, _label(s.id, s.title, s.language), lang: s.language, codec: s.codec, title: s.title)];
    });
  }

  void _track(Track t) => _set(() {
    audioId = t.audio.id;
    final s = t.subtitle;
    subtitleId = s.id == 'no' ? null : ((s.title?.startsWith(addonKeyHead) ?? false) ? s.title : s.id);
  });

  static String _label(String id, String? title, String? language) {
    final s = [?title, ?language].join(' · ');
    return s.isEmpty ? 'Track $id' : s;
  }

  Future<void> _readChapters() async {
    final n = _e.player.mpv;
    if (n == null) return;
    try {
      final cs = parseChapters(await n.getProperty('chapter-list'));
      _set(() => chapters = cs);
    } catch (_) {}
  }

  @override
  Future<void> open(WatchStream s, String title, {Duration? from}) async {
    final url = s.url;
    if (url != null) await openLink(url, s.headers, title, from: from);
  }

  /// [open], with the link and headers as they are. The link is never kept or logged.
  Future<void> openLink(String url, Map<String, String> headers, String title, {Duration? from}) async {
    _set(() {
      started = false;
      failed = false;
      ended = false;
      chapters = const [];
      buffering = false;
    });
    // Files added to the last stream went with it.
    _added = {};
    // Headers the addon asks for. mpv splits this list on commas.
    final n = _e.player.mpv;
    if (n != null) {
      final fields = [
        for (final h in headers.entries)
          if (!h.key.contains(',') && !h.value.contains(',')) '${h.key}: ${h.value}',
      ].join(',');
      try {
        await n.setProperty('http-header-fields', fields);
      } catch (_) {}
    }
    await _e.play(Playable(url, false, title), from: from == null || from <= Duration.zero ? null : from);
  }

  @override
  Future<void> togglePlay() => _e.togglePlay();
  @override
  Future<void> seek(Duration to) => _e.player.seek(to);
  @override
  Future<void> setVolume(double v) => _e.player.setVolume(v.clamp(0, 100));
  @override
  Future<void> setAudio(String id) async {
    final t = _audio[id];
    if (t != null) await _e.player.setAudioTrack(t);
  }

  @override
  Future<void> setSubtitle(String? id) async {
    final t = id == null ? SubtitleTrack.no() : _subtitle[id] ?? _added[id];
    if (t != null) await _e.player.setSubtitleTrack(t);
  }

  @override
  Future<void> addSubtitle(String key, String url, {String? language}) => _e.player.setSubtitleTrack(_added[key] ?? SubtitleTrack.uri(url, title: key, language: language));

  // These go to mpv itself, and stay for the next stream this player opens.
  Future<void> _mpv(String name, String value) async {
    try {
      await _e.player.mpv?.setProperty(name, value);
    } catch (_) {}
  }

  @override
  Future<void> setSpeed(double v) => _mpv('speed', '$v');
  @override
  Future<void> setSubtitleDelay(Duration d) => _mpv('sub-delay', '${d.inMilliseconds / 1000}');
  @override
  Future<void> setAudioDelay(Duration d) => _mpv('audio-delay', '${d.inMilliseconds / 1000}');

  // This build of mpv has no compressor filter, so night mode is the Dolby
  // decoder's own range compression. It applies when the decoder starts, so the
  // audio track goes off and on again.
  @override
  Future<void> setNight(bool on) async {
    await _mpv('ad-lavc-ac3drc', on ? '1' : '0');
    final id = audioId;
    if (id == null || id == 'no' || id == 'auto') return;
    await _mpv('aid', 'no');
    await _mpv('aid', id);
  }

  @override
  Future<StreamStats> stats() => _e.stats();

  @override
  Widget view(SubtitleViewConfiguration subtitles, {BoxFit fit = BoxFit.contain}) => _e.player.view(fit: fit, subtitles: subtitles);

  @override
  void dispose() {
    _gone = true;
    _e.failed.removeListener(_failed);
    _e.status.removeListener(_status);
    for (final s in _subs) {
      s.cancel();
    }
    if (_owns) {
      _e.fallback = null;
      unawaited(_e.dispose());
    }
    super.dispose();
  }
}
