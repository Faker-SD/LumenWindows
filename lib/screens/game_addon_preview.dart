import 'dart:async';

import 'package:flutter/material.dart';

import '../core/addons/streams.dart';
import '../core/addons/watch_streams.dart';
import '../core/brain/addon_events.dart' show AddonEvent;
import '../core/data/addon_data.dart';
import '../core/store.dart';
import '../ui/look.dart';
import 'game_feeds.dart' show PlayingBars;
import 'watch/watch_preview_deck.dart';

// An addon's event played full screen from a game's page goes on in that page's preview when the player closes
// (the owner, 2026-12-21: "si le doy atrás en el add-on, que siga en el preview"), as a channel does. The link can
// hold a key, so it stays in memory only, never logged or kept.

/// The addon's event going full screen from a game's page: whose preview it goes on in when the player closes.
({String game, String event, String addon})? addonGoing;

/// The full player has [event] on, playing [url], or has moved to that source; [path] opens it again. Its game's
/// preview has it from now, and plays it once the page is on screen again. (Kept as the player closed, it never
/// was: the go page gives its place to the player, and its own future never ends. The owner's PC, 2026-12-27.)
void addonPlaysFull(String event, String url, {String? path}) {
  final to = addonGoing;
  if (to == null || to.event != event) return;
  final p = path ?? addonPreviews.value[to.game]?.path;
  if (p != null) keepAddonPreview(to.game, to.addon, url, p);
}

/// The link of [e]'s best stream from the addon that listed it, unlocked first; null when it has none. Asked here
/// so a click plays the event in the game's preview (the owner, 2026-12-22, as on the TV).
Future<String?> addonEventLink(Store s, AddonEvent e) async => (await addonEventLinks(s, e)).firstOrNull?.url;

/// [e]'s streams that can play, the best first. Its own addon's answer is enough: the others aren't waited for.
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

/// Each game's addon event left playing, by game id.
final addonPreviews = ValueNotifier<Map<String, ({String name, String url, String path})>>(const {});

/// [game]'s preview plays [name]'s (the addon's) event, [url]; [path] opens it full screen again.
void keepAddonPreview(String game, String name, String url, String path) => addonPreviews.value = {...addonPreviews.value, game: (name: name, url: url, path: path)};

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
    return a == null ? otherwise() : AddonGamePreview(a.url, a.name, key: ValueKey(a.url), onFull: () => onFull(a.path), onClose: () => stopAddonPreview(game));
  },
);

/// An addon's stream in a game page's preview, with sound, as it was left. It plays only while the page is on
/// screen, so it never sounds under the full player.
class AddonGamePreview extends StatefulWidget {
  const AddonGamePreview(this.url, this.name, {super.key, required this.onFull, required this.onClose});
  final String url;
  final String name;
  final VoidCallback onFull;
  final VoidCallback onClose;
  @override
  State<AddonGamePreview> createState() => _AddonGamePreviewState();
}

class _AddonGamePreviewState extends State<AddonGamePreview> {
  PreviewDeck? _deck;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    if (on && _deck == null) {
      final d = _deck = makePreviewDeck()..showing.addListener(_seen);
      unawaited(d.setSound(true).then((_) => d.open(widget.url, 0)));
    } else if (!on && _deck != null) {
      _let();
    }
  }

  void _seen() {
    if (mounted) setState(() {});
  }

  void _let() {
    final d = _deck;
    _deck = null;
    d?.showing.removeListener(_seen);
    if (d != null) unawaited(d.stop().then((_) => d.dispose()));
  }

  @override
  void dispose() {
    _let();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = _deck;
    final on = d?.showing.value ?? false;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          if (d != null) GestureDetector(onTap: widget.onFull, child: d.view()),
          if (!on) const Center(child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 2.5, color: Ink0.dim))),
          Positioned(
            left: 12,
            bottom: 10,
            right: 90,
            child: Row(
              children: [
                if (on) const Padding(padding: EdgeInsets.only(right: 8), child: PlayingBars()),
                Flexible(child: Text('Preview · ${widget.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, w: FontWeight.w600))),
              ],
            ),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: Row(
              children: [
                IconButton(tooltip: 'Watch full screen', onPressed: widget.onFull, icon: const Icon(Icons.fullscreen_rounded, color: Colors.white)),
                IconButton(tooltip: 'Stop preview', onPressed: widget.onClose, icon: const Icon(Icons.close_rounded, color: Colors.white)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
