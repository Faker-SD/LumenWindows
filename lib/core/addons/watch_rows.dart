import 'dart:async';
import 'dart:convert';

import '../data/addon_data.dart';
import '../data/look_data.dart' show LookData;
import '../log.dart';
import '../store.dart';
import 'addon_client.dart';
import 'stremio.dart';

/// One row of Movies & Shows: a catalog from one addon.
class WatchRow {
  const WatchRow({required this.addonId, required this.addonName, required this.catalog, this.items = const [], this.problem, this.loading = false, this.rename});
  final int addonId;
  final String addonName;
  final AddonCatalog catalog;
  final List<MetaPreview> items;

  /// Why the row is empty, in plain words.
  final String? problem;
  final bool loading;

  /// The owner's own name for the row, from Customize on Home.
  final String? rename;

  /// The row's title: the owner's name for it, else its own, such as "Popular movies".
  String get title => rename ?? ownTitle;

  /// The row's own title, such as "Popular movies".
  String get ownTitle {
    final kind = switch (catalog.type) {
      'movie' => 'movies',
      'series' => 'series',
      'anime' => 'anime',
      final t => t,
    };
    var name = catalog.name.trim();
    // Vesper says series, never shows, even where an addon, or a list kept
    // from an older Vesper, says shows.
    if (catalog.type == 'series') name = name.replaceAllMapped(RegExp(r'\b([Ss])hows\b'), (m) => m[1] == 'S' ? 'Series' : 'series');
    return name.toLowerCase().contains(kind) || name.toLowerCase().contains(catalog.type) ? name : '$name $kind';
  }

  /// The row's title among search results, where the catalog's own name
  /// ("Popular") would mislead: just what kind of thing it holds.
  String get kindTitle => switch (catalog.type) {
    'movie' => 'Movies',
    'series' => 'Series',
    'anime' => 'Anime',
    final t => t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}',
  };

  WatchRow _with({List<MetaPreview>? items, String? problem, bool loading = false}) =>
      WatchRow(addonId: addonId, addonName: addonName, catalog: catalog, items: items ?? this.items, problem: problem, loading: loading, rename: rename);

  /// Names this row among all of a profile's rows, for its saved place.
  String get key => '$addonId ${catalog.type} ${catalog.id}';

  static const empty = WatchRow(
    addonId: 0,
    addonName: '',
    catalog: AddonCatalog(type: '', id: '', name: ''),
  );
}

/// The profile's own order of Home rows and the ones it hid, by [WatchRow.key].
const watchRowsPref = 'watch.rows';

/// The owner's names for rows, by [WatchRow.key], and whether Continue
/// watching shows on Home: both from Customize on Home.
const watchRowNamesPref = 'watch.row_names';
const watchContinuePref = 'watch.continue';

/// The rows the owner set to wide cards (the film's backdrop, 16:9) in place of posters, by [WatchRow.key]
/// (the owner, 2026-12-21: some lists look better wide).
const watchRowShapesPref = 'watch.row_shapes';

/// One Home row as Settings lists it, before anything is fetched.
typedef HomeRowChoice = ({String key, String title, String addon, bool hidden});

/// A collection's place in Home's one order, beside the rows.
String watchCollectionKey(String id) => 'collection:$id';

/// A catalog of live things (an addon's live events or channels), not films or series.
bool liveCatalogType(String type) => !const {'movie', 'series', 'anime'}.contains(type);

/// How long a live row's reply is kept before it's asked again.
const _liveFresh = Duration(minutes: 2);

/// What each Home row showed last, by [WatchRow.key], kept while it is asked again.
final _lastRowItemsOf = Expando<Map<String, List<MetaPreview>>>();

final _liveTimers = <Function, Timer>{};

extension WatchRows on Store {
  // Rows are kept by the add-on's manifest id, not this device's number for
  // it, so the order travels to other devices and the Vesper Setup page can
  // arrange it: "vesper.catalog movie vc.top" here is "3 movie vc.top".
  // Keys saved the old way still read.
  ({Map<String, String> toLocal, Map<String, String> toShared}) _heads() {
    final toLocal = <String, String>{};
    final toShared = <String, String>{};
    // The same add-on twice, set up two ways, is told apart by its turn: x, x#2.
    final seen = <String, int>{};
    for (final a in watchAddons()) {
      final n = seen[a.manifest.id] = (seen[a.manifest.id] ?? 0) + 1;
      final id = n == 1 ? a.manifest.id : '${a.manifest.id}#$n';
      toLocal[id] = '${a.id}';
      toShared['${a.id}'] = id;
    }
    return (toLocal: toLocal, toShared: toShared);
  }

  static String _swap(String key, Map<String, String> heads) {
    if (key.startsWith('collection:')) return key;
    final at = key.indexOf(' ');
    if (at <= 0) return key;
    final head = heads[key.substring(0, at)];
    return head == null ? key : '$head${key.substring(at)}';
  }

  ({List<String> order, Set<String> hidden}) get _plan {
    final raw = watchPref(watchRowsPref);
    try {
      final j = raw == null ? null : jsonDecode(raw);
      if (j is Map) {
        final h = _heads().toLocal;
        return (order: [for (final k in j['order'] as List? ?? const []) _swap('$k', h)], hidden: {for (final k in j['hidden'] as List? ?? const []) _swap('$k', h)});
      }
    } catch (_) {}
    return (order: const <String>[], hidden: const <String>{});
  }

  /// Home's one order of rows and collections, by row key and [watchCollectionKey].
  List<String> get homeOrder => _plan.order;

  // Collections keep their places among the rows when only rows move: each
  // goes back in before the row that followed it.
  void _keep(List<String> order, Set<String> hidden) {
    final old = _plan.order;
    final out = [...order.where((k) => !k.startsWith('collection:'))];
    final placed = order.where((k) => k.startsWith('collection:')).toSet();
    if (placed.isEmpty) {
      for (var i = 0; i < old.length; i++) {
        if (!old[i].startsWith('collection:')) continue;
        final next = old.skip(i + 1).firstWhere((k) => !k.startsWith('collection:') && out.contains(k), orElse: () => '');
        out.insert(next.isEmpty ? out.length : out.indexOf(next), old[i]);
      }
    } else {
      out
        ..clear()
        ..addAll(order);
    }
    final h = _heads().toShared;
    setWatchPref(
      watchRowsPref,
      jsonEncode({
        'order': [for (final k in out) _swap(k, h)],
        'hidden': [for (final k in hidden) _swap(k, h)],
      }),
    );
  }

  Map<String, String> get _names {
    try {
      final j = jsonDecode(watchPref(watchRowNamesPref) ?? '{}');
      final h = _heads().toLocal;
      return j is Map ? {for (final e in j.entries) _swap('${e.key}', h): '${e.value}'} : const {};
    } catch (_) {
      return const {};
    }
  }

  /// Whether row [key] shows wide cards rather than posters.
  bool homeRowWide(String key) {
    try {
      final j = jsonDecode(watchPref(watchRowShapesPref) ?? '[]');
      final h = _heads().toLocal;
      return j is List && j.any((k) => _swap('$k', h) == key);
    } catch (_) {
      return false;
    }
  }

  /// Row [key] as wide cards ([wide]) or posters.
  void setHomeRowWide(String key, bool wide) {
    final h = _heads().toShared, back = _heads().toLocal;
    List<String> was;
    try {
      final j = jsonDecode(watchPref(watchRowShapesPref) ?? '[]');
      was = j is List ? [for (final k in j) _swap('$k', back)] : [];
    } catch (_) {
      was = [];
    }
    final all = [...was.where((k) => k != key), if (wide) key];
    setWatchPref(watchRowShapesPref, jsonEncode([for (final k in all) _swap(k, h)]));
  }

  /// Names row [key] [name]; an empty name gives it back its own.
  void setHomeRowName(String key, String name) {
    final all = Map.of(_names)..remove(key);
    if (name.trim().isNotEmpty) all[key] = name.trim();
    final h = _heads().toShared;
    setWatchPref(watchRowNamesPref, jsonEncode({for (final e in all.entries) _swap(e.key, h): e.value}));
  }

  /// Rewrites keys saved by this device's add-on numbers in the shared form, once.
  void shareHomeRowKeys() {
    final raw = '${watchPref(watchRowsPref) ?? ''}${watchPref(watchRowNamesPref) ?? ''}';
    if (!RegExp(r'"\d+ ').hasMatch(raw)) return;
    final p = _plan;
    _keep(p.order, p.hidden);
    final names = _names;
    final h = _heads().toShared;
    setWatchPref(watchRowNamesPref, jsonEncode({for (final e in names.entries) _swap(e.key, h): e.value}));
  }

  bool get continueShown => watchPref(watchContinuePref) != '0';
  set continueShown(bool v) => setWatchPref(watchContinuePref, v ? '1' : '0');

  /// Every row Home could show, in the profile's order: rows it placed come
  /// first as placed, newer ones follow in addon order. Hidden ones included.
  List<WatchRow> _allRows() {
    final names = _names;
    final on = watchAddons(enabledOnly: true);
    // add-ons off: Lumen's own catalog only, none of the person's add-ons (the owner, 2026-12-23); Cinemeta's
    // where Lumen Catalog isn't there (no TMDB key)
    final lumen = on.any((a) => a.manifest.id == 'vesper.catalog') ? 'vesper.catalog' : 'com.linvo.cinemeta';
    final rows = [
      for (final a in on)
        if (!moviesAddonsOff || a.manifest.id == lumen)
        for (final c in a.manifest.catalogs)
          if (!c.needsExtra) WatchRow(addonId: a.id, addonName: a.manifest.name, catalog: c, loading: true, rename: names['${a.id} ${c.type} ${c.id}']),
    ];
    final order = _plan.order;
    int place(int i) => switch (order.indexOf(rows[i].key)) {
      -1 => order.length + i,
      final at => at,
    };
    final at = [for (var i = 0; i < rows.length; i++) place(i)];
    final idx = [for (var i = 0; i < rows.length; i++) i]..sort((a, b) => at[a] - at[b]);
    return [for (final i in idx) rows[i]];
  }

  /// Every row, for Settings, Look.
  List<HomeRowChoice> homeRowChoices() {
    final hidden = _plan.hidden;
    return [for (final r in _allRows()) (key: r.key, title: r.title, addon: r.addonName, hidden: hidden.contains(r.key))];
  }

  /// Moves row [key] [by] places. With [skipHidden], as on Home, it passes
  /// hidden rows so the shown order always changes.
  void moveHomeRow(String key, int by, {bool skipHidden = true}) {
    final hidden = _plan.hidden;
    final keys = [for (final r in _allRows()) r.key];
    final steps = [
      for (final k in keys)
        if (!skipHidden || !hidden.contains(k) || k == key) k,
    ];
    final from = steps.indexOf(key);
    final to = from + by;
    if (from < 0 || to < 0 || to >= steps.length || by == 0) return;
    final target = steps[to];
    keys.remove(key);
    keys.insert(keys.indexOf(target) + (by > 0 ? 1 : 0), key);
    _keep(keys, hidden);
  }

  /// Puts the rows in [keys]' order, as a drag in Settings leaves them.
  void reorderHomeRows(List<String> keys) => _keep(keys, _plan.hidden);

  void setHomeRowHidden(String key, bool hidden) {
    final p = _plan;
    _keep([for (final r in _allRows()) r.key], {...p.hidden.where((k) => k != key), if (hidden) key});
  }

  void showHiddenHomeRows() => _keep(_plan.order, const {});

  /// Every row from the person's addons, in their order, hidden ones left out.
  /// [onRows] hears the whole list each time any row changes: kept replies
  /// first, then newer ones. Every row is asked at the same time, and a slow
  /// addon holds up only its own.
  Future<void> loadHomeRows(void Function(List<WatchRow> rows) onRows) async {
    pruneAddonCache();
    shareHomeRowKeys();
    // add-ons off: Lumen's catalog shows whole, whatever was hidden of it while the add-ons' rows were in use (the
    // owner, 2026-12-23: Movies said none of his addons had lists)
    final hidden = moviesAddonsOff ? const <String>{} : _plan.hidden;
    final lastItems = _lastRowItemsOf[this] ??= {};
    // each row with what it showed last time, while it's asked again: a change in Customize made every row again,
    // empty, and a live one whose addon then answered nothing or failed stayed empty (the owner, 2026-12-21: Live
    // Sports showed one game, then none, after it was set to wide)
    final rows = [
      for (final r in _allRows())
        if (!hidden.contains(r.key))
          if (lastItems[r.key] case final l? when l.isNotEmpty) r._with(items: l) else r,
    ];
    onRows(List.of(rows));
    await _fill(rows, (r) => AddonClient.catalogPath(r.catalog.type, r.catalog.id), onRows, keep: true);
    _liveAgain(rows, onRows);
  }

  // Rows of live things (events, channels: not films or series) asked again every 3 minutes while Home is
  // open: a live sports addon's games came and went, and only Refresh brought them (the owner, 2026-12-04).
  void _liveAgain(List<WatchRow> rows, void Function(List<WatchRow>) onRows) {
    _liveTimers.remove(onRows)?.cancel();
    if (!rows.any((r) => liveCatalogType(r.catalog.type))) return;
    if (_liveTimers.length >= 4) _liveTimers.remove(_liveTimers.keys.first)?.cancel();
    _liveTimers[onRows] = Timer.periodic(const Duration(minutes: 3), (t) {
      if (closed) return t.cancel();
      for (final (i, r) in rows.indexed) {
        if (!liveCatalogType(r.catalog.type)) continue;
        unawaited(watchFetch(r.addonId, AddonClient.catalogPath(r.catalog.type, r.catalog.id), parseMetas, fresh: _liveFresh, onFresh: (v) {
          if (closed) return;
          rows[i] = rows[i]._with(items: v);
          onRows(List.of(rows));
        }).then((v) {
          if (closed || v == null) return;
          rows[i] = rows[i]._with(items: v);
          onRows(List.of(rows));
        }, onError: (_) {}));
      }
    });
  }

  /// Rows of results for [words] from every catalog that can search.
  Future<void> searchWatch(String words, void Function(List<WatchRow> rows) onRows) async {
    final rows = [
      for (final a in watchAddons(enabledOnly: true))
        for (final c in a.manifest.catalogs)
          if (c.searchable) WatchRow(addonId: a.id, addonName: a.manifest.name, catalog: c, loading: true),
    ];
    onRows(List.of(rows));
    final clock = Stopwatch()..start();
    // Results for the same words stay a while, so going back is instant.
    await _fill(rows, (r) => AddonClient.catalogPath(r.catalog.type, r.catalog.id, search: words), onRows, fresh: const Duration(minutes: 30));
    // What each addon gave, by name only, never the words or its link.
    for (final r in rows) {
      vlog.info('search', '${r.addonName} ${r.catalog.type}: ${r.problem ?? '${r.items.length} found'} (${clock.elapsedMilliseconds} ms)');
    }
  }

  Future<void> _fill(List<WatchRow> rows, String Function(WatchRow) path, void Function(List<WatchRow>) onRows, {Duration fresh = const Duration(hours: 6), bool keep = false}) async {
    void put(int i, WatchRow r) {
      if (closed) return;
      if (keep) {
        final last = _lastRowItemsOf[this] ??= {};
        final had = last[r.key];
        // nothing, or a failure, in place of what it had a moment ago: what it had stays till the next answer
        if (r.items.isEmpty && had != null && had.isNotEmpty) {
          r = r._with(items: had);
        } else if (r.items.isNotEmpty) {
          last[r.key] = r.items;
        }
      }
      rows[i] = r;
      onRows(List.of(rows));
    }

    await Future.wait([
      for (final (i, r) in rows.indexed)
        watchFetch(
          r.addonId,
          path(r),
          parseMetas,
          fresh: liveCatalogType(r.catalog.type) && fresh > _liveFresh ? _liveFresh : fresh,
          onFresh: (v) => put(i, rows[i]._with(items: v)),
        ).then(
          (v) => put(i, rows[i]._with(items: v ?? const [])),
          onError: (Object e) => put(i, rows[i]._with(items: const [], problem: e is AddonFailure ? e.message : null)),
        ),
    ]);
  }

  /// The details of one title. Every addon that has them is asked at once. For
  /// [preferFor], the earliest in the person's order wins once every addon
  /// above it has failed, so Vesper Catalog's richer details lead; after that
  /// the first good answer wins. [onFresh] hears a newer copy from the winner.
  Future<Meta?> loadMeta(String type, String id, {void Function(Meta meta)? onFresh, Duration preferFor = const Duration(milliseconds: 1500)}) async {
    final askers = [
      for (final a in watchAddons(enabledOnly: true))
        if (a.manifest.serves('meta', type, id)) a.id,
    ];
    if (askers.isEmpty) return null;
    final won = Completer<Meta?>();
    final answers = List<Meta?>.filled(askers.length, null);
    final done = List<bool>.filled(askers.length, false);
    var late = false;
    int? winner;
    void settle() {
      if (won.isCompleted) return;
      for (var i = 0; i < askers.length; i++) {
        if (!done[i] && !late) return;
        if (answers[i] case final m?) {
          winner = askers[i];
          if (type == 'series') {
            final name = watchAddons().where((a) => a.id == askers[i]).firstOrNull?.manifest.name ?? 'an addon';
            vlog.info('addons', 'A show\'s details came from $name: ${m.videos.length} episodes in ${m.seasons.length} seasons');
          }
          won.complete(m);
          return;
        }
      }
      if (!done.contains(false)) won.complete(null);
    }

    final wait = Timer(preferFor, () {
      late = true;
      settle();
    });
    for (final (i, a) in askers.indexed) {
      unawaited(
        watchFetch(
          a,
          AddonClient.metaPath(type, id),
          parseMeta,
          onFresh: (m) {
            if (winner == a) onFresh?.call(m);
          },
        ).then((m) => answers[i] = m, onError: (Object _) => null).whenComplete(() {
          done[i] = true;
          settle();
        }),
      );
    }
    final m = await won.future;
    wait.cancel();
    return m;
  }
}
