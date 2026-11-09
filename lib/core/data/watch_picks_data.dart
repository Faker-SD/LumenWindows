import '../addons/addon_client.dart';
import '../addons/stremio.dart';
import '../addons/watch_picks.dart';
import '../addons/watch_rows.dart';
import '../store.dart';
import 'addon_data.dart';
import 'profile_data.dart';
import 'watch_progress_data.dart' show watchDoneAt;

// Kept replies are read as they are: picks never ask an addon for anything.
const _forever = Duration(days: 36500);

// Only the latest titles have their kept details read for genres.
const _detailsFor = 20;

/// What the Search page's picks are worked out from, read from the database.
extension WatchPicksData on Store {
  /// The person's signals, the kept Home rows and their genre options. Nothing
  /// is fetched: a row or a title's details count only once they are kept.
  Future<({PickInput input, List<WatchRow> rows})> watchPickInput({List<String> searches = const []}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (kidsMode) return (input: PickInput(nowMs: now), rows: const <WatchRow>[]);
    final addons = watchAddons(enabledOnly: true);
    final rows = await _keptRows(addons);
    final known = <String, List<String>>{
      for (final r in rows)
        for (final m in r.items)
          if (m.genres.isNotEmpty) m.id: m.genres,
    };
    final signals = _signals();
    for (final (i, s) in signals.indexed) {
      final genres = (i < _detailsFor ? await _keptGenres(addons, s.title) : null) ?? known[s.title.id];
      if (genres == null || genres.isEmpty) continue;
      final t = s.title;
      signals[i] = PickSignal(title: MetaPreview(id: t.id, type: t.type, name: t.name, poster: t.poster, releaseInfo: t.releaseInfo, genres: genres), at: s.at, engagement: s.engagement);
    }
    final genres = <GenreSource>[
      for (final a in addons)
        for (final c in a.manifest.catalogs)
          for (final e in c.extra)
            if (e.name == 'genre' && e.options.any((o) => int.tryParse(o) == null)) (addonId: a.id, type: c.type, catalogId: c.id, options: [for (final o in e.options) if (int.tryParse(o) == null) o]),
    ];
    return (input: PickInput(nowMs: now, signals: signals, rows: [for (final r in rows) r.items], searches: searches, genres: genres), rows: rows);
  }

  // Home's rows, in the person's order, hidden ones left out, each only when
  // its reply is kept.
  Future<List<WatchRow>> _keptRows(List<WatchAddon> addons) async {
    final by = <String, WatchRow>{
      for (final a in addons)
        for (final c in a.manifest.catalogs)
          if (!c.needsExtra) '${a.id} ${c.type} ${c.id}': WatchRow(addonId: a.id, addonName: a.manifest.name, catalog: c),
    };
    final out = <WatchRow>[];
    for (final choice in homeRowChoices()) {
      final r = by[choice.key];
      if (r == null || choice.hidden) continue;
      final items = await _kept(r.addonId, AddonClient.catalogPath(r.catalog.type, r.catalog.id), parseMetas);
      if (items == null || items.isEmpty) continue;
      out.add(WatchRow(addonId: r.addonId, addonName: r.addonName, catalog: r.catalog, items: items));
    }
    return out;
  }

  Future<List<String>?> _keptGenres(List<WatchAddon> addons, MetaPreview t) async {
    for (final a in addons) {
      if (!a.manifest.serves('meta', t.type, t.id)) continue;
      final m = await _kept(a.id, AddonClient.metaPath(t.type, t.id), parseMeta);
      if (m != null && m.genres.isNotEmpty) return m.genres;
    }
    return null;
  }

  Future<T?> _kept<T>(int addon, String path, T? Function(Object?) read) async {
    if (sql('SELECT 1 FROM addon_cache WHERE addon_id = ? AND path = ?', [addon, path]).isEmpty) return null;
    try {
      return await watchFetch(addon, path, read, fresh: _forever);
    } catch (_) {
      return null;
    }
  }

  // Each title once, newest first: what was watched, how far and when, and
  // what was saved. A title both saved and watched keeps the stronger sign.
  List<PickSignal> _signals() {
    final by = <String, PickSignal>{};
    void put(PickSignal s) {
      final had = by[s.title.id];
      if (had == null) {
        by[s.title.id] = s;
        return;
      }
      final strong = pickWeights[s.engagement]! > pickWeights[had.engagement]! ? s.engagement : had.engagement;
      by[s.title.id] = PickSignal(title: had.title, at: s.at > had.at ? s.at : had.at, engagement: strong);
    }

    final watched = sql(
      'SELECT type, id, name, poster, MAX(at) AS at, MAX(CASE WHEN len_ms > 0 THEN CAST(pos_ms AS REAL) / len_ms ELSE 0 END) AS best '
      'FROM me.watch_progress GROUP BY type, id ORDER BY at DESC LIMIT 200',
    );
    for (final r in watched) {
      final best = (r['best'] as num).toDouble();
      final e = best >= watchDoneAt ? PickEngagement.finished : (best >= 0.5 ? PickEngagement.half : PickEngagement.started);
      put(PickSignal(title: MetaPreview(id: r['id'] as String, type: r['type'] as String, name: r['name'] as String, poster: r['poster'] as String?), at: r['at'] as int, engagement: e));
    }
    for (final r in sql('SELECT type, id, name, poster, release_info, added_at FROM me.watch_library ORDER BY added_at DESC LIMIT 200')) {
      final t = MetaPreview(id: r['id'] as String, type: r['type'] as String, name: r['name'] as String, poster: r['poster'] as String?, releaseInfo: r['release_info'] as String?);
      // Saved times are kept in microseconds.
      put(PickSignal(title: t, at: (r['added_at'] as int) ~/ 1000, engagement: PickEngagement.saved));
    }
    return [...by.values]..sort((a, b) => b.at.compareTo(a.at));
  }
}
