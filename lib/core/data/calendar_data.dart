import 'dart:async';

import 'package:flutter/foundation.dart';

import '../addons/stremio.dart';
import '../addons/watch_rows.dart';
import '../brain/calendar.dart';
import '../store.dart';
import 'profile_data.dart';
import 'shelf_data.dart';
import 'watch_library_data.dart';
import 'watch_progress_data.dart';

/// Your series' coming episodes, and your saved films' day: the Library's Saved and what's being watched, their dates
/// from the addons' own details, which [watchFetch] already keeps on this PC. Nothing new is asked of anyone.
class WatchCalendar extends ChangeNotifier {
  Map<DateTime, List<Airing>> days = const {};
  bool loading = false;
  int left = 0, total = 0;
  var _gone = false;
  final _shows = <String, AirShow>{};

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }

  void _sort() {
    if (_gone) return;
    days = airings(_shows.values);
    notifyListeners();
  }

  /// A Kids profile keeps no Library, and has no calendar.
  Future<void> load(Store store) async {
    if (loading || store.kidsMode) return;
    loading = true;
    final mine = store.calendarTitles();
    total = left = mine.length;
    final ids = {for (final m in mine) m.id};
    _shows.removeWhere((id, _) => !ids.contains(id));
    notifyListeners();
    final line = List.of(mine);
    final since = Stopwatch()..start();
    Future<void> hand() async {
      while (line.isNotEmpty && !_gone && !store.closed) {
        final m = line.removeAt(0);
        try {
          final x = await store.loadMeta(m.type, m.id).timeout(const Duration(seconds: 20));
          if (x != null) _shows[m.id] = airShowOf(m, x, DateTime.now());
        } catch (_) {
          // Said nowhere: a title whose addon doesn't answer just has no day.
        }
        left--;
        if (since.elapsedMilliseconds > 400) {
          since.reset();
          _sort();
        }
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) hand()]);
    loading = false;
    left = 0;
    _sort();
  }
}

/// [m] with the days its details [x] give.
AirShow airShowOf(MetaPreview m, Meta x, DateTime now) => AirShow(
  m.id,
  m.type,
  x.name.isEmpty ? m.name : x.name,
  m.poster ?? x.poster ?? '',
  x.background ?? m.background ?? '',
  m.type == 'movie'
      ? [if (worthKeeping(x.released ?? '', now)) AirEp(m.id, 0, 0, '', '', x.released!)]
      : [
          for (final v in x.videos)
            if (v.episode != null && worthKeeping(v.released ?? '', now)) AirEp(v.id, v.season ?? 1, v.episode!, v.title, v.thumbnail ?? '', v.released!),
        ],
  now.millisecondsSinceEpoch,
);

extension CalendarData on Store {
  /// What's yours, each once: saved, then the series being watched, then those watched. At most 300.
  List<MetaPreview> calendarTitles() {
    if (kidsMode) return const [];
    final out = <String, MetaPreview>{}, quiet = quietTitles();
    for (final m in watchLibrary()) {
      if (const {'series', 'anime', 'movie'}.contains(m.type)) out.putIfAbsent(m.id, () => m);
    }
    for (final w in continueWatching(limit: 200)) {
      if (w.type != 'movie') out.putIfAbsent(w.id, () => MetaPreview(id: w.id, type: w.type, name: w.name, poster: w.poster, background: w.background));
    }
    // the shows watched and on no row any more: their new seasons come out too
    for (final w in watchHistory()) {
      if (w.type != 'movie') out.putIfAbsent(w.id, () => MetaPreview(id: w.id, type: w.type, name: w.name, poster: w.poster, background: w.background));
    }
    return out.values.where((m) => !quiet.contains(m.id)).take(300).toList();
  }
}
