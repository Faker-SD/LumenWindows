import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';

import '../core/data/capture_data.dart';
import '../core/data/multi_try_data.dart';
import '../core/engine.dart';
import '../core/sources/failure.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

// Multi is tried, not refused: many providers report fewer streams than they
// allow, so one stream is a reason to try a second tile and see.

const tryTitle = 'Try Multi with a second channel';
const tryBody = 'Your account says one stream at a time. Many allow more. Add a second channel to find out. If your provider turns it away, that tile will say so.';

/// Looks at the tiles every couple of seconds. Tiles from one source that keep
/// a moving picture together raise what Multi allows for it, and a tile that
/// gave up while another from its source plays on is told why.
class MultiWatch {
  MultiWatch(this.store, this.tiles, this.say) {
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
  }

  final Store store;

  /// Each tile's source and engine.
  final List<(int, Engine)> Function() tiles;
  final void Function(String) say;

  /// Tiles that gave up, with the words to show on them.
  final problems = ValueNotifier<Map<Engine, String>>(const {});
  final _tally = TogetherTally();
  final _last = <Engine, Duration>{};
  late final Timer _timer;

  String? problemOf(Engine e) => e.failed.value ? problems.value[e] : null;

  void _tick() {
    final all = tiles();
    final showing = <int, int>{};
    final seen = <Engine, Duration>{};
    for (final (src, e) in all) {
      final at = e.player.state.position;
      // A picture counts only while it moves: a stall holds its last frame.
      if (e.started && !e.failed.value && e.status.value == null && at != _last[e]) showing[src] = (showing[src] ?? 0) + 1;
      seen[e] = at;
    }
    _last
      ..clear()
      ..addAll(seen);
    for (final w in _tally.see(showing, DateTime.now()).entries) {
      final note = store.noteWorked(w.key, w.value);
      if (note != null) say(note);
    }
    final next = <Engine, String>{};
    for (final (src, e) in all.where((t) => t.$2.failed.value)) {
      final told = problems.value[e];
      final limit = store.multiLimit(src);
      final open = all.where((t) => t.$1 == src).length + store.recordingsOn(src);
      if (told != null) {
        next[e] = told;
      } else if ((showing[src] ?? 0) > 0 && (limit == null || open > limit)) {
        next[e] = tileLimitText;
      }
    }
    if (!mapEquals(next, problems.value)) problems.value = next;
  }

  void dispose() {
    _timer.cancel();
    problems.dispose();
  }
}

/// Asks before a tile would pass a source's limit. A limit that is one, or that
/// only came from what worked here, is worded as something to try.
Future<bool> askPastLimit(BuildContext context, {required String name, required int limit, required int total, required bool tryIt}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(tryIt ? 'Try one more stream?' : 'Over your stream limit', style: ts(19, w: FontWeight.w600)),
      content: Text(
        tryIt
            ? '$name says $limit at a time, and this would use $total. Many accounts allow more than they say, so it is worth a try. If your provider turns a tile away, that tile will say so and the others keep playing.'
            : '$name allows $limit at a time, and this would use $total. Your provider may refuse the extra stream or stop another one.',
        style: ts(15, c: Ink0.dim),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text(tryIt ? 'Try it' : 'Add anyway')),
      ],
    ),
  );
  return ok == true;
}

/// What a tile says over its picture: opening, reconnecting, or why it stopped.
class TileNote extends StatelessWidget {
  const TileNote(this.engine, this.watch, {required this.onRemove, super.key});
  final Engine engine;
  final MultiWatch watch;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([engine.status, engine.failed, watch.problems]),
    builder: (_, _) {
      final problem = watch.problemOf(engine);
      if (problem == null) {
        final msg = engine.failed.value ? 'Not responding' : engine.status.value;
        return msg == null ? const SizedBox.shrink() : Center(child: Text(msg, style: ts(14, c: Ink0.dim)));
      }
      return ColoredBox(
        color: Ink0.bg.withValues(alpha: 0.7),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 44),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(problem, textAlign: TextAlign.center, style: ts(14, w: FontWeight.w500)),
                    const SizedBox(height: 8),
                    if (isTv)
                      Text('Press OK to remove this tile, or hold OK to try again.', textAlign: TextAlign.center, style: ts(13, c: Ink0.dim))
                    else
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(onPressed: onRemove, child: const Text('Remove tile')),
                          const SizedBox(width: 6),
                          TextButton(onPressed: engine.retry, child: const Text('Try again')),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The invitation shown while an account that says one stream has one tile.
class MultiTryNote extends StatelessWidget {
  const MultiTryNote({super.key});
  @override
  Widget build(BuildContext context) => Pane0(
    radius: 14,
    pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: Row(
      children: [
        const Icon(Icons.add_to_queue_rounded, size: 18, color: Ink0.dim),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tryTitle, style: ts(14.5, w: FontWeight.w600)),
              Text(tryBody, style: ts(13.5, c: Ink0.dim)),
            ],
          ),
        ),
      ],
    ),
  );
}
