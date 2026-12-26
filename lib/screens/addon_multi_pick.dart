import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/addons/streams.dart';
import '../core/brain/addon_events.dart';
import '../core/addons/watch_streams.dart';
import '../core/db.dart' show Row0;
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';

// Multi's pickers, kept apart so addon_multi.dart stays under the size convention: an addon's event picked by
// hand when a game's names didn't find it, and one of a game's streams.

/// The addons' live events, with a box to find one: the one picked, or null.
Future<AddonEvent?> pickAddonEvent(BuildContext context, List<AddonEvent> all, String game) => showDialog<AddonEvent>(
  context: context,
  builder: (c) {
    var q = '';
    return StatefulBuilder(
      builder: (c, set) {
        final words = q.trim().toLowerCase();
        final l = words.isEmpty ? all : all.where((e) => '${e.meta.name} ${e.meta.description ?? ''} ${e.addonName}'.toLowerCase().contains(words)).toList();
        return AlertDialog(
          backgroundColor: Ink0.panel,
          title: Text('Which one is $game?', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(18, w: FontWeight.w800)),
          content: SizedBox(
            width: 560,
            height: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Lumen didn\'t find it by its names. Pick it from what your addons have on:', style: ts(13.5, c: Ink0.dim)),
                const SizedBox(height: 10),
                TextField(
                  autofocus: true,
                  onChanged: (v) => set(() => q = v),
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Find a team or a league', isDense: true),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: l.isEmpty
                      ? Center(child: Text(all.isEmpty ? 'Your addons have nothing on right now.' : 'Nothing by that name.', style: ts(14, c: Ink0.dim)))
                      : ListView(
                          children: [
                            for (final e in l)
                              ListTile(
                                title: Text(e.meta.name.trim().isNotEmpty ? e.meta.name : ((e.meta.description ?? '').trim().isNotEmpty ? e.meta.description! : 'An event'), maxLines: 2, overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  [e.addonName, if ((e.meta.description ?? '').isNotEmpty) e.meta.description!].join('  ·  '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ts(12.5, c: Ink0.dim),
                                ),
                                trailing: const Icon(Icons.add_rounded),
                                onTap: () => Navigator.pop(c, e),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  },
);

/// One of a game's streams to play: the one picked, or null.
Future<WatchStream?> pickStream(BuildContext context, List<WatchStream> l, String title) => showDialog<WatchStream>(
  context: context,
  builder: (c) => AlertDialog(
    backgroundColor: Ink0.panel,
    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(18, w: FontWeight.w800)),
    content: SizedBox(
      width: 520,
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final w in l)
            ListTile(
              title: Text(w.label.isEmpty ? w.addonName : w.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(w.lines.join('  '), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.dim)),
              onTap: () => Navigator.pop(c, w),
            ),
        ],
      ),
    ),
  ),
);

/// A game's minute ("67'", "HT", "3:12 - 4th") first in its row, in red, to choose by it (the owner, 2026-12-26).
class GameMinute extends StatelessWidget {
  const GameMinute(this.game, {super.key});
  final Row0 game;

  /// What it takes of the row, the gap after it too.
  static const room = 74.0;

  @override
  Widget build(BuildContext context) {
    final clock = '${game['clock'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: SizedBox(
        width: room - 10,
        child: Text(clock.isEmpty ? 'LIVE' : clock, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w800, c: Ink0.live)),
      ),
    );
  }
}

/// The games on now to add one, each with both crests (the owner, 2026-12-08): the board's at once, then every
/// other league's as [more] brings them, with a spinner till then. [free] leaves out a game in already.
Future<Row0?> pickLiveGame(BuildContext context, List<Row0> live, {Future<List<Row0>>? more, ValueListenable<List<Row0>>? some, bool Function(Row0)? free}) => showDialog<Row0>(
  context: context,
  builder: (c) => AlertDialog(
    backgroundColor: Ink0.panel,
    title: Text('Add a game on now', style: ts(18, w: FontWeight.w800)),
    content: SizedBox(
      width: 560,
      height: 460,
      child: FutureBuilder<List<Row0>>(
        future: more,
        builder: (c, snap) => ValueListenableBuilder<List<Row0>>(
          valueListenable: some ?? ValueNotifier(const []),
          builder: (c, sofar, _) {
          final waiting = more != null && snap.connectionState != ConnectionState.done;
          final seen = <String>{};
          final l = [
            for (final x in [...live, ...sofar, ...?snap.data])
              if ((free?.call(x) ?? true) && seen.add('${x['home']}|${x['away']}')) x,
          ];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (waiting)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2.2, color: accentNow)),
                  const SizedBox(width: 10),
                  Text('Finding the games in every league…', style: ts(13.5, c: Ink0.dim)),
                ]),
              ),
            Expanded(
              child: l.isEmpty
                  ? Center(child: Text(waiting ? '' : 'No game on right now.', style: ts(14, c: Ink0.dim)))
                  : ListView(children: [
                      for (final x in l)
                        ListTile(
                          leading: SizedBox(
                            width: 68 + GameMinute.room,
                            child: Row(children: [
                              GameMinute(x),
                              TeamCrest(x['home_logo'] as String?, '${x['home'] ?? ''}', short: x['home_short'] as String?, size: 30),
                              const SizedBox(width: 6),
                              TeamCrest(x['away_logo'] as String?, '${x['away'] ?? ''}', short: x['away_short'] as String?, size: 30),
                            ]),
                          ),
                          title: Text('${x['home'] ?? ''} v ${x['away'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${x['league'] ?? ''}', style: ts(12.5, c: Ink0.dim)),
                          trailing: Icon(Icons.add_rounded, color: accentNow),
                          onTap: () => Navigator.pop(c, x),
                        ),
                    ]),
            ),
          ]);
          },
        ),
      ),
    ),
  ),
);

/// Where an addon's event is asked for its streams.
List<({String type, String id})> asksOf(List<AddonEvent> l) => [for (final e in l) (type: e.meta.type, id: e.meta.id)];

/// A stream found for a game, with the event it came from.
typedef FoundStream = ({WatchStream? w, String type, String id});

/// A stream the addon says runs under 1 Mbps: its "Stream Interrupted" picture (the owner's phone, 2026-12-07).
bool slowStream(WatchStream w) {
  final m = RegExp(r'([\d.]+)\s*Mbps', caseSensitive: false).firstMatch('${w.label} ${w.lines.join(' ')}');
  final mbps = m == null ? null : double.tryParse(m.group(1)!);
  return mbps != null && mbps < 1;
}

/// Finds a game's streams in the addons and shows them as they come in (the owner, 2026-12-08: Add a game said
/// "Finding" and then nothing, and was slow): a window opens at once with a spinner, each source joins the list
/// the moment an addon answers, and a click plays it. An addon that doesn't answer is given up on, never waited
/// for. [events] null: the game's events found by its names. The one picked; null when closed, or [byHand] when
/// the names found nothing and the owner chose to pick the event himself.
Future<FoundStream?> findStreams(BuildContext context, Store s, String title, {Future<List<({String type, String id})>> Function()? events, Set<String> skip = const {}}) {
  final found = ValueNotifier<List<FoundStream>>(const []);
  final phase = ValueNotifier<String>('Finding the game in your addons…');
  final done = ValueNotifier<bool>(false);
  final none = ValueNotifier<bool>(false);
  var open = true;
  Future<void> work() async {
    final evs = await (events?.call() ?? Future.value(const <({String type, String id})>[]))
        .timeout(const Duration(seconds: 10), onTimeout: () => const <({String type, String id})>[])
        .catchError((_) => const <({String type, String id})>[]);
    if (!open) return;
    if (evs.isEmpty) {
      none.value = true;
      done.value = true;
      return;
    }
    phase.value = evs.length == 1 ? 'Finding its sources…' : 'Finding its sources in ${evs.length} places…';
    final seen = <String>{...skip};
    await Future.wait([
      for (final e in evs)
        s.loadStreams(e.type, e.id, (groups) {
          if (!open) return;
          final add = [
            for (final gr in groups)
              for (final w in gr.streams)
                if (w.playable && !w.needsTorrent && !w.junk && seen.add(w.url ?? '')) (w: w, type: e.type, id: e.id),
          ];
          if (add.isEmpty) return;
          // the slow ones (its "interrupted" picture) after the rest
          found.value = [...found.value, ...add]..sort((a, b) => (slowStream(a.w!) ? 1 : 0) - (slowStream(b.w!) ? 1 : 0));
        }).timeout(const Duration(seconds: 15), onTimeout: () {}).catchError((_) {}),
    ]);
    done.value = true;
  }

  unawaited(work());
  return showDialog<FoundStream>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: Ink0.panel,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(18, w: FontWeight.w800)),
      content: SizedBox(
        width: 540,
        height: 420,
        child: ListenableBuilder(
          listenable: Listenable.merge([found, phase, done, none]),
          builder: (c, _) {
            final l = found.value;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!done.value)
                Row(children: [
                  SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: accentNow)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(l.isEmpty ? phase.value : 'Click one to play it; more may come in.', style: ts(14, c: Ink0.dim))),
                ])
              else if (l.isNotEmpty)
                Text('Click one to play it.', style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 10),
              Expanded(
                child: l.isEmpty
                    ? Center(
                        child: !done.value
                            ? const SizedBox.shrink()
                            : Column(mainAxisSize: MainAxisSize.min, children: [
                                Text(none.value ? 'Lumen didn\'t find it by its names.' : 'No source that plays here.', style: ts(15, c: Ink0.dim)),
                                const SizedBox(height: 14),
                                FilledButton.icon(
                                  onPressed: () => Navigator.pop(c, byHand),
                                  icon: const Icon(Icons.search_rounded),
                                  label: const Text('Pick it from what your addons have on'),
                                ),
                              ]),
                      )
                    : ListView(children: [
                        for (final (i, f) in l.indexed)
                          ListTile(
                            leading: Icon(i == 0 ? Icons.play_circle_fill_rounded : Icons.play_circle_outline_rounded, color: accentNow),
                            title: Text(f.w!.label.isEmpty ? f.w!.addonName : f.w!.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text([f.w!.addonName, ...f.w!.lines].join('  '), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.dim)),
                            onTap: () => Navigator.pop(c, f),
                          ),
                      ]),
              ),
            ]);
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel'))],
    ),
  ).whenComplete(() => open = false);
}

/// [findStreams]' answer when the owner chose to pick the event by hand.
const FoundStream byHand = (w: null, type: '', id: '');
