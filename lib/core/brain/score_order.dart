import 'teams.dart';

// Sports shows each competition as its answer comes, the ones that matter first (the owner, 2026-12-26: the scores
// slow to load, the whole day waited for and his own competitions asked last). Pure Dart.

/// [asked] in the order to ask them: [live] (a game on, or due to have begun), then [playing] (a game that day as last
/// seen), then the rest, each by the owner's order, [mine].
List<League> scoreOrder(List<League> asked, {required Set<String> live, required Set<String> playing, required List<String> mine}) {
  final rank = {for (final (i, n) in mine.indexed) n: i}, at = {for (final (i, l) in asked.indexed) l: i};
  int tier(League l) => live.contains(l.name) ? 0 : (playing.contains(l.name) ? 1 : 2);
  return [...asked]..sort((a, b) {
    final t = tier(a) - tier(b);
    if (t != 0) return t;
    final r = (rank[a.name] ?? 9999) - (rank[b.name] ?? 9999);
    return r != 0 ? r : at[a]! - at[b]!;
  });
}

/// Asks for [list] in order, [atOnce] at a time. [shown] once the first [soon] are in, then at most every [every]
/// while more come: a redraw for each of a hundred would hold the screen.
Future<void> askInOrder<T>(List<T> list, Future<void> Function(T) ask, {required int atOnce, required bool Function() stop, void Function()? shown, int soon = 1, Duration every = const Duration(milliseconds: 1200)}) async {
  final watch = Stopwatch()..start();
  var next = 0, done = 0, told = -1;
  Future<void> worker() async {
    while (next < list.length && !stop()) {
      await ask(list[next++]);
      done++;
      if (shown == null || stop() || done < soon || done == list.length || (told >= 0 && watch.elapsedMilliseconds - told < every.inMilliseconds)) continue;
      told = watch.elapsedMilliseconds;
      shown();
    }
  }

  await Future.wait([for (var n = 0; n < atOnce; n++) worker()]);
}
