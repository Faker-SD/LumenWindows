import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/addons/stream_headers.dart' show playAddon;
import '../core/addons/streams.dart';
import '../core/addons/stremio.dart' show MetaPreview;
import '../core/addons/watch_streams.dart';
import '../core/brain/addon_events.dart' show AddonEvent;
import '../core/data/addon_data.dart';
import '../core/data/player_prefs.dart';
import '../core/engine.dart';
import '../core/knobs.dart' show playerOnTop;
import '../core/log.dart' show vlog;
import '../core/store.dart';
import '../ui/look.dart';
import 'game_feeds.dart' show PlayingBars;
import 'guide_preview.dart' show previewsOff;
import 'popout.dart' show PreviewVolume, setPreviewVolume;
import 'watch/watch_play_args.dart';

// An addon's event played full screen from a game's page goes on in that page's preview when the player closes
// (the owner, 2026-12-21: "si le doy atrás en el add-on, que siga en el preview"), as a channel does. The link can
// hold a key, so it stays in memory only, never logged or kept.

/// The addon's event going full screen from a game's page: whose preview it goes on in when the player closes.
({String game, String event, String addon})? addonGoing;

/// The full player has [event] on, playing [url], or has moved to that source; [path] opens it again. Its game's
/// preview has it from now, and plays it once the page is on screen again. (Kept as the player closed, it never
/// was: the go page gives its place to the player, and its own future never ends. The owner's PC, 2026-12-27.)
void addonPlaysFull(String event, String url, {String? path, MetaPreview? meta, List<WatchStream>? streams}) {
  final to = addonGoing;
  if (to == null || to.event != event) return;
  final p = path ?? addonPreviews.value[to.game]?.path;
  if (p != null) keepAddonPreview(to.game, to.addon, url, p, meta: meta, streams: streams);
}

/// [e]'s streams that can play, the best first, so a click plays the event in the game's preview (the owner,
/// 2026-12-22, as on the TV). Its own addon's answer is enough: the others aren't waited for.
Future<List<WatchStream>> addonEventLinks(Store s, AddonEvent e) async {
  final prefs = StreamPrefs.read(s.watchPref);
  var groups = const <StreamGroup>[];
  final own1 = Completer<void>();
  unawaited(
    s
        .loadStreams(e.meta.type, e.meta.id, (g) {
          groups = g;
          if (!own1.isCompleted && g.any((x) => x.addonId == e.addonId && x.streams.any((w) => w.playable && !lockedStream(w)))) own1.complete();
        })
        .catchError((Object _) {})
        .whenComplete(() => own1.isCompleted ? null : own1.complete()),
  );
  await own1.future.timeout(const Duration(seconds: 25), onTimeout: () {});
  List<WatchStream> from(Iterable<StreamGroup> gs) => [for (final g in gs) for (final x in g.streams) if (x.playable && !lockedStream(x)) x];
  final own = from(groups.where((g) => g.addonId == e.addonId));
  final ready = own.isNotEmpty ? own : from(groups);
  if (ready.isEmpty) return const [];
  final ranked = rankStreams(prefs: prefs, ready);
  final best = bestStream(ranked, prefs: prefs) ?? ready.first;
  return [best, ...ranked.where((w) => !identical(w, best))];
}

/// An addon's event in a game's preview: the addon's name, the link on, how to open it by its page, and, for going
/// full screen as it plays, what it is and its streams.
typedef AddonPreview = ({String name, String url, String path, MetaPreview? meta, List<WatchStream> streams});

/// Each game's addon event left playing, by game id.
final addonPreviews = ValueNotifier<Map<String, AddonPreview>>(const {});

/// [game]'s preview plays [name]'s (the addon's) event, [url]; [path] opens it full screen again. Left out, [meta]
/// and [streams] stay as they were for the same event.
void keepAddonPreview(String game, String name, String url, String path, {MetaPreview? meta, List<WatchStream>? streams}) {
  final was = addonPreviews.value[game];
  final same = was != null && was.path == path;
  addonPreviews.value = {
    ...addonPreviews.value,
    game: (name: name, url: url, path: path, meta: meta ?? (same ? was.meta : null), streams: streams ?? (same ? was.streams : const [])),
  };
}

/// [game]'s addon preview stops (a channel was picked, or it was closed).
void stopAddonPreview(String game) {
  if (!addonPreviews.value.containsKey(game)) return;
  addonPreviews.value = {...addonPreviews.value}..remove(game);
}

/// [game]'s addon event in the preview while one is left playing, else [otherwise].
Widget withAddonPreview(String game, Widget Function() otherwise, {required void Function(String path) onFull}) => ValueListenableBuilder(
  valueListenable: addonPreviews,
  builder: (_, m, _) {
    final a = m[game];
    return a == null ? otherwise() : AddonGamePreview(game, a, key: ValueKey(a.url), onFull: () => onFull(a.path), onClose: () => stopAddonPreview(game));
  },
);

// The previews on screen, by game, so the row in the list goes full screen with the stream playing too.
final _shown = <String, _AddonGamePreviewState>{};

/// [game]'s preview goes full screen as it plays. False when there is none to go on with.
bool addonPreviewFull(String game) => _shown[game]?._full() ?? false;

// The full player's stream on its way back to its game's preview.
(String, Engine)? _back;

/// The full player closes: its stream goes on in its game's preview without opening again. False when it has none
/// to go to, and the player lets it go. Not taken in a moment (another page came), it stops.
bool giveBackAddon(String event, Engine e) {
  final to = addonGoing;
  final now = to == null ? null : addonPreviews.value[to.game];
  if (to == null || now == null || to.event != event || e.failed.value || e.current?.url != now.url) return false;
  if (_back case (_, final old)) unawaited(old.dispose());
  _back = (to.game, e);
  Timer(const Duration(seconds: 2), () {
    if (!identical(_back?.$2, e)) return;
    _back = null;
    unawaited(e.dispose());
  });
  return true;
}

/// An addon's stream in a game page's preview, silent until its key says so. The same stream goes to the full player and comes back
/// (the owner, 2026-12-27: it was already loaded, and full screen loaded it again), so neither way waits. Never
/// two at once: under another page it stops, and starts again on return.
class AddonGamePreview extends StatefulWidget {
  const AddonGamePreview(this.game, this.on, {super.key, required this.onFull, required this.onClose});
  final String game;
  final AddonPreview on;

  /// By its page, when there is no stream to carry on with.
  final VoidCallback onFull;
  final VoidCallback onClose;
  @override
  State<AddonGamePreview> createState() => _AddonGamePreviewState();
}

class _AddonGamePreviewState extends State<AddonGamePreview> {
  Engine? _e;
  StreamSubscription<Duration>? _pos;
  Timer? _wait;
  bool _on = false;
  bool _covered = false;

  /// A source shows nothing for this long, or gives up: the next.
  static const _slow = Duration(seconds: 14);

  @override
  void initState() {
    super.initState();
    _shown[widget.game] = this;
    _soon();
  }

  void _soon() => WidgetsBinding.instance.addPostFrameCallback((_) => _open());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (!shown && !_covered) {
      _covered = true;
      _let();
    } else if (shown && _covered) {
      _covered = false;
      _soon();
    }
  }

  void _open() {
    if (!mounted || _covered || _e != null) return;
    // the full player is still closing: what it plays comes in a moment
    if (playerOnTop) {
      Timer(const Duration(milliseconds: 60), _open);
      return;
    }
    if (_back case (final game, final e) when game == widget.game && e.current?.url == widget.on.url) {
      _back = null;
      return _take(e);
    }
    if (previewsOff) return;
    final s = context.storeOnce;
    final e = Engine()
      ..prefs = s.playerPrefs.noClips
      ..setBuffer(BufferSize.named(s.pref('player.buffer')));
    _take(e);
    unawaited(playAddon(e, Playable(widget.on.url, true, widget.on.meta?.name ?? widget.on.name)));
    _wait = Timer(_slow, () => _on ? null : _next());
  }

  void _take(Engine e) {
    _e = e;
    // silent here, with sound full screen (the owner, 2026-12-27: it was the other way round); its key turns it up
    setPreviewVolume(e, 0);
    _on = e.player.state.position > Duration.zero;
    _pos = e.player.stream.position.listen((p) {
      if (!_on && p > Duration.zero && mounted) setState(() => _on = true);
    });
    e.failed.addListener(_failed);
    setState(() {});
  }

  void _failed() => _e?.failed.value ?? false ? _next() : null;

  // Its next stream, after one that did not play; the last one's failure stays said.
  void _next() {
    final l = widget.on.streams;
    final i = l.indexWhere((x) => x.url == widget.on.url);
    if (!mounted || i < 0 || i + 1 >= l.length) return;
    vlog.info('player', 'An addon preview did not start; its next source');
    keepAddonPreview(widget.game, widget.on.name, l[i + 1].url!, widget.on.path);
  }

  /// Lets the stream go, or hands it over when [keep].
  Engine? _let({bool keep = false}) {
    final e = _e;
    _e = null;
    _wait?.cancel();
    unawaited(_pos?.cancel());
    e?.failed.removeListener(_failed);
    if (e != null && !keep) unawaited(e.dispose());
    return e;
  }

  bool _full() {
    final (e, a) = (_e, widget.on);
    final stream = a.streams.where((x) => x.url == a.url).firstOrNull;
    final meta = a.meta;
    if (e?.current == null || e!.failed.value || meta == null || stream == null) return false;
    _let(keep: true);
    addonGoing = (game: widget.game, event: meta.id, addon: a.name);
    unawaited(context.push('/watch/play', extra: WatchPlayArgs(meta: meta, videoId: meta.id, stream: stream, streams: a.streams, warm: e)));
    return true;
  }

  void _press() => _full() ? null : widget.onFull();

  @override
  void dispose() {
    if (identical(_shown[widget.game], this)) _shown.remove(widget.game);
    _let();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          if (e != null) GestureDetector(onTap: _press, child: e.player.view()),
          if (!_on) const Center(child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 2.5, color: Ink0.dim))),
          Positioned(
            left: 12,
            bottom: 10,
            right: 12,
            child: Row(
              children: [
                if (_on) const Padding(padding: EdgeInsets.only(right: 8), child: PlayingBars()),
                Flexible(child: Text('Preview · ${widget.on.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, w: FontWeight.w600))),
              ],
            ),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: Row(
              children: [
                if (e != null) PreviewVolume(e),
                if (e?.current case final now?) IconButton(tooltip: 'Reload, when it froze', onPressed: () => unawaited(playAddon(e!, now, fresh: true)), icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
                IconButton(tooltip: 'Watch full screen', onPressed: _press, icon: const Icon(Icons.fullscreen_rounded, color: Colors.white)),
                IconButton(tooltip: 'Stop preview', onPressed: widget.onClose, icon: const Icon(Icons.close_rounded, color: Colors.white)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
