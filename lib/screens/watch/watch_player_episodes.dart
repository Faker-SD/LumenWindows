part of 'watch_player.dart';

// Moving between episodes: Up next at the end, Previous and Next by key, and
// a pick from the Episodes panel. Kept apart from the state, which holds the timing.

extension _Episodes on _WatchPlayerState {
  void _onEnded() {
    _save();
    if (_next == null || _nextOff) return _poke();
    if (!_touched) watchQuietEpisodes++;
    if (watchQuietEpisodes < stillWatchingAfter) return unawaited(_playNext());
    _update(() {
      _asking = true;
      _card = false;
    });
    _grabCard();
  }

  void _goOn() {
    watchQuietEpisodes = 0;
    _update(() => _asking = false);
    unawaited(_playNext());
  }

  void _upNext() {
    if (_next == null || _leaving) return;
    final t = _d.time.value;
    // A known scene after the credits: the card waits for the very end.
    final after = _skips.online?.postCredits ?? false;
    final step = upNextAt(t.position, t.duration, chapter: after ? null : chapterAt(_d.chapters, t.position)?.title, creditsAt: _skips.online?.creditsAt);
    if (step != UpNext.wait) unawaited(_fetchNext());
    final show = step == UpNext.show && !_nextOff && !_asking;
    if (show == _card) return;
    _update(() => _card = show);
    if (show) _grabCard();
  }

  /// Looks the next episode's streams up quietly, once.
  Future<void> _fetchNext() => _nextLoad ??= () async {
    try {
      await _s.loadStreams(_a.meta.type, _next!.id, (groups) {
        if (mounted) _update(() => _nextStreams = rankStreams([for (final g in groups) ...g.streams]));
      });
    } catch (_) {}
    if (mounted) {
      _update(() {
        _nextStreams ??= const [];
        _nextDone = true;
      });
    }
  }();

  Future<void> _playNext() async {
    final n = _next;
    if (n == null || _leaving) return;
    final go = ++_nextTry;
    _leaving = true;
    _save();
    await _fetchNext();
    if (!mounted || go != _nextTry) return;
    final list = _nextStreams ?? const [];
    final pick = pickNext(_stream, list);
    if (pick == null) return _toStreams(n);
    _handFull = _full;
    _handVolume = _d.volume;
    _handedOn = true;
    context.pushReplacement(
      '/watch/play',
      extra: WatchPlayArgs(meta: _meta ?? _a.meta, videoId: n.id, stream: pick.$1, label: episodeCode(n), episodeTitle: n.title.isEmpty ? null : n.title, streams: list),
    );
  }

  /// That episode's streams page, to pick one there.
  void _toStreams(MetaVideo v) {
    _leaving = true;
    context.pushReplacement(watchPickPath(_a.meta.type, _a.meta.id, videoId: v.id));
  }

  void _pickEpisode(MetaVideo v) {
    if (v.id == _a.videoId) return _closePanel();
    _save();
    _handVolume = _d.volume;
    _leaving = true;
    // As Play anywhere else: its best stream, or its streams page with autoplay off.
    context.pushReplacement(watchPlayPath(_s, _a.meta.type, _a.meta.id, videoId: v.id));
  }

  void _cancelNext() {
    // A start already waiting for streams stops here too.
    _nextTry++;
    _update(() {
      _nextOff = true;
      _card = false;
      _leaving = false;
    });
    _dropCard();
  }

  /// Back one episode, on the same source when it has it, from its start.
  Future<void> _playPrevious() async {
    final v = _prev;
    if (v == null || _leaving) return;
    final go = ++_nextTry;
    _leaving = true;
    _save();
    _say(watchOpeningPrevious);
    List<WatchStream> list = const [];
    try {
      await _s.loadStreams(_a.meta.type, v.id, (groups) => list = rankStreams([for (final g in groups) ...g.streams]));
    } catch (_) {}
    if (!mounted || go != _nextTry) return;
    final pick = pickNext(_stream, list);
    if (pick == null) return _toStreams(v);
    _handFull = _full;
    _handVolume = _d.volume;
    _handedOn = true;
    context.pushReplacement(
      '/watch/play',
      extra: WatchPlayArgs(meta: _meta ?? _a.meta, videoId: v.id, stream: pick.$1, label: episodeCode(v), episodeTitle: v.title.isEmpty ? null : v.title, streams: list),
    );
  }
}
