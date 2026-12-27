import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/addons/stream_headers.dart' show sendHeaders;
import '../../core/addons/watch_subtitles.dart' show chooseAudio;
import '../../core/data/player_prefs.dart' show ContentLanguage, engineAgent;
import '../../core/device.dart';
import '../../core/playback.dart';

// The player behind a hover card's preview. Split from watch_preview.dart,
// which decides what it plays. The link holds the person's debrid key, so it
// goes straight to mpv in memory and is never logged, kept or shown.

/// What plays a preview. Tests put a stand-in here, since the real one needs libmpv.
PreviewDeck Function() makePreviewDeck = MpvPreviewDeck.new;

/// The player behind a preview.
abstract class PreviewDeck {
  /// True once a picture is moving on screen.
  ValueListenable<bool> get showing;

  /// Opens [url] [at] a share of its length, in [language] when the file has it. The link is
  /// never logged.
  /// [audio]: a sound track of its own beside the picture (a YouTube trailer's, which comes apart).
  Future<void> open(String url, double at, {ContentLanguage? language, String? audio});

  /// Hears that what played came to its end.
  VoidCallback? onEnd;

  /// Stops and lets the stream go.
  Future<void> stop();
  Future<void> setSound(bool on);
  Future<void> dispose();

  /// The picture, to cover its box.
  Widget view();
}

/// libmpv, with a small buffer, no subtitles and the main player's decoding.
/// The audio language is asked for before the file opens, and its track
/// turned on once the tracks are known, the way the full player does.
class MpvPreviewDeck implements PreviewDeck {
  MpvPreviewDeck() : _p = Playback(muted: true, tile: true, forwardBytes: budget.tileForwardMb * 1048576) {
    _ready = _setup();
    _subs.addAll([
      _p.stream.width.listen((w) {
        _wide = (w ?? 0) > 0;
        _look();
      }),
      _p.stream.position.listen((at) {
        _moving = at > Duration.zero;
        _look();
      }),
      _p.stream.completed.listen((over) {
        if (over && _showing.value) onEnd?.call();
      }),
      _p.stream.tracks.listen((t) => unawaited(_pickAudio([for (final a in t.audio) (a.id, a.language)]))),
    ]);
  }

  final Playback _p;

  @override
  VoidCallback? onEnd;
  final _showing = ValueNotifier(false);
  final _subs = <StreamSubscription<Object?>>[];
  late final Future<void> _ready;
  bool _open = false, _wide = false, _moving = false;
  ContentLanguage? _want;
  bool _picked = false;

  @override
  ValueListenable<bool> get showing => _showing;

  void _look() => _showing.value = _open && _wide && _moving;

  Future<void> _setup() async {
    final n = _p.mpv;
    if (n == null) return;
    final props = {
      'sid': 'no',
      'sub-auto': 'no',
      'user-agent': engineAgent,
      'cache': 'yes',
      'cache-secs': '20',
      // As the main player: in memory, and a short look at the file before it plays.
      'cache-on-disk': 'no',
      'demuxer-lavf-analyzeduration': '2',
      'demuxer-max-bytes': '${budget.tileForwardMb * 1048576}',
      'demuxer-max-back-bytes': '${budget.tileBackMb * 1048576}',
      'audio-spdif': '',
      'hr-seek': 'no',
    };
    for (final e in props.entries) {
      // One option this build refuses must not stop a preview.
      try {
        await n.setProperty(e.key, e.value);
      } catch (_) {}
    }
  }

  // mpv takes its language list as codes, two and three letters.
  static String _codes(ContentLanguage? l) => l == null ? '' : {l.code, ...l.tags.where((t) => t.length == 3)}.join(',');

  // Once per file: the first track in the wanted language, unless mpv already
  // took it from the language list.
  Future<void> _pickAudio(List<(String, String?)> tracks) async {
    final want = _want;
    final real = [
      for (final t in tracks)
        if (t.$1 != 'auto' && t.$1 != 'no') t,
    ];
    if (!_open || _picked || want == null || real.isEmpty) return;
    _picked = true;
    final id = chooseAudio(real, show: want.code);
    final n = _p.mpv;
    if (id == null || n == null) return;
    try {
      if (await n.getProperty('current-tracks/audio/id') == id) return;
      await n.setProperty('aid', id);
    } catch (_) {}
  }

  @override
  Future<void> open(String url, double at, {ContentLanguage? language, String? audio}) async {
    await _ready;
    _wide = _moving = _picked = false;
    _want = language;
    _open = true;
    _look();
    final n = _p.mpv;
    if (n != null) {
      try {
        await n.setProperty('alang', _codes(language));
      } catch (_) {}
      // a trailer's sound, so the speaker on the card can turn it on (the owner, 2026-12-03)
      try {
        await n.setProperty('audio-files', audio ?? '');
      } catch (_) {}
    }
    try {
      await sendHeaders(n, url);
    } on Object {
      // opened without them
    }
    await _p.open(url, share: at);
  }

  @override
  Future<void> stop() async {
    _open = false;
    _look();
    await _p.stop();
  }

  @override
  Future<void> setSound(bool on) => _p.setVolume(on ? 100 : 0);

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _showing.dispose();
    await _p.dispose();
  }

  @override
  Widget view() => _p.view(fit: BoxFit.cover, fill: Colors.transparent);
}
