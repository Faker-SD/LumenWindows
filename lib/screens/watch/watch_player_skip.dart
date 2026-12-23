part of 'watch_player.dart';

// Skip intro, recap and credits. Where they are comes from the file's chapter
// names first, then the skip-times list (core/addons/skip_times.dart), then an
// intro learned from the person's own jumps in earlier episodes of the show
// (core/addons/skip_learn.dart). The same card, Enter and OK work for all three.

class _SkipState {
  SkipTimes? online;
  SkipSpot? learned;
  final learner = IntroLearner();
}

extension _Skips on _WatchPlayerState {
  bool get _film => _a.meta.type == 'movie' && _a.videoId == _a.meta.id;

  // Asked once, as the episode or film opens.
  void _loadSkips() {
    if (_series) _skips.learned = _s.learnedIntro(_a.meta.id);
    if (!_series && !_film) return;
    unawaited(
      skipTimesFor(_a.videoId, movie: _film).then((v) {
        if (v == null || !mounted) return;
        _skips.online = v;
        _checkSkip();
      }),
    );
  }

  // The Skip card shows for its first 10 seconds, and again with the controls.
  void _checkSkip() {
    final t = _d.time.value;
    final s = _d.started ? skipFrom(_d.chapters, t.position, t.duration, online: _skips.online, learned: _skips.learned) : null;
    final show = s != null && s != _skipUsed && (t.position - s.start < skipShowFor || _chrome) ? s : null;
    if (show != _skip) _update(() => _skip = show);
  }

  // Pressing Skip seeks straight on the deck, so it never counts as learning.
  bool _skipNow() {
    final s = _skip;
    if (s == null) return false;
    _update(() {
      _skipUsed = s;
      _skip = null;
    });
    unawaited(_d.seek(s.to));
    return true;
  }

  /// A click or drag on the timeline.
  void _seekTo(Duration to) {
    _noteJump(_d.time.value.position, to);
    unawaited(_d.seek(to));
  }

  // A jump the person made, by key or on the timeline, for learning the intro.
  void _noteJump(Duration from, Duration to) {
    if (!_series || !_d.started) return;
    _keepIntro(_skips.learner.seeked(from, to, DateTime.now()));
  }

  // Each second, and as the player closes, a run of jumps that has ended is kept.
  void _settleJumps({bool closing = false}) {
    if (!_series) return;
    _keepIntro(closing ? _skips.learner.finish() : _skips.learner.settle(DateTime.now()));
  }

  void _keepIntro(SkipSpot? s) {
    if (s != null) _s.keepLearnedIntro(_a.meta.id, s);
  }
}

// The sources already looked at for being a clip, per player.
final _clipSeen = Expando<Set<String>>();
// When a clip last gave way: the next source's length isn't trusted for a few seconds (the last one's may linger).
final _clipLeft = Expando<DateTime>();

/// A source far shorter than a film or an episode is a clip (a trailer, a "no stream" notice), and the next one
/// plays by itself, as on the TV and the phone (the owner, 2026-12-22: a 2-minute trailer played as the film).
extension _ShortClip on _WatchPlayerState {
  void _checkClip() {
    final len = _d.time.value.duration, type = _a.meta.type;
    final clip = type == 'movie' ? len < const Duration(minutes: 5) : (type == 'series' || type == 'anime') && len < const Duration(seconds: 90);
    if (!_d.started || len <= Duration.zero || !clip) return;
    final seen = _clipSeen[this] ??= <String>{};
    if (seen.contains(_stream.url ?? '')) return;
    // none other yet (still being found): asked again at the next tick
    final n = nextRanked(_sources, [_stream, ..._tried]);
    if (n == null) return;
    final left = _clipLeft[this];
    if (left != null && DateTime.now().difference(left) < const Duration(seconds: 4)) return;
    seen.add(_stream.url ?? '');
    _clipLeft[this] = DateTime.now();
    _say('That source was only a short clip. Playing the next one.');
    _at = Duration.zero;
    unawaited(_switch(n));
  }
}
