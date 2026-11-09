import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/addons/streams.dart';
import '../../core/addons/stremio.dart' show MetaPreview;
import '../../core/addons/watch_rows.dart' show WatchRows;
import '../../core/log.dart';
import '../../core/addons/watch_next.dart' show keptAt;
import '../../core/data/addon_watch.dart';
import '../../core/data/player_prefs.dart';
import '../../core/data/watch_progress_data.dart';
import '../../core/engine.dart';
import '../../core/data/our_addons.dart' show OurAddons;
import '../../core/data/play_extras_data.dart';
import '../../core/sources/stremio.dart';
import '../../core/store.dart';
import '../../ui/look.dart' show Ctx;
import '../addon_player.dart';
import '../popout.dart' show popOut;
import 'watch_our_subs.dart';
import 'watch_play_args.dart';

// Movies & Shows plays in our movies player (the owner's call, 2026-11-09):
// the gold one, laid out as in Nuvio, with its Sources, Episodes and skips.
// Movies & Shows' own player (watch_player.dart) stays in the project, unused
// here, in case it is wanted back.

/// The title as our player knows one.
AddonItem _item(WatchPlayArgs a) => AddonItem(
  id: a.meta.id,
  type: a.meta.type,
  name: a.meta.name,
  poster: a.meta.poster,
  background: a.meta.background,
  logo: a.meta.logo,
  description: a.meta.description ?? '',
  year: a.meta.releaseInfo,
  rating: a.meta.imdbRating,
  genres: a.meta.genres,
);

/// The episode, from an id such as tt123:1:2; null for a film.
AddonVideo? _video(WatchPlayArgs a) {
  final p = a.videoId.split(':');
  if (p.length < 3 || a.videoId == a.meta.id) return null;
  final (s, e) = (int.tryParse(p[p.length - 2]), int.tryParse(p.last));
  if (s == null || e == null) return null;
  return AddonVideo(a.videoId, a.episodeTitle ?? '', s, e);
}

AddonStream _stream(WatchStream s) => AddonStream(s.url ?? '', s.addonName, [s.label, ...s.lines].join('\n'), addon: s.addonName, binge: s.bingeGroup);

/// The page the /watch/play route shows: our player, opened on [args].
class WatchOurPlayer extends StatefulWidget {
  const WatchOurPlayer({super.key, required this.args});
  final WatchPlayArgs args;
  @override
  State<WatchOurPlayer> createState() => _WatchOurPlayerState();
}

class _WatchOurPlayerState extends State<WatchOurPlayer> {
  late final Store _s = context.storeOnce;
  late final _item0 = _item(widget.args);
  late final _video0 = _video(widget.args);
  late final _stream0 = _stream(widget.args.stream);
  late final Playable _now;
  final _e = Engine();
  late final _subs0 = OurSubs(_s, _e, meta: widget.args.meta, streams: widget.args.streams, first: widget.args.stream, videoId: widget.args.videoId);
  StreamSubscription<Duration>? _place;
  var _saved = DateTime.fromMillisecondsSinceEpoch(0);

  String _titleOf(AddonVideo v) => '${_item0.name} · S${v.season} E${v.episode}${v.title.isEmpty ? '' : ' · ${v.title}'}';

  @override
  void initState() {
    super.initState();
    unawaited(popOut.close());
    _now = Playable(_stream0.url, false, _video0 == null ? _item0.name : _titleOf(_video0));
    _e.prefs = _s.playerPrefs;
    // The buffer size from Settings, as Movies & Shows' own player sets it.
    _e.setBuffer(BufferSize.named(_s.pref('player.buffer')));
    // The streams Movies & Shows found are the Sources list at once, and the
    // addons' kept manifests are read again, in case one was added.
    _s.forgetAddons();
    _s.seedStreams(_item0.type, _video0?.id ?? _item0.id, [
      for (final x in widget.args.streams)
        if (x.url != null && !x.needsTorrent && !x.junk) (stream: _stream(x), addon: x.addonName),
    ]);
    if (_s.keepVolume) unawaited(_e.player.setVolume(double.tryParse(_s.pref(volumePref) ?? '') ?? 100));
    unawaited(_e.play(_now, from: widget.args.from ?? _s.addonResumeAt(_item0.id, _video0?.id)));
    _s.followAddonPlay(_e, _now, _item0, _item0.type, _video0);
    // Movies & Shows' Continue watching keeps its own place too, every ten
    // seconds, with the title's full details so its card has its picture.
    _place = _e.player.stream.position.listen(_keep);
    _subs0; // Movies & Shows' subtitles start asking the addons now.
    unawaited(_s.loadMeta(widget.args.meta.type, widget.args.meta.id).then((m) => _full = m ?? _full, onError: (Object _) => null));
    _opened.start();
  }

  // The last place heard, since the engine may be closed before this page goes.
  (Duration, Duration)? _last;

  MetaPreview? _full;
  final _opened = Stopwatch();

  void _keep(Duration pos) {
    final len = _e.player.state.duration;
    if (len <= Duration.zero || pos <= Duration.zero) return;
    if (_opened.isRunning) {
      _opened.stop();
      vlog.info('player', 'A title began in ${_opened.elapsedMilliseconds} ms');
    }
    _last = (pos, len);
    if (DateTime.now().difference(_saved).inSeconds < 10) return;
    _saved = DateTime.now();
    _save();
  }

  void _save() {
    final (pos, len) = _last ?? (Duration.zero, Duration.zero);
    if (len <= Duration.zero) return;
    final a = widget.args;
    _s.saveWatchProgress(meta: _full ?? a.meta, videoId: a.videoId, posMs: keptAt(pos, len), lenMs: len.inMilliseconds, pick: StreamPick.of(a.stream), label: a.label);
  }

  @override
  void dispose() {
    // After the page is gone, so nothing tells the screens while they close;
    // then Home is told, so Continue watching shows the place at once.
    Future.microtask(() {
      _save();
      _s.changed();
    });
    unawaited(_place?.cancel());
    try {
      _subs0.dispose();
    } on Object {
      // The engine closed first; nothing of it is left to let go of.
    }
    super.dispose();
  }

  // The player itself closes the engine when it goes.
  @override
  Widget build(BuildContext context) => AddonPlayerScreen(engine: _e, store: _s, item: _item0, kind: _item0.type, stream: _stream0, now: _now, video: _video0, titleOf: _titleOf, subs: _subs0);
}
