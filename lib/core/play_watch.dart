import 'engine.dart';
import 'play_log.dart';

/// Tells [PlayLog] how what a full player plays is doing, from what the engine already says of itself (the owner,
/// 2026-12-25). The engine isn't touched.
class PlayWatch {
  PlayWatch._(this._e, this._kind, this._addon) {
    _e.status.addListener(_look);
    _e.failed.addListener(() {
      if (_mine && _e.failed.value) PlayLog.i.gaveUp();
    });
    final s = _e.player.stream;
    s.buffering.listen((on) {
      _look();
      if (!_mine) return;
      on && _e.player.state.playing ? PlayLog.i.loading() : on ? null : _moving ? PlayLog.i.playing() : null;
    }, onError: (_) {});
    s.position.listen((p) {
      _look();
      if (!_mine) return;
      if ((p - _at).inMilliseconds.abs() > 3000) PlayLog.i.moved();
      if (!_moving && p > Duration.zero && p != _at) {
        _moving = true;
        PlayLog.i.playing();
      }
      _at = p;
    }, onError: (_) {}, onDone: () => _mine ? PlayLog.i.left() : null);
  }

  final Engine _e;
  final String _kind;
  final String Function(String url) _addon;
  String? _url;
  bool _moving = false;
  Duration _at = Duration.zero;

  /// The one whose try [PlayLog] has open: another player's end says nothing of it.
  static PlayWatch? _last;
  bool get _mine => identical(_last, this) && _url != null;

  static final _on = Expando<PlayWatch>();

  /// [e] itself, watched from here on. [addon] names whose a stream is.
  static Engine on(Engine e, {String kind = 'film', String Function(String url)? addon}) {
    _on[e] ??= PlayWatch._(e, kind, addon ?? (_) => '');
    return e;
  }

  void _look() {
    final p = _e.current;
    if (p == null || p.url == _url && identical(_last, this)) return;
    _url = p.url;
    _last = this;
    _moving = false;
    _at = _e.player.state.position;
    PlayLog.i.asked(p.live ? 'channel' : _kind, p.live ? '' : _addon(p.url), p.url);
  }

  /// What it's doing now, for a report: never what is on nor where from.
  static List<String> get lines {
    final w = _last;
    if (w == null) return const [];
    final s = w._e.player.state;
    String codecs(Iterable<String?> l) => {...l.nonNulls}.join(', ');
    return [
      'player: ${s.playing ? 'playing' : 'paused'}${s.buffering ? ', loading' : ''}, ${(s.buffer - s.position).inSeconds} s ahead, ${w._e.reconnects} reconnects',
      'picture: ${codecs(s.tracks.video.map((t) => t.codec))} ${s.width ?? 0}x${s.height ?? 0}',
      'sound: ${codecs(s.tracks.audio.map((t) => t.codec))}',
    ];
  }
}
