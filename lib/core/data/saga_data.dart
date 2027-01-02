import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../addons/stremio.dart';
import '../addons/watch_rows.dart';
import '../brain/calendar.dart';
import '../brain/sagas.dart';
import '../store.dart';
import 'addon_data.dart';
import 'profile_data.dart';
import 'watch_progress_data.dart';

const _shownPref = 'watch.sagas_off';

/// The sagas (the owner, 2027-01-01): a list that comes with Lumen, and what the addons' own details, already kept on
/// this PC by [watchFetch], say of their seasons.
class WatchSagas extends ChangeNotifier {
  WatchSagas._();
  static final WatchSagas i = WatchSagas._();

  List<Saga> all = const [];

  /// Each series' episodes out, by season.
  Map<String, Map<int, List<String>>> seasons = {};

  /// Ids that turned out to be another title.
  final wrong = <String>{};
  final _checked = <String>{};
  Future<void>? _loading;

  Saga? of(String id) => all.where((s) => s.id == id).firstOrNull;

  Future<void> load() => _loading ??= () async {
    all = readSagas(jsonDecode(await rootBundle.loadString('assets/sagas/sagas.json')));
    notifyListeners();
  }();

  /// For tests: these, asking nothing.
  @visibleForTesting
  void show(List<Saga> l, [Map<String, Map<int, List<String>>> s = const {}]) {
    all = l;
    seasons = {...s};
    wrong.clear();
    _checked.clear();
    _loading = Future.value();
    notifyListeners();
  }

  /// The seasons of what was begun, for the row's counts.
  Future<void> begun(Store store) async {
    await load();
    final ids = {for (final s in all) ...s.series};
    final w = store.sagaWatched();
    await _ask(store, [
      for (final s in all)
        for (final t in s.titles)
          if (!t.film && ids.remove(t.id) && w.seen.containsKey('${t.type}|${t.id}')) t,
    ]);
  }

  /// A saga opened: its series' seasons read, and each title checked to be the one meant.
  Future<void> open(Store store, Saga s) => _ask(store, {for (final t in s.titles) t.id: t}.values.toList());

  Future<void> _ask(Store store, List<SagaTitle> l) async {
    final line = [for (final t in l) if (!_checked.contains(t.id)) t];
    Future<void> hand() async {
      while (line.isNotEmpty && !store.closed) {
        final t = line.removeAt(0);
        try {
          final m = await store.loadMeta(t.type, t.id).timeout(const Duration(seconds: 20));
          if (m == null) continue;
          _checked.add(t.id);
          if (!sameTitle(t, m.name, m.releaseInfo ?? '')) {
            wrong.add(t.id);
          } else if (!t.film) {
            seasons[t.id] = seasonsOut([for (final v in m.videos) AirEp(v.id, v.season ?? 1, v.episode ?? 0, '', '', v.released ?? '')], DateTime.now());
          }
          notifyListeners();
        } catch (_) {
          // no answer: its poster shows, and nothing is known of its episodes
        }
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) hand()]);
  }
}

/// "S2 · E5" from an episode's id; null for a film's.
String? _label(String id) {
  final m = RegExp(r':(\d+):(\d+)$').firstMatch(id);
  return m == null ? null : 'S${m[1]} · E${m[2]}';
}

/// Every film and episode finished, by "type|id", and how far the last one left was.
typedef SagaWatched = ({Map<String, Set<String>> seen, Map<String, double> part});

extension SagaData on Store {
  /// The row on Movies, off unless switched on in Customize: the sagas have a place of their own in the menu and a
  /// button at the top (the owner, 2027-01-01).
  bool get sagasShown => watchPref(_shownPref) == '0';
  set sagasShown(bool v) => setWatchPref(_shownPref, v ? '0' : '1');

  /// What's watched, all at once: asked title by title, two hundred sagas were a thousand questions to the database.
  SagaWatched sagaWatched() {
    final seen = <String, Set<String>>{}, part = <String, double>{};
    if (kidsMode) return (seen: seen, part: part);
    for (final r in sql('SELECT type, id, video_id, pos_ms, len_ms FROM me.watch_progress ORDER BY at')) {
      final len = r['len_ms'] as int, pos = r['pos_ms'] as int;
      if (len > 0 && pos >= len * watchDoneAt) {
        (seen['${r['type']}|${r['id']}'] ??= {}).add(r['video_id'] as String);
      } else if (len > 0) {
        part['${r['type']}|${r['id']}'] = pos / len;
      }
    }
    return (seen: seen, part: part);
  }

  /// (seen, all) of a saga's titles.
  /// Those begun, first in the row and in "Started".
  bool Function(Saga s) sagasBegun(SagaWatched w) {
    final seasons = seasonsSeen(w.seen.values.expand((x) => x));
    return (s) => sagaBegun(s, sagaCount(s, w), seasons);
  }

  (int, int) sagaCount(Saga s, SagaWatched w) {
    final d = sagaDone(s.titles, w);
    return (d.values.where((x) => x >= 1).length, d.length);
  }

  /// How far through each of [l], 0 to 1, by [SagaTitle.key].
  Map<String, double> sagaDone(Iterable<SagaTitle> l, [SagaWatched? watched]) {
    final w = watched ?? sagaWatched();
    return {
      for (final t in l)
        if (!WatchSagas.i.wrong.contains(t.id))
          t.key: () {
            final had = w.seen['${t.type}|${t.id}'] ?? const <String>{};
            final part = t.film && !had.contains(t.id) ? w.part['${t.type}|${t.id}'] ?? 0.0 : 0.0;
            return stopDone(t, seen: had.contains, out: WatchSagas.i.seasons[t.id], part: part);
          }(),
    };
  }

  /// Seen or not, by hand: a film, or every episode out of a season.
  void markSaga(SagaTitle t, bool seen) {
    final ids = t.film ? [t.id] : episodesOf(t, WatchSagas.i.seasons[t.id]);
    if (!seen) return markUnwatched(t.type, t.id, ids);
    final had = watchedVideos(t.type, t.id);
    final meta = MetaPreview(id: t.id, type: t.type, name: t.name, poster: t.poster, background: t.wide);
    markWatched(meta, [
      for (final id in ids)
        if (!had.contains(id)) (id, _label(id)),
    ]);
  }
}
