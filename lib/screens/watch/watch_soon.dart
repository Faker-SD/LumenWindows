import 'package:http/http.dart' as http;

import '../../core/addons/stremio.dart';
import '../../core/addons/vesper_catalog_meta.dart' show imdbIdPattern, spotlightCount;
import '../../core/addons/watch_release.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/addon_data.dart';
import '../../core/data/catalog_data.dart';
import '../../core/data/profile_data.dart';
import '../../core/data/release_data.dart';
import '../../core/store.dart';

// Look, "Hide films not out yet" (the owner's ask, 2026-11-10): films whose
// poster would say Coming soon or Coming to cinemas leave Home's rows and its
// banner. A year still ahead is known at once; anything else is asked of TMDB
// through Vesper Catalog, the same answer the poster's tag uses, and goes once
// it is known.

const watchHideSoonPref = 'watch.hide_soon';

/// Look, "Banner from": '' for the first row on Home, '*' for every row in
/// turn, or one row's key.
const watchHeroPref = 'watch.hero';

extension WatchSoon on Store {
  bool get hideSoon => watchPref(watchHideSoonPref) == '1';
  String get heroFrom => watchPref(watchHeroPref) ?? '';
}

// Films found to be not out yet, and those found to be out, this run.
final _soon = <String>{};
final _out = <String>{};
final _asking = <String>{};

/// Forgets what was found. For tests.
void forgetWatchSoon() {
  _soon.clear();
  _out.clear();
  _asking.clear();
}

bool _yearAhead(MetaPreview m, DateTime now) {
  final y = int.tryParse((m.releaseInfo ?? '').split(RegExp(r'\D')).first);
  return y != null && y > now.year;
}

/// Whether [m] is known now to be not out yet.
bool watchNotOut(MetaPreview m, {DateTime? now}) => m.type == 'movie' && (_soon.contains(m.id) || _yearAhead(m, now ?? DateTime.now()));

/// [items] without the films known not to be out yet, when the person asked
/// for that. Asks about the others it can, and calls [onFound] once any
/// answer takes a film away.
List<MetaPreview> withoutSoon(Store s, List<MetaPreview> items, void Function() onFound) {
  if (!s.hideSoon) return items;
  final now = DateTime.now().toUtc();
  for (final m in items) {
    if (m.type != 'movie' || _soon.contains(m.id) || _out.contains(m.id) || _asking.contains(m.id)) continue;
    if (_yearAhead(m, now) || !imdbIdPattern.hasMatch(m.id) || !mayBeInCinemas(null, m.releaseInfo, now)) continue;
    _asking.add(m.id);
    s.filmRelease(m.id).then((r) {
      _asking.remove(m.id);
      final note = r == null ? null : releaseNote(r, now);
      if (note != null && note.tag != 'In cinemas') {
        _soon.add(m.id);
        onFound();
      } else if (r != null) {
        _out.add(m.id);
      }
    });
  }
  return [
    for (final m in items)
      if (!watchNotOut(m, now: now)) m,
  ];
}

/// The titles for Home's banner, as Look's "Banner from" says: the first row
/// shown, one row by its key, or a few from every row in turn.
List<MetaPreview> heroItems(String from, List<WatchRow> shown, List<MetaPreview> Function(WatchRow) itemsOf) {
  final full = [
    for (final r in shown)
      if (itemsOf(r).isNotEmpty) r,
  ];
  if (full.isEmpty) return const [];
  if (from == '*') {
    final seen = <String>{};
    final out = <MetaPreview>[];
    for (var i = 0; i < 3; i++) {
      for (final r in full) {
        final items = itemsOf(r);
        if (i < items.length && seen.add(items[i].id)) out.add(items[i]);
      }
    }
    return out;
  }
  final one = from.isEmpty ? null : full.where((r) => r.key == from).firstOrNull;
  return itemsOf(one ?? full.first);
}

// The spotlight's films, kept a few hours, and when they were asked for.
List<MetaPreview>? _spot;
DateTime? _spotAt;
var _spotBusy = false;

/// Movies' spotlight, the same on the PC, the TV and the phone (the owner, 2026-12-22): the newest films most
/// watched, 10 of them, from Lumen Catalog; [rows] until they come, with no TMDB key, or on a Kids profile.
/// [changed] is told once they have come.
List<MetaPreview> spotlightOr(Store s, void Function() changed, List<MetaPreview> rows) {
  if (s.kidsMode) return rows;
  if (!_spotBusy && (_spotAt == null || DateTime.now().difference(_spotAt!) > const Duration(hours: 3))) {
    _spotBusy = true;
    _loadSpot(s).then((got) {
      _spotBusy = false;
      _spotAt = DateTime.now();
      if (got.isNotEmpty) {
        _spot = got;
        changed();
      }
    });
  }
  final kept = _spot;
  return kept == null || kept.isEmpty ? rows : kept;
}

Future<List<MetaPreview>> _loadSpot(Store s) async {
  final web = http.Client();
  try {
    final c = await s.vesperCatalog(web);
    if (c == null) return const [];
    final (json, _) = await c.fetchText('catalog/movie/vc.spotlight.json');
    return parseMetas(json).where((m) => m.background != null).take(spotlightCount).toList();
  } catch (_) {
    return const [];
  } finally {
    web.close();
  }
}
