part of 'watch_player.dart';

// What the player draws, and what its keys do. Kept beside the state, which
// holds the timing, so each file stays one thing.

extension _View on _WatchPlayerState {
  // A panel closes first, then full screen, then the player.
  void _escape() {
    if (_panel != WPanel.none) return _closePanel();
    if (_full) {
      unawaited(_fullscreen());
      return;
    }
    _leave();
  }

  // Back on a remote: a panel, then the controls, then the card, then the player.
  void _tvBack() {
    if (_panel != WPanel.none) return _closePanel();
    if (_chrome && !_asking) return _hideControls();
    if (_card) return _cancelNext();
    _leave();
  }

  void _leave() {
    _leaving = true;
    _nextTry++;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      context.go('/watch');
    }
  }

  // Paused or playing again, by a key or by the engine itself. Controls left up
  // through a pause hide again once it plays, however it started.
  void _playingChanged() {
    _armPause();
    if (_d.playing && _chrome && _panel == WPanel.none && !(_hide?.isActive ?? false)) _poke();
  }

  // A double tap detector would hold every click back, so two are counted here.
  void _pictureTap() {
    if (_panel != WPanel.none) return _closePanel();
    final now = DateTime.now();
    final last = _clickAt;
    _clickAt = now;
    _click?.cancel();
    _poke();
    if (last != null && now.difference(last) < _clickWait) {
      _clickAt = null;
      unawaited(_fullscreen());
      return;
    }
    _click = Timer(_clickWait, _toggle);
  }

  void _remote(RemoteAct act, int held) {
    switch (act) {
      case RemoteAct.rewind:
        _seekBy(-holdSeek(held));
      case RemoteAct.forward:
        _seekBy(holdSeek(held));
      case RemoteAct.playPause:
        _toggle();
      case RemoteAct.play:
        if (!_d.playing) _toggle();
      case RemoteAct.pause:
        if (_d.playing) _toggle();
      case RemoteAct.stop:
        _leave();
      case RemoteAct.skipBack:
        if (_prev != null) unawaited(_playPrevious());
      case RemoteAct.skipAhead:
        if (_next != null) unawaited(_playNext());
      case RemoteAct.subtitles:
        _openPanel(WPanel.subtitles);
      case RemoteAct.audio:
        _openPanel(WPanel.audio);
      case RemoteAct.more:
        _showControls();
      default:
        break;
    }
  }

  Widget _view(BuildContext context) {
    final free = _panel == WPanel.none;
    final started = _d.started;
    final line = [?_a.label, ?_a.episodeTitle].join(' · ');
    final note = _note ?? (started ? _d.note : null);
    final next = _next;
    final skip = _skip;
    final screen = Material(
      color: Colors.black,
      child: MouseRegion(
        cursor: _chrome || !started ? MouseCursor.defer : SystemMouseCursors.none,
        // A mouse move puts the pause screen away. Only a press counts as someone watching.
        onHover: (_) {
          _wake();
          _poke();
        },
        child: Listener(
          onPointerDown: (_) => _input(),
          // Dragging the timeline or the volume keeps the controls up.
          onPointerMove: (e) {
            if (e.buttons != 0) _poke();
          },
          onPointerSignal: (e) {
            if (e is PointerScrollEvent && free && !isTv) _volume(e.scrollDelta.dy < 0 ? 5 : -5);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: isTv ? null : _pictureTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                LiveSubtitles(
                  adjust: _tune.look,
                  sample: !started || _d.subtitleId == null,
                  anime: isAnime(_meta ?? _a.meta),
                  view: (look) => _d.view(look, fit: _tune.shape.box),
                ),
                if (!started) WatchLoadingLayer(title: _a.meta.name, background: (_meta ?? _a.meta).background, logo: (_meta ?? _a.meta).logo, line: line.isEmpty ? null : line, status: 'Starting'),
                if (_pauseScreen) _pause(line),
                // A stall mid-play, while the controls and their big key are away.
                if (started && !_pauseScreen && (isTv || !_chrome))
                  Center(
                    child: IgnorePointer(
                      child: WatchStall(on: _d.buffering && _d.playing, size: isTv ? 72 : 64),
                    ),
                  ),
                Padding(
                  padding: isTv ? tvSafe : EdgeInsets.zero,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Paused with the controls up, on a PC: who is in it, at
                      // the left. Under the controls, so its shade never dims them.
                      if (castSideFits && started && _cast.isNotEmpty)
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          child: CastSide(people: _cast, film: _film, shown: !_d.playing && !_d.ended && _chrome && free && !_pauseScreen && !_card && !_failCard && !_asking && !_tune.stats),
                        ),
                      if (started)
                        AnimatedOpacity(
                          opacity: _chrome ? 1 : 0,
                          duration: motion(context, const Duration(milliseconds: 200)),
                          child: ExcludeFocus(
                            excluding: !(_chrome && free),
                            child: IgnorePointer(ignoring: !_chrome, child: _controls(line)),
                          ),
                        )
                      else if (!isTv)
                        Positioned(
                          left: 56,
                          top: 36,
                          child: WRound(Icons.arrow_back_rounded, tip: 'Back (Esc)', size: 42, onTap: _leave),
                        ),
                      // the clock over the film, as set in the player's settings (the owner, 2026-12-23)
                      if (started) PlayerClock(left: () => _d.time.value.duration - _d.time.value.position),
                      if (note != null)
                        Positioned(
                          top: isTv ? 8 : 40,
                          left: 0,
                          right: 0,
                          child: Center(child: NotePill(note)),
                        ),
                      if (_tune.stats && started)
                        Positioned(
                          right: isTv ? 0 : 56,
                          top: isTv ? 70 : 110,
                          child: WatchStatsBox(deck: _d),
                        ),
                      // under an open panel, not on it (the owner, 2026-12-07)
                      if (skip != null && !_pauseScreen && _panel == WPanel.none)
                        Positioned(
                          left: isTv ? 0 : 56,
                          bottom: isTv ? 150 : 180,
                          child: ExcludeFocus(
                            child: SkipCard(label: skip.label, left: 1 - (_d.time.value.position - skip.start).inMilliseconds / skipShowFor.inMilliseconds, onSkip: _skipNow),
                          ),
                        ),
                      if (_card && next != null)
                        Positioned(
                          right: isTv ? 0 : 56,
                          bottom: isTv ? 150 : 180,
                          child: FocusScope(node: _cardScope, child: _upNextCard(next)),
                        ),
                      if (_failCard)
                        FocusScope(
                          node: _cardScope,
                          child: WatchFailCard(onOther: () => _openPanel(WPanel.sources), onBack: _leave),
                        ),
                      if (_asking)
                        FocusScope(
                          node: _cardScope,
                          child: StillWatchingCard(onContinue: _goOn, onStop: _leave),
                        ),
                    ],
                  ),
                ),
                if (!free)
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: GestureDetector(
                      onTap: () {},
                      child: FocusScope(node: _panelScope, child: _panelBody()),
                    ),
                  ),
              ],
            ),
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
          controls: _chrome || _card || _failCard || _asking,
          panel: !free,
          live: false,
          onAct: _remote,
          onDigit: (_) {},
          onOk: () {
            if (!_skipNow()) _showControls();
          },
          onAnyKey: () {
            if (_chrome && free) _poke();
          },
          child: screen,
        ),
      );
    }
    return CallbackShortcuts(
      bindings: _keys(free),
      child: Focus(focusNode: _focus, autofocus: true, child: screen),
    );
  }

  // Vesper's own player keys, so changed keys carry over, then Nuvio's extras.
  Map<ShortcutActivator, VoidCallback> _keys(bool free) {
    void seek(int s) {
      if (free) _seekBy(Duration(seconds: s));
    }

    void volume(double by) {
      if (free) _volume(by);
    }

    return {
      ...keyBindings(_s.keys, {
        Cmd.playPause: _toggle,
        Cmd.closePlayer: _escape,
        Cmd.fullscreen: _fullscreen,
        Cmd.mute: _mute,
        Cmd.back10: () => seek(-10),
        Cmd.forward10: () => seek(10),
        Cmd.subtitles: () => _openPanel(WPanel.subtitles),
        Cmd.volumeUp: () => volume(5),
        Cmd.volumeDown: () => volume(-5),
        Cmd.more: () => _openPanel(WPanel.more),
        Cmd.stats: _tune.toggleStats,
        Cmd.aspect: _tune.nextShape,
        Cmd.popOut: _popOut,
      }),
      const SingleActivator(LogicalKeyboardKey.enter): _skipNow,
      const SingleActivator(LogicalKeyboardKey.numpadEnter): _skipNow,
      const SingleActivator(LogicalKeyboardKey.keyK): _toggle,
      const SingleActivator(LogicalKeyboardKey.keyL): () => seek(10),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () => seek(-1),
      const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () => seek(1),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => volume(5),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () => volume(-5),
      const SingleActivator(LogicalKeyboardKey.keyN, shift: true): () {
        if (_next != null) unawaited(_playNext());
      },
      const SingleActivator(LogicalKeyboardKey.keyP, shift: true): () {
        if (_prev != null) unawaited(_playPrevious());
      },
      // A keyboard's media keys, as a remote's.
      for (final (k, act) in const [
        (LogicalKeyboardKey.mediaPlayPause, RemoteAct.playPause),
        (LogicalKeyboardKey.mediaPlay, RemoteAct.play),
        (LogicalKeyboardKey.mediaPause, RemoteAct.pause),
        (LogicalKeyboardKey.mediaStop, RemoteAct.stop),
        (LogicalKeyboardKey.mediaTrackNext, RemoteAct.skipAhead),
        (LogicalKeyboardKey.mediaTrackPrevious, RemoteAct.skipBack),
      ])
        SingleActivator(k): () => _remote(act, 0),
    };
  }

  Widget _controls(String line) => WatchControls(
    deck: _d,
    title: _a.meta.name,
    line: line.isEmpty ? null : line,
    streamLine: watchStreamLine(_stream, audioCodec: _d.audioTrack?.codec, audioChannels: _d.audioTrack?.channels, audioLang: _d.audioTrack?.lang),
    full: _full,
    now: DateTime.now(),
    playKey: _playKey,
    stalled: _chrome && _d.buffering && _d.playing,
    acts: WatchActs(
      back: _leave,
      toggle: _toggle,
      seekBy: _seekBy,
      seek: _seekTo,
      subtitles: () => _openPanel(WPanel.subtitles),
      audio: () => _openPanel(WPanel.audio),
      sources: () => _openPanel(WPanel.sources),
      volume: (v) => unawaited(_d.setVolume(v)),
      mute: _mute,
      fullscreen: _fullscreen,
      popOut: canPopOut ? _popOut : null,
      more: () => _openPanel(WPanel.more),
      next: _next == null ? null : _playNext,
      previous: _prev == null ? null : _playPrevious,
      episodes: _series ? () => _openPanel(WPanel.episodes) : null,
    ),
  );

  Widget _upNextCard(MetaVideo n) {
    final pick = _nextStreams == null ? null : pickNext(_stream, _nextStreams!);
    return UpNextCard(
      name: [?episodeCode(n), if (n.title.isNotEmpty) n.title].join(' · '),
      line: upNextLine(same: pick?.$2, left: _d.time.value.left, loading: !_nextDone),
      picture: n.thumbnail ?? _a.meta.background,
      onPlay: _playNext,
      onCancel: _cancelNext,
    );
  }

  Widget _panelBody() => switch (_panel) {
    WPanel.sources => SourcesPanel(
      streams: _sources,
      current: _stream,
      onPick: (s) {
        _closePanel();
        if (s.url != _stream.url || _failCard) unawaited(_switch(s));
      },
      onClose: _closePanel,
    ),
    WPanel.episodes => EpisodesPanel(
      meta: _meta,
      current: _a.videoId,
      onPick: _pickEpisode,
      onClose: _closePanel,
      watched: _s.watchedVideos(_a.meta.type, _a.meta.id),
      progress: {
        for (final v in _meta?.videos ?? const <MetaVideo>[])
          if (_s.watchProgress(_a.meta.type, _a.meta.id, videoId: v.id) case final w?) v.id: w.fraction,
      },
    ),
    WPanel.subtitles => SubtitlesPanel(
      anime: isAnime(_meta ?? _a.meta),
      tracks: _d.subtitles,
      current: _d.subtitleId,
      groups: _tracks.groups,
      loading: !_tracks.addonDone,
      wanted: _tracks.wanted,
      onPick: (id) {
        _tracks.pickSubtitle(id);
        _closePanel();
      },
      onAddon: (a) {
        _tracks.pickAddon(a);
        _closePanel();
      },
      onClose: _closePanel,
    ),
    WPanel.audio => TracksPanel(
      title: 'Audio',
      tracks: _d.audio,
      current: _d.audioId,
      empty: 'This stream has one audio track',
      onPick: (id) {
        if (id != null) _tracks.pickAudio(id);
        _closePanel();
      },
      onClose: _closePanel,
    ),
    WPanel.more => MorePanel(
      tune: _tune,
      onClose: _closePanel,
      onSettings: () => _openPanel(WPanel.settings),
      onDownload: isTv || !canDownload(_stream)
          ? null
          : () {
              final m = _meta ?? _a.meta;
              startDownload(context, m, v: m is Meta ? m.videos.where((v) => v.id == _a.videoId).firstOrNull : null, stream: _stream);
            },
    ),
    WPanel.settings => PlayerSettingsPanel(onClose: _closePanel),
    WPanel.none => const SizedBox.shrink(),
  };

  Widget _pause(String line) {
    final m = _meta ?? _a.meta;
    final episode = m is Meta ? m.videos.where((v) => v.id == _a.videoId).firstOrNull : null;
    final cast = _cast.isEmpty || MediaQuery.sizeOf(context).height < pauseCastLeast ? null : PauseCastRow(people: _cast, film: _film);
    return PauseScreen(name: m.name, logo: m.logo, year: yearOf(m.releaseInfo), line: line.isEmpty ? null : line, about: episode?.overview ?? m.description, clock: clockAt(DateTime.now()), below: cast);
  }
}
