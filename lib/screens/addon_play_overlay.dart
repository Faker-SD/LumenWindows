import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/addons/stream_headers.dart';
import '../core/data/our_addons.dart';
import '../core/data/addon_watch.dart';
import '../core/data/play_extras_data.dart';
import '../core/data/player_prefs.dart' show subtitleLanguagePref;
import '../core/data/title_more_data.dart';
import '../core/data/watch_progress_data.dart';
import '../core/device.dart';
import '../core/engine.dart';
import '../core/log.dart' show vlog;
import '../core/sources/skip_segments.dart';
import '../core/sources/stremio.dart';
import '../core/sources/tmdb_more.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import 'addon_player_sheets.dart' show addonSubtitleTitles, languageName;
import 'addon_multi_keys.dart' show MultiStart, openAddonMulti, liveKind;
import 'addon_streams_board.dart';
import 'addon_play_loading.dart';
import 'game_addon_preview.dart' show addonPlaysFull;
part 'addon_play_clip.dart'; // a source that's only a clip gives way

/// Over Vesper's own player while a film or episode from the addons plays.
/// It never takes the pointer from the player except on its own keys:
/// - Sources: the other streams for what is playing, to switch to.
/// - Episodes (series): the season beside the picture.
/// - Skip Intro, Recap or Credits while those play (IntroDB, AniSkip).
/// - The next episode's card near the end, with a countdown; and after a few
///   in a row with no press, Are you still watching.
/// - For a film, More like this near its end.
/// - The title's details while paused.
/// - Subtitles from the addons, added to the player's own subtitle list.
class PlayOverlay extends StatefulWidget {
  const PlayOverlay({super.key, required this.engine, required this.store, required this.item, required this.kind, required this.stream, required this.titleOf, this.video, this.onTmdb, this.panel, this.pills = true, this.onNow, this.addonSubs = true, this.findNext, this.partsOut, this.pauseExtra, this.pauseSide, this.nextByAddon = false});

  /// Opens Sources or Episodes from outside, such as the player's own keys;
  /// 'next' plays the next episode.
  final ValueNotifier<String?>? panel;

  /// Its own Sources and Episodes keys at the top, when the player has none.
  final bool pills;

  /// The stream or episode changed, for the player's title line.
  final void Function(AddonStream stream, AddonVideo? video)? onNow;
  final bool addonSubs; // False when Movies & Shows' subtitles are in use.
  /// Movies & Shows finds an episode's stream itself: the same source as now, else its best.
  final Future<AddonStream?> Function(AddonVideo v, AddonStream now)? findNext;
  /// Hears the intro, recap and credits times, for the player's bar.
  final ValueNotifier<List<SkipPart>>? partsOut;
  /// More under the details while paused: the cast, from Movies & Shows.
  final Widget Function(AddonVideo? v)? pauseExtra;
  /// The cast down the left the moment it pauses, before the details come.
  final Widget Function(AddonVideo? v)? pauseSide;
  /// A failed source gives way to the next addon's first stream, in list order.
  final bool nextByAddon;
  final Engine engine;
  final Store store;
  final AddonItem item;
  final String kind;
  final AddonStream stream;
  final AddonVideo? video;
  final String Function(AddonVideo v) titleOf;

  /// A More like this title was pressed: the player closes and it opens.
  final void Function(TmdbTitle t)? onTmdb;
  @override
  State<PlayOverlay> createState() => _PlayOverlayState();
}

class _PlayOverlayState extends State<PlayOverlay> {
  late AddonVideo? _video = widget.video;
  late AddonStream _stream = widget.stream;
  StreamSubscription<Duration>? _pos;
  StreamSubscription<bool>? _playing, _over;

  // What the bottom right shows: next episode, More like this.
  bool _near = false;
  bool _dismissed = false;
  int _left = 10;
  Timer? _tick;
  List<TmdbTitle> _more = const [];

  // Panels and keys.
  late final ValueNotifier<String?> _panelN = widget.panel ?? ValueNotifier<String?>(null);
  String? get _panel => _panelN.value;
  set _panel(String? v) => _panelN.value = v;

  void _panelChanged() {
    if (!mounted) return;
    if (_panelN.value == 'next' || _panelN.value == 'prev') {
      final n = _panelN.value == 'next' ? _next : _prev;
      _panelN.value = null;
      if (n != null) unawaited(_playEpisode(n));
      return;
    }
    setState(() {});
  }
  bool _awake = true;
  Timer? _sleep;
  String? _note;

  List<SkipPart> _parts = const [];
  SkipPart? _in;
  final _skipped = <SkipPart>{};

  bool _paused = false;
  Timer? _pauseWait;
  bool _showPause = false;
  int _inRow = 0;
  bool _ask = false;
  AddonVideo? _askNext, _switching; // _switching: another episode opening, its loading screen up // asked at the very end, then played (the owner, 2026-12-23: asked at the credits, replayed the same)

  bool _subsAdded = false;
  DateTime? _playingSince;
  Duration? _firstPos;
  bool _began = false;

  // A source that fails, or shows nothing for 20 seconds, gives way to the next.
  final _tried = <String>{};
  Timer? _startWait;

  Store get _s => widget.store;
  bool get _series => _video != null;
  String get _type => kindOf(widget.item.type) == widget.item.type ? widget.item.type : widget.kind;

  // In order, season by season, specials last (the owner, 2026-12-23: Previous went far back).
  List<AddonVideo> get _order => [...widget.item.videos]..sort((a, b) => a.season != b.season ? (a.season == 0 ? 1 : b.season == 0 ? -1 : a.season - b.season) : a.episode - b.episode);
  AddonVideo? _step(int by) {
    final all = _order, i = _video == null ? -1 : all.indexWhere((x) => x.id == _video!.id);
    return i >= 0 && i + by >= 0 && i + by < all.length ? all[i + by] : null;
  }

  @override
  void initState() {
    super.initState();
    _panelN.addListener(_panelChanged);
    _pos = widget.engine.player.stream.position.listen(_moved); if (_live) _over = _watchEnds();
    _playing = widget.engine.player.stream.playing.listen(_playChanged);
    widget.engine.failed.addListener(_onFailed);
    _started();
    _poke();
    if (!_series && _s.filmRecommendations) {
      unawaited(_s.titleExtras(widget.item.id, series: false).then((x) {
        if (mounted) setState(() => _more = (x.extras?.similar ?? const <TmdbTitle>[]).take(4).toList());
      }));
    }
  }

  // A new film or episode began: its skip times, and its subtitles to add.
  void _started() {
    _tried.add(_stream.url);
    _startWait?.cancel();
    // The owner's rule (2026-11-09): a source gets 8 s to start, then the next
    // ready one; after two that failed, the Sources list opens to pick from,
    // and one picked there gets 12 s before the list opens again.
    _firstPos = null;
    _began = false;
    _startWait = Timer(Duration(seconds: _picked ? 12 : 8), () => mounted && !_began ? _onFailed(force: true) : null);
    _subsAdded = false;
    _playingSince = null;
    _skipped.clear();
    _parts = const [];
    widget.partsOut?.value = const [];
    _s.keepLastLink(_video?.id ?? widget.item.id, _stream);
    unawaited(_s.skipParts(widget.item.id, season: _video?.season, episode: _video?.episode).then((p) {
      if (mounted) setState(() => _parts = p);
      widget.partsOut?.value = p;
    }));
  }

  // A Dolby Vision copy with no ordinary picture underneath (profile 5) shows pink and green: mpv's matrix
  // "dolbyvision", or the file's own profile (the matrix can read BT.2020 with the graphics card decoding), asked
  // again a moment later; such a copy gives way to the next source (2026-11-10, 2026-11-11).
  Future<void> _checkColors({int round = 0}) async {
    final mpv = widget.engine.player.mpv;
    if (mpv == null) return;
    String? read(Object? v) => v?.toString().trim().toLowerCase();
    final matrix = read(await mpv.getProperty('video-params/colormatrix'));
    final profile = read(await mpv.getProperty('current-tracks/video/dolby-vision-profile'));
    if (!mounted) return;
    vlog.info('player', 'Picture colors: ${matrix ?? 'not known yet'}, Dolby Vision profile ${profile == null || profile.isEmpty ? 'none' : profile}');
    if (matrix == null && round < 3) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (mounted) return _checkColors(round: round + 1);
      return;
    }
    if (!isDolbyVisionOnly(matrix: matrix, profile: profile)) return;
    _say('This copy is Dolby Vision only, which shows wrong colors here. Trying another source.');
    _began = false;
    _picked = false;
    await _onFailed(force: true);
  }

  Future<void> _onFailed({bool force = false}) async {
    if (!mounted || (!force && !widget.engine.failed.value)) return;
    _startWait?.cancel();
    final st = _picked || _autoTries >= 2 ? null : await _s.nextStream(_type, _video?.id ?? widget.item.id, _tried, byAddon: widget.nextByAddon);
    if (!mounted) return;
    if (st == null) {
      _say('That source did not play. Pick another one.');
      return setState(() => _panel = 'sources');
    }
    _autoTries++;
    _say('That source did not play. Trying the next one.');
    _switchTo(st, picked: false);
  }

  int _autoTries = 0; bool _picked = false;

  Future<void> _addSubtitles() async {
    final mpv = widget.engine.player.mpv;
    if (mpv == null) return;
    final pref = _s.pref(subtitleLanguagePref);
    final langs = {if (pref != null && pref != 'auto') ...{pref, threeLetter(pref)}, 'en', 'eng'};
    final subs = [..._stream.subtitles, ...await _s.addonSubtitlesFor(_type, _video?.id ?? widget.item.id, langs, stream: _stream)];
    final per = <String, int>{};
    for (final (n, x) in subs.indexed) {
      try {
        final file = await localSubtitle(x.url, n); // Fetched here: the player never waits on the network.
        // Named by language and number, with where it came from, not the file's long name.
        final lang = languageName(x.lang);
        final i = per[lang] = (per[lang] ?? 0) + 1;
        final from = x.label.length <= 24 && !x.label.contains('|') ? x.label : '';
        final name = '$lang $i${from.isEmpty ? '' : ' · $from'}';
        if (file == null || !mounted) continue;
        addonSubtitleTitles.add(name);
        await mpv.command(['sub-add', file, 'auto', name, x.lang]);
      } on Object {
        // One bad file does not stop the rest.
      }
    }
  }

  void _moved(Duration pos) {
    _firstPos ??= pos;
    if (!_began && (pos - _firstPos!).abs() > const Duration(milliseconds: 500)) {
      _began = true;
      if (_switching != null) setState(() => _switching = null);
      unawaited(_checkColors()); _checkLength();
      _autoTries = 0;
      _picked = false;
    }
    // Moving, so not paused, whatever the player said.
    if (_showPause) setState(() => _showPause = false);
    final dur = widget.engine.player.state.duration;
    if (_askNext != null && !_ask && dur > Duration.zero && dur - pos <= const Duration(seconds: 2)) { if (widget.engine.player.state.playing) unawaited(widget.engine.player.playOrPause()); setState(() => _ask = true); }
    if (pos > Duration.zero) _playingSince ??= DateTime.now(); // Subtitles wait 6 s, not to slow the start.
    if (widget.addonSubs && dur > Duration.zero && !_subsAdded && DateTime.now().difference(_playingSince ?? DateTime.now()).inSeconds >= 6) {
      _subsAdded = true;
      unawaited(_addSubtitles());
    }
    final at = pos.inMilliseconds / 1000;
    // Skip keys while inside a part; skipped by themselves when set to.
    final inside = _parts.where((p) => at >= p.start && at < p.end - 1).firstOrNull;
    if (inside != _in) setState(() => _in = inside);
    if (inside != null && _s.autoSkips(inside.kind) && _skipped.add(inside)) _skip(inside);
    if (dur.inSeconds < 300) return;
    final left = dur - pos;
    final credits = _parts.where((p) => p.kind == 'credits').firstOrNull;
    final near = _s.nextWhen == 'percent' ? pos.inMilliseconds / dur.inMilliseconds >= _s.nextPercent / 100 : left.inSeconds <= _s.nextSeconds;
    final nearEnd = near || (credits != null && at >= credits.start);
    final offer = _series ? _next != null : _more.isNotEmpty;
    if (nearEnd && offer && !_near && !_dismissed && _askNext == null) {
      setState(() {
        _near = true;
        _left = 10;
      });
      _tick?.cancel();
      if (_series && _s.autoNextEpisode) {
        _tick = Timer.periodic(const Duration(seconds: 1), (t) {
          if (!mounted) return t.cancel();
          if (_left <= 1) {
            t.cancel();
            final n = _next;
            if (n != null) unawaited(_playEpisode(n, byItself: true));
          } else {
            setState(() => _left--);
          }
        });
      }
    } else if (!nearEnd && _near) {
      _tick?.cancel();
      setState(() => _near = false);
    }
  }

  void _playChanged(bool on) {
    if (_paused != !on && widget.pauseSide != null) setState(() {});
    _paused = !on;
    _pauseWait?.cancel();
    if (on) {
      if (_showPause) setState(() => _showPause = false);
    } else if (_s.pauseDetails) {
      _pauseWait = Timer(const Duration(seconds: 5), () async {
        // Only when mpv itself is paused: the player can think so while it plays.
        final p = await widget.engine.player.mpv?.getProperty('pause');
        if (mounted && _paused && p != 'no') setState(() => _showPause = true);
      });
    }
  }

  void _skip(SkipPart p) {
    _skipped.add(p);
    unawaited(widget.engine.player.seek(Duration(milliseconds: (p.end * 1000).round())));
    setState(() => _in = null);
  }

  // The keys show while the pointer moves, and hide a few seconds after.
  void _poke() {
    _inRow = 0;
    _sleep?.cancel();
    if (!_awake) setState(() => _awake = true);
    _sleep = Timer(const Duration(seconds: 4), () {
      if (mounted && _panel == null) setState(() => _awake = false);
    });
  }

  void _say(String? t) {
    setState(() { _note = t; _switching = null; });
    if (t != null) {
      Timer(const Duration(seconds: 4), () {
        if (mounted && _note == t) setState(() => _note = null);
      });
    }
  }

  Future<void> _playEpisode(AddonVideo v, {bool byItself = false}) async {
    _autoTries = 0;
    _picked = false;
    _tick?.cancel();
    // Several in a row with no press: ask before going on.
    if (byItself) {
      _inRow++;
      final most = _s.stillWatchingAfter;
      if (most > 0 && _inRow >= most) {
        setState(() => _near = false);
        _askNext = v; // the question waits for the episode's end (_moved)
        return;
      }
    }
    if (widget.engine.player.state.playing) unawaited(widget.engine.player.playOrPause());
    setState(() { _near = false; _panel = null; _switching = v; });
    final find = widget.findNext;
    var st = find != null ? await find(v, _stream) : _s.lastLink(v.id) ?? await _s.findAndPick(_type, v.id, binge: _stream.binge, addon: _stream.addon);
    if (st != null && st.url == _stream.url && mounted) st = await _s.findAndPick(_type, v.id, addon: _stream.addon);
    if (!mounted) return;
    // never the link just played: that is the same episode again (the owner, 2026-12-23)
    if (st == null || st.url == _stream.url) return _say('No stream found for S${v.season} E${v.episode}.');
    final now = Playable(st.url, false, widget.titleOf(v));
    unawaited(playAddon(widget.engine, now, from: _s.addonResumeAt(widget.item.id, v.id)));
    _s.followAddonPlay(widget.engine, now, widget.item, widget.kind, v);
    setState(() {
      _video = v;
      _stream = st!;
      _dismissed = false;
      _note = null;
    });
    widget.onNow?.call(st, v);
    _started();
  }

  // Another stream of what is playing, from where it is.
  void _switchTo(AddonStream st, {bool picked = true}) {
    _picked = picked;
    if (picked) _panel = null;
    final at = _live ? Duration.zero : widget.engine.player.state.position;
    final v = _video;
    final now = Playable(st.url, _live, v == null ? widget.item.name : widget.titleOf(v));
    unawaited(playAddon(widget.engine, now, from: _live ? null : at));
    // Should the new source open at its start, it is taken to the same place once its length is known.
    if (at > const Duration(seconds: 10)) {
      StreamSubscription<Duration>? once;
      once = widget.engine.player.stream.duration.listen((d) {
        if (d <= Duration.zero) return;
        unawaited(once?.cancel());
        if (widget.engine.current == now && widget.engine.player.state.position < at - const Duration(seconds: 5)) unawaited(widget.engine.player.seek(at));
      });
      Timer(const Duration(seconds: 30), () => unawaited(once?.cancel()));
    }
    _s.followAddonPlay(widget.engine, now, widget.item, widget.kind, v);
    setState(() {
      _stream = st;
      _panel = null;
    });
    widget.onNow?.call(st, v); if (_live) addonPlaysFull(widget.item.id, st.url);
    _started();
  }

  @override
  void dispose() {
    _panelN.removeListener(_panelChanged);
    _pos?.cancel(); unawaited(_over?.cancel());
    _playing?.cancel();
    widget.engine.failed.removeListener(_onFailed);
    _startWait?.cancel();
    _tick?.cancel();
    _sleep?.cancel();
    _pauseWait?.cancel();
    super.dispose();
  }

  Widget _pill(String label, IconData icon, VoidCallback onTap, {bool light = false}) => Material(
    color: light ? Colors.white : Colors.black.withValues(alpha: 0.6),
    borderRadius: BorderRadius.circular(22),
    child: InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: light ? Colors.black : Colors.white, size: 20), const SizedBox(width: 8), Text(label, style: ts(15, w: FontWeight.w600, c: light ? Colors.black : Colors.white))]),
      ),
    ),
  );

  // On a TV the remote goes straight into a side panel as it opens.
  Widget _side(String title, Widget body) => Positioned(
    top: 0,
    bottom: 0,
    right: 0,
    width: 440,
    child: FocusScope(
      autofocus: isTv,
      child: Material(
      color: Ink0.solid.withValues(alpha: 0.95),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 8, 8),
            child: Row(children: [Expanded(child: Text(title, style: ts(22, w: FontWeight.w700))), IconButton(onPressed: () => setState(() => _panel = null), icon: const Icon(Icons.close_rounded), tooltip: 'Close')]),
          ),
          Expanded(child: body),
        ],
      ),
    ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final m = widget.item;
    final v = _video;
    final next = _next;
    return Stack(
      children: [
        // Watches the pointer without taking it from the player.
        Positioned.fill(child: Listener(behavior: HitTestBehavior.translucent, onPointerHover: (_) => _poke(), onPointerMove: (_) => _poke(), onPointerDown: (_) => _poke(), child: const SizedBox.expand())),
        if (_showPause && _panel == null)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xE6000000), Color(0x66000000), Color(0x00000000)], stops: [0, 0.45, 0.8])),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(60, 0, 0, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 620,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('You are watching', style: ts(16, c: Ink0.dim)),
                          const SizedBox(height: 8),
                          SizedBox(height: 100, width: 380, child: m.logo == null ? Align(alignment: Alignment.bottomLeft, child: Text(m.name, style: ts(40, w: FontWeight.w800))) : Art(m.logo, cache: 800, fit: BoxFit.contain, fallback: Text(m.name, style: ts(40, w: FontWeight.w800)))),
                          if (v != null) ...[const SizedBox(height: 12), Text('S${v.season} E${v.episode}${v.title.isEmpty ? '' : '  ·  ${v.title}'}', style: ts(20, w: FontWeight.w700))],
                          const SizedBox(height: 12),
                          Text(v != null && v.overview.isNotEmpty ? v.overview : m.description, maxLines: 6, overflow: TextOverflow.ellipsis, style: ts(17).copyWith(height: 1.45)),
                          if (widget.pauseExtra case final extra?) ...[const SizedBox(height: 28), extra(v)],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (widget.pauseSide case final side? when _paused && !_showPause && _panel == null && _began) Positioned(left: 48, top: 130, bottom: 200, width: 320, child: IgnorePointer(child: side(v))),
        if (widget.pills && (_awake || _panel != null))
          Positioned(
            top: 22,
            left: 0,
            right: 0,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _pill('Sources', Icons.dns_rounded, () => setState(() => _panel = _panel == 'sources' ? null : 'sources')),
                  if (v != null && m.videos.length > 1) ...[const SizedBox(width: 10), _pill('Episodes  ·  S${v.season} E${v.episode}', Icons.video_library_rounded, () => setState(() {
                    _panel = _panel == 'episodes' ? null : 'episodes';
                    _listSeason = null;
                  }))],
                ],
              ),
            ),
          ),
        if (_note != null) Positioned(top: 80, left: 0, right: 0, child: Center(child: _pill(_note!, Icons.hourglass_top_rounded, () => setState(() => _note = null)))),
        if (_in != null && !_near) Positioned(right: 40, bottom: 140, child: _pill(skipNames[_in!.kind] ?? 'Skip', Icons.skip_next_rounded, () => _skip(_in!), light: true)),
        if (_near && _panel == null && v != null && next != null) Positioned(right: 32, bottom: 130, width: 380, child: _nextCard(next)),
        if (_near && _panel == null && v == null && _more.isNotEmpty) Positioned(right: 32, bottom: 130, width: 520, child: _moreCard()),
        if (_ask) Positioned.fill(child: _stillWatching(next)),
        if (_switching case final v?) Positioned.fill(child: episodeLoading(widget.item, v)),
        // A press beside Sources or Episodes closes them.
        if (_panel == 'sources' || (_panel == 'episodes' && v != null)) Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => setState(() => _panel = null))),
        if (_panel == 'episodes' && v != null) _side(_seasonName(_listSeason ?? v.season), _episodeList(v)),
        if (_panel == 'sources')
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: 640,
            child: FocusScope(autofocus: isTv, child: PlayerSources(item: m, type: _type, id: v?.id ?? m.id, subtitle: v == null ? '' : 'S${v.season} E${v.episode}', now: _stream, onPick: _switchTo, onClose: () => setState(() => _panel = null),
              onMulti: liveKind(_type) ? (st) => openAddonMulti(context, MultiStart(m.name, st.url, _type, v?.id ?? m.id)) : null)),
          ),
      ],
    );
  }

  Widget _nextCard(AddonVideo next) => Material(
    color: Ink0.solid,
    elevation: 12,
    borderRadius: BorderRadius.circular(16),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(aspectRatio: 16 / 9, child: Art(next.thumbnail ?? widget.item.background, cache: 640, fallback: TitleArt('E${next.episode}', icon: Icons.tv_rounded))),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_s.autoNextEpisode ? 'Next episode in $_left' : 'Next episode', style: ts(13.5, c: Ink0.dim)),
              Text('S${next.season} E${next.episode}${next.title.isEmpty ? '' : '  ·  ${next.title}'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(16.5, w: FontWeight.w700)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: accentNow, foregroundColor: Colors.white),
                      onPressed: () => _playEpisode(next),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Play now'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  TextButton(
                    onPressed: () {
                      _tick?.cancel();
                      setState(() {
                        _near = false;
                        _dismissed = true;
                      });
                    },
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _moreCard() => Material(
    color: Ink0.solid,
    elevation: 12,
    borderRadius: BorderRadius.circular(16),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [Expanded(child: Text('More Like This', style: ts(17, w: FontWeight.w700))), IconButton(
              onPressed: () => setState(() {
                _near = false;
                _dismissed = true;
              }),
              icon: const Icon(Icons.close_rounded),
              tooltip: 'Close',
            )]),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final t in _more)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      onTap: () => widget.onTmdb?.call(t),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AspectRatio(aspectRatio: 2 / 3, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Art(t.poster, cache: 300, fallback: TitleArt(t.name)))),
                          const SizedBox(height: 4),
                          Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, w: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  // Esc, a click beside it or "This episode": only the card goes, the episode paused near its end (the owner, 2026-12-24).
  void _stillAway() { setState(() => _ask = false); final d = widget.engine.player.state.duration; if (d > const Duration(seconds: 8)) unawaited(widget.engine.player.seek(d - const Duration(seconds: 5))); }
  KeyEventResult _away() { _stillAway(); return KeyEventResult.handled; }
  Widget _stillWatching(AddonVideo? next) => Focus(autofocus: true, onKeyEvent: (_, k) => k is KeyDownEvent && k.logicalKey == LogicalKeyboardKey.escape ? _away() : KeyEventResult.ignored, child: GestureDetector(onTap: _stillAway, child: ColoredBox(
    color: Colors.black87,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Are you still watching?', style: ts(34, w: FontWeight.w800)),
          const SizedBox(height: 10),
          Text(widget.item.name, style: ts(17, c: Ink0.dim)),
          const SizedBox(height: 24),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _pill('Keep watching', Icons.play_arrow_rounded, () {
                final go = _askNext ?? next; // the next episode, never this one again
                setState(() { _ask = false; _inRow = 0; _askNext = null; });
                if (go != null) unawaited(_playEpisode(go));
              }, light: true),
              const SizedBox(width: 12),
              _pill('Stop', Icons.stop_rounded, () => Navigator.of(context).maybePop()),
            ],
          ),
          TextButton(onPressed: _stillAway, child: Text('Back to this episode', style: ts(14, c: Ink0.dim))),
        ],
      ),
    ),
  )));

  // The season the episode list shows: the one playing until another is picked at its top (the owner, 2026-11-11).
  int? _listSeason;

  static String _seasonName(int n) => n == 0 ? 'Specials' : 'Season $n';

  Widget _seasonChips(int shown) {
    final all = {for (final x in widget.item.videos) x.season}.toList()..sort((a, b) => a == 0 ? 1 : (b == 0 ? -1 : a - b));
    if (all.length < 2) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 8),
        children: [
          for (final n in all)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Card0(
                key: ValueKey('season chip $n'),
                pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                radius: 18,
                autofocus: isTv && n == shown,
                color: n == shown ? accentNow : Ink0.panel,
                onTap: () => setState(() => _listSeason = n),
                child: Text(n == 0 ? 'Specials' : 'S$n', style: ts(13.5, w: FontWeight.w700, c: n == shown ? Colors.black : Ink0.text)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _episodeList(AddonVideo now) {
    final shown = _listSeason ?? now.season;
    final season = _order.where((x) => x.season == shown).toList(), seen = _s.watchedVideos(widget.item.type, widget.item.id);
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
      itemCount: season.length + 1,
      separatorBuilder: (_, i) => SizedBox(height: i == 0 ? 0 : 8),
      itemBuilder: (_, i) {
        if (i == 0) return _seasonChips(shown);
        final v = season[i - 1];
        final on = v.id == now.id;
        return Card0(
          pad: const EdgeInsets.all(8),
          // The one playing is all gold (the owner's ask, 2026-11-09).
          color: on ? accentNow : Ink0.panel,
          onTap: on ? null : () => _playEpisode(v),
          child: Row(
            children: [
              SizedBox(width: 128, height: 72, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Art(v.thumbnail ?? widget.item.background, cache: 300, fallback: TitleArt('E${v.episode}', icon: Icons.tv_rounded)))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${v.episode}. ${v.title.isEmpty ? 'Episode ${v.episode}' : v.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w600, c: on ? Colors.black : Ink0.text)),
                    if (on) Text('Playing', style: ts(12.5, w: FontWeight.w700, c: Colors.black87)),
                    // seen: a tick in the app's colour (the owner, 2026-12-23: they didn't show)
                    if (!on && (seen.contains(v.id) || _s.addonSeen(v.id))) Row(children: [Icon(Icons.check_circle_rounded, size: 15, color: accentNow), const SizedBox(width: 4), Text('Watched', style: ts(12.5, w: FontWeight.w600, c: accentNow))]),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// True for a picture that only plays right with Dolby Vision, which this
/// player cannot show: mpv says so in the color matrix, or the file says
/// profile 5 (no HDR10 or SDR picture underneath).
bool isDolbyVisionOnly({String? matrix, String? profile}) => (matrix ?? '').contains('dolbyvision') || int.tryParse(profile ?? '') == 5;
