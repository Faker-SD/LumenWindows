import 'dart:convert';

import '../addons/stremio.dart';
import '../brain/shelf.dart';
import '../store.dart';
import 'addon_data.dart';
import 'profile_data.dart';
import 'watch_library_data.dart';
import 'watch_progress_data.dart';

/// What was put on a list by hand: a small setting of this profile's own, and the account's row "shelf".
const shelfMarksPref = 'watch.shelf_marks';

/// A title in the Library: the list it's on, and where you are in it.
class ShelfTitle {
  const ShelfTitle(this.meta, this.shelf, this.at, {this.byHand = false, this.saved = false, this.place});
  final MetaPreview meta;
  final Shelf shelf;

  /// When it was last touched: watched, or put on its list. 0 for one only saved.
  final int at;
  final bool byHand, saved;

  /// Where it was left, when it's part way through or its next episode waits.
  final WatchProgress? place;
}

/// The Library's lists (the owner, 2027-01-01): what's saved, being watched and watched, each sorted by itself or put
/// where the person says (core/brain/shelf.dart). A Kids profile keeps none.
extension ShelfData on Store {
  Map<String, ShelfMark> shelfMarks() {
    final raw = watchPref(shelfMarksPref);
    if (raw == null || raw.isEmpty) return {};
    try {
      return ShelfMark.read(jsonDecode(raw));
    } on FormatException {
      return {};
    }
  }

  void putShelfMarks(Map<String, ShelfMark> m) => setWatchPref(shelfMarksPref, jsonEncode(ShelfMark.write(m)));

  /// Puts [m] on [list] by hand; '' sorts it by itself again, [ShelfMark.off] takes it out of the Library.
  void putOnShelf(MetaPreview m, String list) {
    if (kidsMode) return;
    final poster = m.poster;
    putShelfMarks({...shelfMarks(), m.id: ShelfMark(list, DateTime.now().millisecondsSinceEpoch, m.type, m.name, poster == null || holdsAddonLink(poster) ? '' : poster)});
    final saved = inLibrary(m.type, m.id);
    if (list == Shelf.plan.name && !saved) saveToLibrary(m);
    if (list == ShelfMark.off && saved) removeFromLibrary(m.type, m.id);
  }

  /// The bookmark, pressed: saved, it's back in the Library; taken off, it isn't planned any more.
  void bookmark(MetaPreview m, bool on) {
    on ? saveToLibrary(m) : removeFromLibrary(m.type, m.id);
    final marks = shelfMarks(), was = marks[m.id];
    if (was == null || was.list != (on ? ShelfMark.off : Shelf.plan.name)) return;
    putShelfMarks({...marks, m.id: ShelfMark('', DateTime.now().millisecondsSinceEpoch, was.type, was.name, was.poster)});
  }

  /// Everything of this profile's, the last touched first.
  List<ShelfTitle> shelf() {
    if (kidsMode) return const [];
    final marks = shelfMarks();
    final saved = {for (final m in watchLibrary()) m.id: m};
    final going = {for (final w in continueWatching(limit: 500, ask: false)) w.id: w};
    final done = {for (final w in watchHistory(limit: 1000)) w.id: w};
    final ended = {for (final r in sql('SELECT id, after_id FROM me.watch_up_next WHERE video_id IS NULL AND hidden = 0')) '${r['id']}|${r['after_id']}'};
    final out = <ShelfTitle>[];
    for (final id in {...going.keys, ...saved.keys, ...done.keys, ...marks.keys}) {
      final w = going[id], s = saved[id], d = done[id], m = marks[id];
      final name = [s?.name, w?.name, d?.name, m?.name].firstWhere((x) => x != null && x.isNotEmpty, orElse: () => null);
      if (name == null) continue; // watched elsewhere, its name not read yet
      final type = s?.type ?? w?.type ?? d?.type ?? m!.type;
      // part way through something: watching, even one seen to its end before
      final part = w != null && !w.upNext;
      final finished = !part && d != null && (type == 'movie' || (w == null && ended.contains('$id|${d.videoId}')));
      final at = [w?.at ?? 0, d?.at ?? 0].reduce((a, b) => a > b ? a : b);
      final on = shelfOf(mark: m, at: at, saved: s != null, started: w != null || d != null, done: finished);
      if (on == null) continue;
      final hand = m != null && m.list.isNotEmpty && m.at >= at;
      final poster = [s?.poster, w?.poster, d?.poster, m?.poster].firstWhere((x) => x != null && x.isNotEmpty, orElse: () => null);
      out.add(
        ShelfTitle(
          MetaPreview(id: id, type: type, name: name, poster: poster, background: s?.background ?? w?.background, releaseInfo: s?.releaseInfo),
          on,
          hand ? m.at : at,
          byHand: hand,
          saved: s != null,
          place: w ?? d,
        ),
      );
    }
    // the saved ones keep their own order, the newest first, among those never watched
    final order = {for (final (n, id) in saved.keys.indexed) id: n};
    out.sort((a, b) => a.at != b.at ? b.at.compareTo(a.at) : (order[a.meta.id] ?? 1 << 20).compareTo(order[b.meta.id] ?? 1 << 20));
    return out;
  }

  /// Dropped, or out of the Library, and not watched since: nothing of theirs on the calendar.
  Set<String> quietTitles() => {
    for (final e in shelfMarks().entries)
      if (e.value.list == Shelf.dropped.name || e.value.list == ShelfMark.off)
        if (e.value.at >= ((sql('SELECT MAX(at) m FROM me.watch_progress WHERE id = ?', [e.key]).first['m'] as int?) ?? 0)) e.key,
  };
}
