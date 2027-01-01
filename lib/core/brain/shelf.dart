/// The Library's lists, pure, the same on the PC, the phone and the TV (ShelfRules.java there):
/// which list a title of yours is on. They sort themselves; one put on a list by hand stays there till it's watched again.
library;

import 'calendar.dart';

enum Shelf {
  watching('Watching'),
  plan('Plan to watch'),
  hold('On hold'),
  completed('Completed'),
  dropped('Dropped');

  const Shelf(this.label);
  final String label;

  static Shelf? of(String name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return null;
  }
}

/// What was said by hand of a title: a list's name, [off] (out of the Library), or nothing (sorted by itself again).
/// With its name and poster, so it can be shown on a device that never had it.
class ShelfMark {
  static const off = 'off';
  final String list, type, name, poster;
  final int at;
  const ShelfMark(this.list, this.at, this.type, this.name, this.poster);

  List<Object> toJson() => [list, at, type, name, poster];
  static ShelfMark? of(Object? j) => j is List && j.length >= 5 && j[1] is num ? ShelfMark('${j[0]}', (j[1] as num).toInt(), '${j[2]}', '${j[3]}', '${j[4]}') : null;

  static Map<String, ShelfMark> read(Object? j) => {
        if (j is Map)
          for (final e in j.entries)
            if (of(e.value) case final m?) '${e.key}': m,
      };
  static Map<String, Object> write(Map<String, ShelfMark> m) => {for (final e in m.entries) e.key: e.value.toJson()};
}

/// This device's and the account's together, the later word on each title; the newest [most] kept.
Map<String, ShelfMark> joinMarks(Map<String, ShelfMark> mine, Map<String, ShelfMark> theirs, {int most = 2000}) {
  final out = {...theirs};
  mine.forEach((id, m) {
    if (out[id] == null || m.at > out[id]!.at) out[id] = m;
  });
  if (out.length <= most) return out;
  final l = out.entries.toList()..sort((a, b) => b.value.at - a.value.at);
  return Map.fromEntries(l.take(most));
}

bool sameMarks(Map<String, ShelfMark> a, Map<String, ShelfMark> b) => a.length == b.length && a.entries.every((e) => b[e.key]?.at == e.value.at && b[e.key]?.list == e.value.list);

/// The list a title is on, or null when it's on none. [at] is when it was last watched (0: never): watched after it
/// was put somewhere by hand, it sorts itself again.
Shelf? shelfOf({ShelfMark? mark, required int at, required bool saved, required bool started, required bool done}) {
  if (mark != null && mark.list.isNotEmpty && mark.at >= at) {
    if (mark.list == ShelfMark.off) return null;
    final s = Shelf.of(mark.list);
    if (s != null) return s;
  }
  if (done) return Shelf.completed;
  if (started) return Shelf.watching;
  return saved ? Shelf.plan : null;
}

/// The last episode out by [today], the specials aside; null when none is out.
AirEp? lastOut(Iterable<AirEp> eps, DateTime today) {
  AirEp? last;
  for (final e in eps) {
    if (e.season <= 0) continue;
    final d = airDay(e.released);
    if (d == null || daysTo(d, today) > 0) continue;
    if (last == null || e.season > last.season || (e.season == last.season && e.episode > last.episode)) last = e;
  }
  return last;
}

/// A series seen to its end: its last episode out is seen, and no other has a date yet. One with more to come is still
/// being watched, and goes back to Watching by itself when a new season gets its date.
bool seenToTheEnd(Iterable<AirEp> eps, DateTime today, bool Function(String id) seen) {
  final last = lastOut(eps, today);
  if (last == null || !seen(last.id)) return false;
  for (final e in eps) {
    final d = e.season <= 0 ? null : airDay(e.released);
    if (d != null && daysTo(d, today) > 0) return false;
  }
  return true;
}
