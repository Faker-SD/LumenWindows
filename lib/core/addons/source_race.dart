import 'dart:async';

import 'package:http/http.dart' as http;

import 'streams.dart';

/// Those that may take [chosen]'s place in the race. [ownOnly] ("First addon in my list"): only its own addon's, so a
/// quicker addon below it never does (the owner, 2026-12-26: the second in his list always played).
/// [asSharp] ("First addon, best quality"): nor a quicker one of a lower quality.
List<WatchStream> raceRivals(WatchStream chosen, List<WatchStream> ranked, {required bool ownOnly, bool asSharp = false}) => [
  for (final x in ranked)
    if (x.url != chosen.url && (!ownOnly || x.addonName == chosen.addonName) && (!asSharp || (x.quality ?? 0) >= (chosen.quality ?? 0))) x,
];

/// Which of a few streams answers first, so a film opens on a server that is awake (the owner, 2026-12-22: "que
/// cargue todo más rápido"; the phone races its sources the same way). [first] keeps its place when it answers
/// within [grace]; otherwise the first of the others to answer goes, and with none answering, [first] still does.
/// Only the stream's own server is asked, for its first byte; nothing else leaves, and no address is logged.
Future<WatchStream> raceStreams(WatchStream first, List<WatchStream> others, {Duration grace = const Duration(milliseconds: 1200), Duration most = const Duration(seconds: 4), http.Client? client}) async {
  bool web0(WatchStream s) => s.url != null && (s.url!.startsWith('http://') || s.url!.startsWith('https://'));
  final all = [first, ...others.where((s) => web0(s) && s.url != first.url).take(2)];
  if (all.length < 2 || !web0(first)) return first;
  final web = client ?? http.Client();
  final answered = <WatchStream>[];
  final done = Completer<void>();
  var over = false;
  Future<void> ask(WatchStream s) async {
    try {
      final req = http.Request('GET', Uri.parse(s.url!))..headers.addAll({...s.headers, 'Range': 'bytes=0-0'});
      final res = await web.send(req).timeout(most);
      unawaited(res.stream.listen((_) {}).cancel());
      if (res.statusCode < 400) {
        answered.add(s);
        if (identical(s, first) && !done.isCompleted) done.complete();
      }
    } on Object {
      // not awake, or refused: not chosen
    }
  }

  final asks = [for (final s in all) ask(s)];
  try {
    await Future.any([done.future, Future<void>.delayed(grace)]);
    if (answered.contains(first)) return first;
    // the first one past its grace: whichever answers next, else everyone given up on
    await Future.any([Future.wait(asks), Future.doWhile(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return answered.isEmpty && !over;
    })]).timeout(most, onTimeout: () => <void>[]);
    return answered.isEmpty ? first : answered.first;
  } finally {
    over = true; // with no server answering, the look every 50 ms went on for good
    if (client == null) Timer(most, web.close);
  }
}
