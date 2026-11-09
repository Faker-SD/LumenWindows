import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/streams.dart';
import '../../core/addons/stremio.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/addons/watch_streams.dart';
import '../../core/data/addon_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_download_keys.dart' show watchStreamMenu;
import 'watch_download_play.dart' show downloadGroup;
import 'watch_release.dart';
import 'watch_episodes.dart' show shortRuntime;
import 'watch_hero.dart';
import 'watch_next.dart';
import 'watch_play_args.dart';
import 'watch_stream_rows.dart';
import 'watch_streams_empty.dart';

/// Movies & Shows: pick a stream for a film or an episode. The title sits on
/// the left; on the right a glass panel lists every addon's streams, each
/// group filling in as its addon answers. Links are never shown or logged.
class WatchStreamsPage extends StatefulWidget {
  const WatchStreamsPage({super.key, required this.type, required this.id, this.videoId, this.pick = false});
  final String type;
  final String id;

  /// The episode, for a series.
  final String? videoId;

  /// Opened to choose a source by hand, so autoplay stays out of the way.
  final bool pick;
  @override
  State<WatchStreamsPage> createState() => _WatchStreamsPageState();
}

/// The person setting for autoplay: 'off', 'best' or 'last'.
const watchAutoplayPref = 'watch.autoplay';

class _WatchStreamsPageState extends State<WatchStreamsPage> {
  final _back = FocusNode(debugLabel: 'watch back');
  final _resume = FocusNode(debugLabel: 'watch resume');
  final _first = FocusNode(debugLabel: 'watch first stream');
  final _refreshKey = FocusNode(debugLabel: 'watch refresh');
  final _cancel = FocusNode(debugLabel: 'watch cancel autoplay');
  bool _ready = false;
  Meta? _meta;

  /// The title's newest place, for its name and art while details load.
  WatchProgress? _known;

  /// Where this film or episode stopped, when it is worth going back to.
  WatchProgress? _place;
  StreamPick? _pick;
  bool _fromStart = false;
  List<StreamGroup>? _groups;
  int? _only;
  int _ask = 0;
  bool _placed = false;

  // Autoplay: what the setting says, whether it already ran or was cancelled,
  // and the count while it runs.
  String _auto = 'off';
  StreamPrefs _prefs = const StreamPrefs();

  // The list's sort and filter chips.
  StreamSort _sort = StreamSort.best;
  StreamFilter _filter = const StreamFilter();
  bool _autoDone = false;
  int? _count;
  Timer? _tick;

  String get _video => widget.videoId ?? widget.id;

  MetaVideo? get _episode => widget.videoId == null ? null : _meta?.videos.where((v) => v.id == widget.videoId).firstOrNull;

  @override
  void initState() {
    super.initState();
    final store = context.storeOnce;
    _known = store.watchProgress(widget.type, widget.id);
    final here = store.watchProgress(widget.type, widget.id, videoId: _video);
    _place = here != null && !here.done ? here : null;
    // For a series, last time's choice carries over to the next episode.
    _pick = here?.pick ?? _known?.pick;
    _auto = widget.pick ? 'off' : store.watchPref(watchAutoplayPref) ?? 'off';
    _prefs = StreamPrefs.read(store.watchPref);
    unawaited(_fetchMeta());
    unawaited(_fetchStreams());
    _ready = true;
    _startFocus();
  }

  @override
  void dispose() {
    _tick?.cancel();
    for (final n in [_back, _resume, _first, _refreshKey, _cancel]) {
      n.dispose();
    }
    super.dispose();
  }

  // The first answers can come while the page is still being set up.
  void _set(VoidCallback fn) => _ready ? setState(fn) : fn();

  Future<void> _fetchMeta() async {
    final m = await context.storeOnce.loadMeta(
      widget.type,
      widget.id,
      onFresh: (m) {
        if (mounted) _set(() => _meta = m);
      },
    );
    if (mounted && m != null) _set(() => _meta = m);
  }

  Future<void> _fetchStreams({bool fresh = false}) async {
    final ask = ++_ask;
    await context.storeOnce.loadStreams(widget.type, _video, (groups) {
      if (!mounted || ask != _ask) return;
      _set(() {
        _groups = [?downloadGroup(context.storeOnce, widget.type, widget.id, _video), ...groups];
        _ranked = null;
      });
      _arrived();
    }, fresh: fresh);
  }

  void _arrived() {
    _startFocus();
    if (_auto == 'off' || _autoDone || _count != null || _autoPick() == null) return;
    _set(() => _count = 3);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _count == null) return;
      if (_count! > 1) return setState(() => _count = _count! - 1);
      final s = _autoPick();
      _stopAuto();
      if (s != null) _play(s);
    });
    if (isTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _cancel.context != null) _cancel.requestFocus();
      });
    }
  }

  void _stopAuto() {
    _tick?.cancel();
    _tick = null;
    _autoDone = true;
    if (_count != null) _set(() => _count = null);
  }

  void _cancelAuto() {
    _stopAuto();
    _placed = false;
    _startFocus(force: true);
  }

  /// Every stream that can play, best first, ranked once each time an addon answers.
  List<WatchStream> _playable() => _ranked ??= rankStreams(prefs: _prefs, [
    for (final g in _groups ?? const <StreamGroup>[])
      for (final s in g.streams)
        if (s.playable) s,
  ]);
  List<WatchStream>? _ranked;

  WatchStream? _autoPick() {
    final all = _playable();
    if (_auto == 'last') {
      if (_pick?.find(all) case final s?) return s;
    } else if (_auto != 'best') {
      return null;
    }
    return bestStream(all, prefs: _prefs);
  }

  // On a TV, focus that sits on the back key or nowhere moves to Resume, or the
  // first stream once there is one, or Refresh when there is none.
  void _startFocus({bool force = false}) {
    if (!isTv || _placed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _placed) return;
      final done = _groups != null && _groups!.every((g) => !g.loading);
      final to = _place != null ? _resume : (_first.context != null ? _first : (done ? _refreshKey : null));
      if (to == null || to.context == null) return;
      final f = FocusManager.instance.primaryFocus;
      if (force || f == null || f == _back || f is FocusScopeNode || f.context == null) to.requestFocus();
      _placed = true;
    });
  }

  void _refresh() {
    _placed = false;
    unawaited(_fetchStreams(fresh: true));
  }

  void _play(WatchStream s) {
    _stopAuto();
    final k = _known;
    final v = _episode;
    final meta = _meta ?? MetaPreview(id: widget.id, type: widget.type, name: k?.name ?? '', poster: k?.poster, background: k?.background);
    final at = _place;
    context.push(
      '/watch/play',
      extra: WatchPlayArgs(
        meta: meta,
        videoId: _video,
        stream: s,
        label: v == null ? at?.label : episodeCode(v),
        episodeTitle: v?.title,
        streams: List.of(_playable()),
        from: at == null || _fromStart ? null : Duration(milliseconds: at.posMs),
      ),
    );
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/watch/title/${Uri.encodeComponent(widget.type)}/${Uri.encodeComponent(widget.id)}');
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final top = isTv ? tvSafe.top + 12 : W0.top;
      final wide = box.maxWidth >= 900;
      final k = _known;
      final art = _meta ?? (k == null ? null : MetaPreview(id: k.id, type: k.type, name: k.name, poster: k.poster, background: k.background));
      return Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fill(child: Opacity(opacity: 0.5, child: WatchBackdrop(art))),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    for (final a in const [1.0, .7, .45, .75, 1.0]) wlook(context).background.withValues(alpha: a),
                  ],
                  stops: const [0, .3, .5, .75, 1],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: box.maxWidth * 0.4,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(isTv ? 64 : 80, top + 56, 32, 40),
                          child: Center(child: _title(art, big: true)),
                        ),
                      ),
                      Expanded(
                        child: Padding(padding: EdgeInsets.fromLTRB(0, isTv ? 40 : top, isTv ? 48 : 56, isTv ? 40 : 56), child: _panel()),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(padding: EdgeInsets.fromLTRB(24, top + 60, 24, 14), child: _title(art, big: false)),
                      Expanded(
                        child: Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: _panel()),
                      ),
                    ],
                  ),
          ),
          Positioned(
            left: isTv ? 24 : 28,
            top: top,
            child: WRound(Icons.arrow_back_rounded, tip: 'Back', size: 48, focusNode: _back, onTap: _leave),
          ),
        ],
      );
    },
  );

  Widget _title(MetaPreview? m, {required bool big}) {
    final v = _episode;
    final code = v == null ? null : episodeCode(v);
    final line = v == null ? _place?.label : [?code, if (v.title.isNotEmpty) v.title].join(' · ');
    final runtime = shortRuntime(_meta?.runtime);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (m != null) WTitleMark(m, size: big ? 48 : 28, logoHeight: big ? 120 : 56, lines: big ? 3 : 1),
        if (line != null && line.isNotEmpty) ...[
          SizedBox(height: big ? 18 : 8),
          Text(
            line,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: wt(big ? 20 : 16, w: FontWeight.w700),
          ),
        ],
        if (runtime != null) ...[SizedBox(height: big ? 6 : 4), Text(runtime, style: wt(big ? 15 : 13.5, c: const Color(0xFFBBBBBB)))],
        if (_meta case final full?) WatchReleaseNote(full, size: big ? 15 : 13, top: big ? 16 : 8),
      ],
    );
  }

  Widget _panel() {
    final groups = _groups ?? const <StreamGroup>[];
    final at = _place;
    final count = _count;
    final pick = count == null ? null : _autoPick();
    final list = ListView(
      padding: EdgeInsets.fromLTRB(24, 24, 24, count != null ? 112 : 24),
      children: [
        if (at != null) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              WatchChip(
                'Resume from ${clockText(Duration(milliseconds: at.posMs))}',
                icon: Icons.history_rounded,
                on: !_fromStart,
                focusNode: _resume,
                onTap: () => setState(() => _fromStart = false),
              ),
              WatchChip('Start over', icon: Icons.replay_rounded, on: _fromStart, onTap: () => setState(() => _fromStart = true)),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            WatchChip('Refresh', icon: Icons.refresh_rounded, focusNode: _refreshKey, onTap: _refresh),
            WatchChip('Addons', icon: Icons.extension_outlined, onTap: () => openAddons(context)),
            WatchChip('All', on: _only == null, onTap: () => setState(() => _only = null)),
            for (final g in groups) WatchChip(g.addonName, on: _only == g.addonId, loading: g.loading, problem: g.problem, onTap: () => setState(() => _only = g.addonId)),
            // Filters sit with the addon chips, after a small gap.
            const SizedBox(width: 8),
            WatchChip('4K', on: _filter.quality.contains(2160), onTap: () => _toggle(quality: 2160)),
            WatchChip('1080p', on: _filter.quality.contains(1080), onTap: () => _toggle(quality: 1080)),
            WatchChip('HDR', on: _filter.hdr, onTap: () => _toggle(hdr: true)),
            WatchChip('Instant only', on: _filter.instant, onTap: () => _toggle(instant: true)),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text('Sort by', style: wt(14, c: W0.text3)),
            ),
            for (final (s, name) in const [(StreamSort.best, 'Best'), (StreamSort.quality, 'Quality'), (StreamSort.size, 'Size')])
              WatchChip(name, on: _sort == s, onTap: () => setState(() => _sort = s)),
          ],
        ),
        const SizedBox(height: 18),
        ..._body(),
      ],
    );
    return Glass0(
      radius: 24,
      tint: const Color(0xB81C1C1E),
      child: Stack(
        children: [
          Positioned.fill(child: list),
          if (count != null && pick != null)
            Positioned(
              left: 20,
              right: 20,
              bottom: 20,
              child: WatchCountdown(count: count, what: ['Playing', ?qualityText(pick.quality), 'from ${pick.addonName}'].join(' '), cancelNode: _cancel, onCancel: _cancelAuto),
            ),
        ],
      ),
    );
  }

  List<Widget> _body() {
    final groups = _groups;
    if (groups == null) return const [WatchRowGap(), WatchRowGap(), WatchRowGap()];
    final waiting = groups.any((g) => g.loading);
    final anything = groups.any((g) => g.problem != null || g.streams.any((s) => !s.junk));
    if (!waiting && !anything) return [StreamsEmpty(onRefresh: _refresh)];

    final found = _pick?.find(_playable());
    final last = found != null && _filter.keep(found) ? found : null;
    var firstGiven = false;
    FocusNode? firstNode() {
      if (firstGiven) return null;
      firstGiven = true;
      return _first;
    }

    Widget head(String name) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Text(
        name.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: wt(13, w: FontWeight.w700, c: W0.text3, spacing: 0.5),
      ),
    );
    Widget row(WatchStream s, Key key, {bool isLast = false}) => Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 8),
      child: WatchStreamRow(s, last: isLast, onTap: s.playable ? () => _play(s) : null, focusNode: s.playable ? firstNode() : null, onMenu: (at) => watchStreamMenu(at, _meta ?? MetaPreview(id: widget.id, type: widget.type, name: _known?.name ?? ''), s, v: _episode, full: _meta, play: () => _play(s))),
    );

    final shown = groups.where((g) => _only == null || g.addonId == _only).toList();
    // Answers in the order they came, so a late one lands below what is
    // already there and nothing moves under the pointer. Addons still asked
    // wait in one line after them.
    final answered = [
      for (final g in shown)
        if (!g.loading) g,
    ]..sort((a, b) => a.arrived - b.arrived);
    final asking = [
      for (final g in shown)
        if (g.loading) g.addonName,
    ];
    final pick = _pick;
    // The room last time's stream will take, while its addon is still asked.
    final lastDue = last == null && pick != null && (_only == null || _only == pick.addonId) && shown.any((g) => g.loading && g.addonId == pick.addonId);
    final out = <Widget>[
      if (last != null && (_only == null || _only == last.addonId)) ...[row(last, const ValueKey('last'), isLast: true), const SizedBox(height: 10)],
      if (lastDue) ...[const WatchRowGap(key: ValueKey('last')), const SizedBox(height: 10)],
      if (answered.isEmpty && asking.isNotEmpty) ...const [WatchRowGap(), WatchRowGap(), WatchRowGap(), SizedBox(height: 8)],
    ];
    // Streams that play, by addon; then, in one group at the very end, the ones
    // only a torrent engine could play. Each row still names its addon.
    final torrents = <Widget>[];
    for (final g in answered) {
      final ranked = sortStreams(
        [
          for (final s in g.streams)
            if (!s.junk && !identical(s, last) && _filter.keep(s)) s,
        ],
        _sort,
        prefs: _prefs,
      );
      final plays = ranked.where((s) => s.playable).toList();
      final rest = ranked.where((s) => !s.playable).toList();
      if (g.problem != null && ranked.isEmpty) {
        out.addAll([
          head(g.addonName),
          Text(
            g.problem!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: wt(14, c: W0.text3, height: 1.45),
          ),
          const SizedBox(height: 16),
        ]);
      } else if (plays.isNotEmpty) {
        out.addAll([head(g.addonName), for (final (i, s) in plays.indexed) row(s, ValueKey('${g.addonId} $i')), const SizedBox(height: 10)]);
      }
      torrents.addAll([for (final (i, s) in rest.indexed) row(s, ValueKey('${g.addonId} t$i'))]);
      if (_only != null && g.problem == null && g.streams.every((s) => s.junk)) {
        out.add(Text('This addon has no streams for this.', style: wt(14, c: W0.text3)));
      }
    }
    if (asking.isNotEmpty) out.add(WatchStillAsking(asking, key: const ValueKey('watch still asking')));
    if (!_filter.isEmpty && !waiting && last == null && torrents.isEmpty && !shown.any((g) => g.streams.any((s) => !s.junk && _filter.keep(s)))) {
      out.addAll([
        Text('No streams match these filters.', style: wt(15, c: W0.text2)),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: WPill('Clear filters', icon: Icons.filter_alt_off_rounded, onTap: () => setState(() => _filter = const StreamFilter())),
        ),
      ]);
    }
    return [...out, if (torrents.isNotEmpty) head('Needs a debrid service'), ...torrents];
  }

  void _toggle({int? quality, bool hdr = false, bool instant = false}) {
    final f = _filter;
    final q = {...f.quality};
    if (quality != null && !q.remove(quality)) q.add(quality);
    setState(() => _filter = StreamFilter(quality: q, hdr: hdr ? !f.hdr : f.hdr, instant: instant ? !f.instant : f.instant));
  }
}
