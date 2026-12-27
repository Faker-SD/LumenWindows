part of 'addon_play_overlay.dart';

/// A source far shorter than a film or an episode is a clip, a trailer or a "no stream" notice, not it: the next
/// source plays by itself, as on the TV and the phone (the owner, 2026-12-22: a 2-minute 15 trailer played as
/// The Hunger Games). A source picked in Sources plays whatever its length.
extension _ClipCheck on _PlayOverlayState {
  AddonVideo? get _next => _step(1);
  AddonVideo? get _prev => _step(-1);
  bool get _live => liveKind(widget.item.type);

  /// A game that ends is opened again by the engine; ending again soon, its next source plays instead (the owner,
  /// 2026-12-27: it stopped by itself and stayed there).
  StreamSubscription<bool> _watchEnds() {
    final ends = ShortEnds()..began(DateTime.now());
    return widget.engine.player.stream.completed.listen((over) {
      if (!over || !mounted) return;
      final another = ends.ended(DateTime.now());
      vlog.info('player', 'The game\'s stream ended by itself; ${another ? 'another source' : 'opening it again'} (${headersFor(_stream.url).isEmpty ? 'its addon asks for no headers' : 'with its addon\'s headers'})');
      if (another) unawaited(_onFailed(force: true));
    });
  }

  void _checkLength() {
    if (_picked) return;
    final len = widget.engine.player.state.duration;
    if (len <= Duration.zero) return;
    final type = _type;
    final clip = type == 'movie' ? len < const Duration(minutes: 5) : (type == 'series' || type == 'anime') && len < const Duration(seconds: 90);
    if (!clip) return;
    vlog.info('player', 'A source of ${len.inSeconds} s was only a clip; the next one');
    _say('That source was only a short clip. Trying the next one.');
    _began = false;
    unawaited(_onFailed(force: true));
  }
}
