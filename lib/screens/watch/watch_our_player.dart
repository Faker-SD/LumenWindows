import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/addons/stream_headers.dart' show playAddon;
import '../../core/addons/streams.dart';
import '../../core/addons/watch_streams.dart' show StreamGroup, WatchStreams;
import '../../core/addons/stremio.dart' show CastMember, Meta, MetaVideo;
import '../../core/addons/watch_rows.dart' show WatchRows;
import '../../core/log.dart';
import '../../core/addons/watch_next.dart' show keptAt, nextVideo;
import '../../core/data/addon_data.dart' show AddonData;
import '../../core/data/addon_watch.dart';
import '../../core/data/player_prefs.dart';
import '../../core/data/watch_progress_data.dart';
import '../../core/sync/film_hold.dart' show filmPlaying;
import '../../core/sync/lumen_sync.dart' show LumenSync;
import '../../core/device.dart' show isTv;
import '../../core/engine.dart';
import '../../core/play_watch.dart';
import '../../core/data/look_data.dart' show LookData;
import '../../core/data/our_addons.dart' show OurAddons;
import '../../core/data/play_extras_data.dart';
import '../../core/sources/stremio.dart';
import '../../core/store.dart';
import '../../ui/look.dart' show Ctx;
import '../addon_multi_keys.dart' show liveKind;
import '../addon_player.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/cast_data.dart';
import '../popout.dart' show popOut;
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart' show wt;
import 'watch_cast.dart' show PauseCastRow;
import '../../core/data/profile_data.dart';
import '../../core/data/tracking_data.dart';
import '../../core/data/watch_download_data.dart';
import '../../core/downloads/downloader.dart';
import '../../core/sources/failure.dart' show downloadNotReady;
import 'watch_download_keys.dart' show watchDownloadsPath;
import 'watch_download_progress.dart' show tellTopRight;
import 'watch_go.dart' show firstAddonStream, watchAutoplay, watchByAddon, watchOrder;
import 'watch_our_popout.dart';
import 'watch_our_subs.dart';
import '../game_addon_preview.dart' show giveBackAddon;
import 'watch_play_args.dart';

// Movies & Shows plays in our movies player (the owner's call, 2026-11-09):
// the gold one, laid out as in Nuvio, with its Sources, Episodes and skips.
// Movies & Shows' own player (watch_player.dart) stays in the project, unused
// here, in case it is wanted back.

/// The title as our player knows one.
AddonItem _item(WatchPlayArgs a, [Meta? full]) => AddonItem(
  id: a.meta.id,
  type: a.meta.type,
  name: a.meta.name,
  poster: full?.poster ?? a.meta.poster,
  background: full?.background ?? a.meta.background,
  logo: full?.logo ?? a.meta.logo,
  // The full details, for the pause screen: a catalog's own often lack them.
  description: full?.description ?? a.meta.description ?? '',
  year: a.meta.releaseInfo,
  rating: a.meta.imdbRating,
  genres: a.meta.genres,
  // The episodes, for Next and Episodes in the player.
  videos: [
    for (final v in full?.videos ?? const <MetaVideo>[])
      if (v.season != null && v.episode != null) AddonVideo(v.id, v.title, v.season!, v.episode!, thumbnail: v.thumbnail, overview: v.overview ?? '', released: DateTime.tryParse(v.released ?? '')),
  ],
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
  late var _item0 = _item(widget.args);
  late final _video0 = _video(widget.args);
  late final _stream0 = _stream(widget.args.stream);
  late final Playable _now;
  late final Engine _e = PlayWatch.on(widget.args.warm ?? Engine(), kind: liveKind(widget.args.meta.type) ? 'event' : 'film', addon: (u) => _subs0.streamOf(u)?.addonName ?? widget.args.stream.addonName);
  late final _subs0 = OurSubs(_s, _e, meta: widget.args.meta, streams: widget.args.streams, first: widget.args.stream, videoId: widget.args.videoId);
  StreamSubscription<Duration>? _place;
  var _saved = DateTime.fromMillisecondsSinceEpoch(0);

  String _titleOf(AddonVideo v) => '${_item0.name} · S${v.season} E${v.episode}${v.title.isEmpty ? '' : ' · ${v.title}'}';

  @override
  void initState() {
    super.initState();
    filmPlaying = ++_playing > 0;
    unawaited(popOut.close());
    final warm = widget.args.warm;
    _now = warm?.current ?? Playable(_stream0.url, liveKind(widget.args.meta.type), _video0 == null ? _item0.name : _titleOf(_video0));
    _e.prefs = _now.live ? _s.playerPrefs.noClips : _s.playerPrefs;
    // The buffer size from Settings, as Movies & Shows' own player sets it.
    _e.setBuffer(BufferSize.named(_s.pref('player.buffer')));
    // The streams Movies & Shows found are the Sources list at once, and the
    // addons' kept manifests are read again, in case one was added.
    _s.forgetAddons();
    _seed(widget.args.streams);
    // The addons that had not answered yet when it began are heard too, so
    // Sources has a tab for every addon (the owner, 2026-11-10). Answers on
    // their way are joined, not asked again.
    unawaited(_s.loadStreams(_item0.type, widget.args.videoId, (groups) {
      if (!mounted) return;
      final all = watchAutoplay(_s) == 'firstbest' ? watchOrder(_s, groups, StreamPrefs.read(_s.watchPref)) : [for (final g in groups) ...g.streams];
      _seed(all);
      _subs0.streams = all;
    }));
    // a game always starts with its sound, as its preview is silent (the owner, 2026-12-27)
    final kept = _s.keepVolume ? double.tryParse(_s.pref(volumePref) ?? '') ?? 100 : null;
    if (_now.live) {
      unawaited(_e.player.setVolume(kept == null || kept <= 0 ? 100 : kept));
    } else if (kept != null) {
      unawaited(_e.player.setVolume(kept));
    }
    // a game has no place to go back to: opened at one, it showed nothing
    if (warm == null) unawaited(playAddon(_e, _now, from: _now.live ? null : widget.args.from ?? _s.addonResumeAt(_item0.id, _video0?.id)));
    _s.followAddonPlay(_e, _now, _item0, _item0.type, _video0);
    // Movies & Shows' Continue watching keeps its own place too, every ten
    // seconds, with the title's full details so its card has its picture.
    _place = _e.player.stream.position.listen(_keep);
    // when its length is known: the file opened, before its first picture (to tell a slow server from a slow start)
    StreamSubscription<Duration>? opened;
    opened = _e.player.stream.duration.listen((d) {
      if (d <= Duration.zero) return;
      vlog.info('player', 'A title opened in ${_opened.elapsedMilliseconds} ms');
      unawaited(opened?.cancel());
    });
    // Movies & Shows' subtitles start asking the addons now, knowing the
    // episode from the start, so Download keeps an episode as one, not as a
    // film (seen 2026-11-10).
    _subs0.video = _video0;
    unawaited(_s.loadMeta(widget.args.meta.type, widget.args.meta.id).then((m) {
      if (m == null || !mounted) return;
      _full = m;
      setState(() => _item0 = _item(widget.args, m));
    }, onError: (Object _) => null));
    _opened.start();
  }

  // The last place heard, since the engine may be closed before this page goes.
  (Duration, Duration)? _last;

  static int _playing = 0; // one may open before the last has gone
  Meta? _full;
  final _opened = Stopwatch();

  void _keep(Duration pos) {
    final len = _e.player.state.duration;
    if (len <= Duration.zero || pos <= Duration.zero) return;
    if (_opened.isRunning) {
      _opened.stop();
      vlog.info('player', 'A title began in ${_opened.elapsedMilliseconds} ms');
      // Once it plays, a film reads far ahead: about 1 GB, minutes of even a
      // 4K file, so a skip forward inside it needs no new wait (2026-11-09).
      // A TV box has about 2 GB in all, and 1.3 GB of film in memory made it
      // stutter (the owner's Google TV, 2026-11-11), so a TV reads 128 MB.
      final mpv = _e.player.mpv;
      unawaited(mpv?.setProperty('demuxer-max-bytes', '${(isTv ? 128 : 1024) * 1048576}'));
      unawaited(mpv?.setProperty('demuxer-max-back-bytes', '${(isTv ? 32 : 256) * 1048576}'));
    }
    _last = (pos, len);
    _readyNext(len - pos);
    if (DateTime.now().difference(_saved).inSeconds < 10) return;
    _saved = DateTime.now();
    _save();
  }

  // The next episode's streams asked for quietly three minutes before this one ends, so it starts at once (the owner,
  // 2026-12-25). Answers are kept a while by the Store itself.
  String? _readied;
  void _readyNext(Duration left) {
    if (left > const Duration(minutes: 3)) return;
    final all = _full?.videos ?? const <MetaVideo>[], here = _subs0.video?.id ?? widget.args.videoId;
    final n = nextVideo(all, here);
    if (n == null || n.id == _readied || _s.moviesAddonsOff) return;
    _readied = n.id;
    WatchStreams(_s).streamsAhead(_item0.type, n.id);
  }

  void _save() {
    final (pos, len) = _last ?? (Duration.zero, Duration.zero);
    if (len <= Duration.zero) return;
    final a = widget.args;
    // After Next, the episode playing now, not the one opened.
    final v = _subs0.video;
    final same = v == null || v.id == a.videoId;
    _s.saveWatchProgress(meta: _full ?? a.meta, videoId: same ? a.videoId : v.id, posMs: keptAt(pos, len), lenMs: len.inMilliseconds, pick: same ? StreamPick.of(a.stream) : null, label: same ? a.label : 'S${v.season} E${v.episode}');
  }

  // Services, Tracking: where it stopped goes to Trakt, which marks it
  // watched past 80% and keeps the place otherwise. Nothing when not linked.
  void _trakt() {
    final (pos, len) = _last ?? (Duration.zero, Duration.zero);
    if (len <= Duration.zero || pos <= Duration.zero) return;
    final v = _subs0.video;
    _s.traktScrobble('stop', (_full ?? widget.args.meta).id, pos.inMilliseconds * 100 / len.inMilliseconds, season: v?.season, episode: v?.episode);
  }

  @override
  void dispose() {
    // After the page is gone, so nothing tells the screens while they close;
    // then Home is told, so Continue watching shows the place at once.
    Future.microtask(() {
      _save();
      _trakt();
      _s.changed();
      LumenSync.running?.clock.watched();
    });
    filmPlaying = --_playing > 0;
    unawaited(_place?.cancel());
    try {
      _subs0.dispose();
    } on Object {
      // The engine closed first; nothing of it is left to let go of.
    }
    super.dispose();
  }

  // Next or a picked episode: the same source as the one playing (addon,
  // release group, binge group), else the best ready one, the owner's rule
  // (2026-11-09). Decided once that source answers, or 0.7 s after the first
  // playable stream, or when every addon has answered.
  Future<AddonStream?> _findNext(AddonVideo v, AddonStream now) async {
    final was = _subs0.streamOf(now.url);
    final pick = was == null ? null : StreamPick.of(was);
    final prefs = StreamPrefs.read(_s.watchPref);
    var ranked = <WatchStream>[];
    final done = Completer<WatchStream?>();
    Timer? grace;
    var groups0 = <StreamGroup>[];
    final first = watchByAddon(_s);
    final sharpest = watchAutoplay(_s) == 'firstbest' ? prefs : null;
    WatchStream? choice() => pick?.find(ranked) ?? (first ? firstAddonStream(groups0, sharpest: sharpest) : bestStream(ranked, prefs: prefs) ?? ranked.firstOrNull);
    // Waits while the choice is not yet known (an addon above still answering),
    // unless every addon has answered: then the best of what came.
    void decide({bool end = false}) {
      final c = choice();
      if (c == null && !end) return;
      grace?.cancel();
      if (!done.isCompleted) done.complete(c ?? bestStream(ranked, prefs: prefs) ?? ranked.firstOrNull);
    }

    unawaited(_s.loadStreams(_item0.type, v.id, (groups) {
      groups0 = groups;
      ranked = watchOrder(_s, groups, prefs);
      if (pick?.find(ranked) != null || (first && firstAddonStream(groups) != null)) return decide();
      if (ranked.isNotEmpty) grace ??= Timer(const Duration(milliseconds: 700), decide);
    }).then((_) => decide(end: true), onError: (Object _) => decide(end: true)));
    // An addon above still answering, with no same source, is waited for to the end.
    final ws = await done.future.timeout(const Duration(seconds: 20), onTimeout: () => null);
    if (ws == null || !mounted) return null;
    _subs0.streams = ranked;
    _s.seedStreams(_item0.type, v.id, [
      for (final x in ranked)
        if (x.url != null && !x.needsTorrent && !x.junk) (stream: _stream(x), addon: x.addonName),
    ]);
    return _stream(ws);
  }

  void _seed(List<WatchStream> all) => _s.seedStreams(_item0.type, _video0?.id ?? _item0.id, [
    for (final x in all)
      if (x.url != null && !x.needsTorrent && !x.junk) (stream: _stream(x), addon: x.addonName),
  ]);

  // The player itself closes the engine when it goes.
  @override
  Widget build(BuildContext context) => AddonPlayerScreen(engine: _e, store: _s, item: _item0, kind: _item0.type, stream: _stream0, now: _now, video: _video0,
    titleOf: _titleOf,
    subs: _subs0,
    findNext: _findNext,
    onDownload: _download,
    onPopOut: _popOut,
    // a game's goes on in its page's preview
    keepEngine: () => _handed || _now.live && giveBackAddon(_item0.id, _e),
    pauseExtra: _cast,
    pauseSide: _castSide,
    nextByAddon: watchByAddon(_s),
  );

  // Download: this film, or the episode playing, from the stream playing. The
  // player shows what it says at the top, with the folder it goes to.
  String _download() => _tellDownload(_downloadNow());

  // At the top right, as anywhere else in Vesper; a click leaves the player for Downloads.
  String _tellDownload(String text) {
    final router = GoRouter.of(context);
    // Straight to Downloads: go, not a pop and a push, which landed on the
    // title's page (seen 2026-11-10).
    tellTopRight(context, text, onOpen: () => router.go(watchDownloadsPath));
    return '';
  }

  String _downloadNow() {
    final m = _full ?? widget.args.meta;
    final v = _subs0.video;
    final full = _full;
    final mv = v == null ? null : (full?.videos.where((x) => x.id == v.id).firstOrNull ?? MetaVideo(id: v.id, title: v.title, season: v.season, episode: v.episode));
    final what = mv == null ? m.name : '${m.name} S${mv.season} E${mv.episode}';
    final stream = _subs0.playing;
    if (_s.kidsMode) return "Kids profiles don't download.";
    if (stream != null && !canDownload(stream)) return downloadNotReady;
    final d = newDownload(m, v: mv, stream: stream);
    if (_s.downloadOf(d.type, d.id, d.videoId) case final had? when had.state != DownloadState.failed) {
      return had.done ? '$what is already downloaded.' : '$what is already on its way.';
    }
    final dl = Downloader.of(_s)..add(d, stream: stream);
    return 'Downloading $what  ·  Saving to ${dl.root}';
  }

  // The cast while paused, as Movies & Shows' own player shows it.
  final _casts = <String, Future<List<CastMember>>>{};
  Widget _cast(AddonVideo? v) {
    final film = _item0.type == 'movie';
    final id = v?.id ?? widget.args.videoId;
    return FutureBuilder(
      future: _casts[id] ??= _s.watchCast(film: film, videoId: id),
      builder: (_, got) => SizedBox(width: 620, child: PauseCastRow(people: got.data ?? const [], film: film)),
    );
  }

  // The cast down the left the moment it pauses, as Movies & Shows' own player.
  Widget _castSide(AddonVideo? v) {
    final film = _item0.type == 'movie';
    final id = v?.id ?? widget.args.videoId;
    return FutureBuilder(
      future: _casts[id] ??= _s.watchCast(film: film, videoId: id),
      builder: (_, got) {
        final people = got.data ?? const <CastMember>[];
        if (people.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(film ? 'In this film' : 'In this episode', style: wt(15, w: FontWeight.w700)),
            const SizedBox(height: 10),
            for (final c in people.take(8))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(width: 40, height: 54, child: c.photo == null ? const ColoredBox(color: Color(0xFF2A2A2E)) : NetImage(c.photo!, fit: BoxFit.cover, failed: const ColoredBox(color: Color(0xFF2A2A2E)))),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(14.5, w: FontWeight.w700)),
                          if (c.character case final ch?) Text(ch, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12.5, c: const Color(0xFFB0B0B8))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  // Picture in picture: the same engine moves to the pop-out over Vesper.
  bool _handed = false;
  void _popOut() {
    final a = widget.args;
    final v = _subs0.video;
    final ws = _subs0.playing ?? a.stream;
    final args = WatchPlayArgs(meta: _full ?? a.meta, videoId: v?.id ?? a.videoId, stream: ws, label: v == null ? a.label : 'S${v.season} E${v.episode}', episodeTitle: v?.title ?? a.episodeTitle, streams: a.streams);
    _handed = true;
    _save();
    popOut.host(OurPopOut(_e, GoRouter.of(context), args, [args.meta.name, ?args.label].join(' · '), onPlace: (pos, len) {
      _s.saveWatchProgress(meta: args.meta, videoId: args.videoId, posMs: keptAt(pos, len), lenMs: len.inMilliseconds, pick: StreamPick.of(ws), label: args.label);
    }));
    Navigator.of(context).maybePop();
  }
}
