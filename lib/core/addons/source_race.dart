import 'dart:async';

import 'package:http/http.dart' as http;

import 'streams.dart';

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
