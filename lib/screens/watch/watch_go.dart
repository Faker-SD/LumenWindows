import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/source_race.dart';
import '../../core/addons/streams.dart';
import '../../core/addons/stremio.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/addons/watch_streams.dart';
import '../../core/data/addon_data.dart';
import '../../core/data/look_data.dart' show LookData;
import '../../core/data/watch_download_data.dart' show WatchDownloadData;
import '../../core/data/watch_progress_data.dart';
import '../../core/log.dart';
import '../../core/play_log.dart';
import '../../core/store.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import '../game_addon_preview.dart' show addonPlaysFull;
import 'watch_download_play.dart' show playDownload;
import 'watch_loading.dart';
import 'watch_next.dart';
import 'watch_play_args.dart';
import 'watch_settings.dart' show watchAutoplayPref, watchClickPref;

// Pressing Play on a film or an episode goes straight to its best stream, as
// Netflix does: the title's picture and logo show while the streams arrive,
// then the player takes over in the same frame. The streams page stays for
// choosing a source by hand.

/// Best ready stream, unless the person said otherwise.
String watchAutoplay(Store s) => switch (s.watchPref(watchAutoplayPref)) {
  'off' => 'off',
  'last' => 'last',
  'best' => 'best',
  'firstbest' => 'firstbest',
  _ => 'first',
};

/// Whether the list's order decides: its first addon's first stream, or that addon's sharpest.
bool watchByAddon(Store s) => const {'first', 'firstbest'}.contains(watchAutoplay(s));

/// The streams as Sources and a failed one's follow-up take them: best first, or with "First addon, best quality" each
/// addon's sharpest, addon by addon.
List<WatchStream> watchOrder(Store s, List<StreamGroup> groups, StreamPrefs prefs) => watchAutoplay(s) == 'firstbest'
    ? [for (final g in groups) ...sharpestFirst([for (final x in g.streams) if (x.playable) x], prefs: prefs)]
    : rankStreams(prefs: prefs, [for (final g in groups) for (final x in g.streams) if (x.playable) x]);

/// After the first stream that could play arrives, how long the others get to
/// answer, so a better one from a slower addon still wins. Shorter than the
/// 1.5 s it was, for a faster start (the owner's ask, 2026-11-09).
const goGrace = Duration(milliseconds: 700);

/// The address that finds and plays the best stream.
/// [from]: the addon that listed it (a game's event), whose streams are taken the moment they come.
String watchGoPath(String type, String id, {String? videoId, int? from}) {
  final at = '/watch/go/${Uri.encodeComponent(type)}/${Uri.encodeComponent(id)}';
  final q = [if (videoId != null && videoId != id) 'video=${Uri.encodeQueryComponent(videoId)}', if (from != null) 'from=$from'];
  return q.isEmpty ? at : '$at?${q.join('&')}';
}

/// The streams page to choose a source by hand, with no autoplay of its own.
String watchPickPath(String type, String id, {String? videoId}) {
  final at = watchStreamsPath(type, id, videoId: videoId);
  return '$at${at.contains('?') ? '&' : '?'}pick=1';
}

/// Where Play goes: the best stream, or the streams page when autoplay is off.
String watchPlayPath(Store s, String type, String id, {String? videoId}) => watchAutoplay(s) == 'off' ? watchStreamsPath(type, id, videoId: videoId) : watchGoPath(type, id, videoId: videoId);

/// Plays a film or an episode, the way the person's setting says, or from
/// its file when it is downloaded, which needs no internet.
void watchPlay(BuildContext context, String type, String id, {String? videoId}) {
  final kept = context.storeOnce.keptDownload(type, id, videoId ?? id);
  if (kept != null && playDownload(context, kept)) return;
  unawaited(context.push(watchPlayPath(context.storeOnce, type, id, videoId: videoId)));
}

/// The person's own order (the owner's call, 2026-11-10): the first stream of
/// the first addon in their list that has one. An addon above still answering
/// is waited for, so a faster one lower down never jumps the line.
/// [sharpest]: that addon's sharpest by these settings, not its first.
WatchStream? firstAddonStream(List<StreamGroup> groups, {StreamPrefs? sharpest}) {
  for (final g in groups) {
    if (g.loading) return null;
    final own = [for (final s in g.streams) if (s.playable) s];
    if (own.isNotEmpty) return sharpest == null ? own.first : sharpestFirst(own, prefs: sharpest).first;
  }
  return null;
}

/// Opens a poster: a film plays at once when Clicking a film says so,
/// anything else opens its page.
void watchOpenTitle(BuildContext context, String type, String id) {
  // an addon's live event or channel (a game in a sports catalog): straight to playing it, as on the TV and the
  // phone (the owner, 2026-12-08); its player has Multi and its other sources
  if (type.isNotEmpty && liveCatalogType(type)) return watchPlay(context, type, id);
  if (type == 'movie' && context.storeOnce.watchPref(watchClickPref) == 'play') return watchPlay(context, type, id);
  unawaited(context.push(watchTitlePath(type, id)));
}

class WatchGoPage extends StatefulWidget {
  const WatchGoPage({super.key, required this.type, required this.id, this.videoId, this.from});
  final String type;
  final String id;
  final String? videoId;
  final int? from;
  @override
  State<WatchGoPage> createState() => _WatchGoPageState();
}

class _WatchGoPageState extends State<WatchGoPage> {
  late final Store _s = context.storeOnce;
  final _focus = FocusNode(debugLabel: 'watch go');
  Meta? _meta;
  WatchProgress? _known;
  WatchProgress? _place;
  StreamPick? _pick;
  List<WatchStream> _ranked = const [];
  StreamPrefs _prefs = const StreamPrefs();
  Timer? _grace;
  bool _done = false;
  bool _gone = false;

  String get _video => widget.videoId ?? widget.id;
  MetaVideo? get _episode => widget.videoId == null ? null : _meta?.videos.where((v) => v.id == widget.videoId).firstOrNull;

  @override
  void initState() {
    super.initState();
    _known = _s.watchProgress(widget.type, widget.id);
    final here = _s.watchProgress(widget.type, widget.id, videoId: _video);
    _place = here != null && !here.done ? here : null;
    _pick = here?.pick ?? _known?.pick;
    _prefs = StreamPrefs.read(_s.watchPref);
    _took.start();
    unawaited(_fetchMeta());
    unawaited(_fetchStreams());
  }

  @override
  void dispose() {
    _gone = true;
    _grace?.cancel();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _fetchMeta() async {
    try {
      final m = await _s.loadMeta(widget.type, widget.id);
      if (mounted && m != null) setState(() => _meta = m);
    } catch (_) {}
  }

  Future<void> _fetchStreams() async {
    try {
      await _s.loadStreams(widget.type, _video, (groups) {
        if (_gone) return;
        _groups = groups;
        _ranked = watchOrder(_s, groups, _prefs);
        // By addon order there is nothing better to wait for once it is known.
        if (_choice() != null) watchByAddon(_s) || _live ? _go() : _grace ??= Timer(goGrace, _go);
      });
    } catch (_) {}
    // Every addon has answered, or given up.
    _go();
  }

  /// A game's event with the addon that listed it known (from its page) and asked for its streams.
  bool get _live => widget.from != null && _groups.any((g) => g.addonId == widget.from && (g.loading || g.streams.any((x) => x.playable)));

  WatchStream? _choice() {
    // a game's event: the addon that listed it, the moment it answers, never waiting on addons above it (the owner,
    // 2026-12-21: two of his three addons' games took long); its best stream by the person's settings, as before.
    // When it has none, or isn't asked, the usual choice below.
    final own = widget.from == null ? null : _groups.where((g) => g.addonId == widget.from).firstOrNull;
    if (own != null && (own.loading || own.streams.any((x) => x.playable))) {
      final ready = [for (final x in own.streams) if (x.playable) x];
      return ready.isEmpty ? null : bestStream(rankStreams(prefs: _prefs, ready), prefs: _prefs) ?? ready.first;
    }
    // add-ons off: the TV source's copy in the language kept, as they come (the owner, 2026-12-23: English plays)
    if (_s.moviesAddonsOff) return firstAddonStream(_groups);
    final mode = watchAutoplay(_s);
    if (mode == 'last') {
      if (_pick?.find(_ranked) case final s?) return s;
    }
    if (watchByAddon(_s)) return firstAddonStream(_groups, sharpest: mode == 'firstbest' ? _prefs : null);
    // a server that keeps failing on this PC is passed over while another has it (the owner, 2026-12-25)
    return bestStream(_well(_ranked), prefs: _prefs) ?? bestStream(_ranked, prefs: _prefs);
  }

  List<WatchStream> _well(List<WatchStream> l) => PlayLog.i.good(l, (x) => x.addonName, (x) => x.url ?? '');

  List<StreamGroup> _groups = const [];

  // How long finding the stream took, in the log, to tell a slow addon from a slow start.
  final _took = Stopwatch();

  void _go() {
    if (_done || _gone || !mounted) return;
    _done = true;
    _grace?.cancel();
    final chosen = _choice();
    vlog.info('player', 'Streams found in ${_took.elapsedMilliseconds} ms (${_ranked.length} ready)');
    // a film or an episode (not a game's event, not the source he picked last time): the next two best are asked at
    // the same time, and one whose server answers first goes when the best is slow to (source_race.dart)
    if (chosen != null && widget.from == null && watchAutoplay(_s) != 'last' && !_s.moviesAddonsOff && _ranked.length > 1) {
      final race = Stopwatch()..start();
      unawaited(raceStreams(chosen, raceRivals(chosen, _well(_ranked), ownOnly: watchByAddon(_s), asSharp: watchAutoplay(_s) == 'firstbest')).then((s) {
        vlog.info('player', 'The sources answered in ${race.elapsedMilliseconds} ms; ${identical(s, chosen) ? 'the best one' : 'a quicker one'} plays');
        if (!_gone && mounted) _open(s);
      }));
      return;
    }
    _open(chosen);
  }

  void _open(WatchStream? s) {
    final router = GoRouter.of(context);
    // Nothing ready to play at once: the streams page lists the rest.
    if (s == null) {
      unawaited(router.pushReplacement(watchPickPath(widget.type, widget.id, videoId: widget.videoId)));
      return;
    }
    final k = _known;
    final v = _episode;
    final at = _place;
    final meta = _meta ?? MetaPreview(id: widget.id, type: widget.type, name: k?.name ?? '', poster: k?.poster, background: k?.background);
    // a game's addon event: kept, so its page can go on playing it in the preview after (game_addon_preview.dart)
    if (widget.from != null && s.url != null) addonPlaysFull(widget.id, s.url!, path: watchGoPath(widget.type, widget.id, from: widget.from), meta: meta, streams: List.of(_ranked));
    unawaited(
      router.pushReplacement(
        '/watch/play',
        extra: WatchPlayArgs(
          meta: meta,
          videoId: _video,
          stream: s,
          label: v == null ? at?.label : episodeCode(v),
          episodeTitle: v == null || v.title.isEmpty ? null : v.title,
          streams: List.of(_ranked),
          from: at == null ? null : Duration(milliseconds: at.posMs),
        ),
      ),
    );
  }

  void _leave() {
    _done = true;
    _grace?.cancel();
    if (context.canPop()) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final m = _meta;
    final k = _known;
    final v = _episode;
    final line = v == null ? null : [?episodeCode(v), if (v.title.isNotEmpty) v.title].join(' · ');
    final layer = WatchLoadingLayer(title: m?.name ?? k?.name ?? '', background: m?.background ?? k?.background, logo: m?.logo, line: line, status: 'Finding the best stream');
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _leave, const SingleActivator(LogicalKeyboardKey.goBack): _leave},
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: Material(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              layer,
              if (!isTv)
                Positioned(
                  left: 56,
                  top: 36,
                  child: WRound(Icons.arrow_back_rounded, tip: 'Back (Esc)', size: 42, onTap: _leave),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
