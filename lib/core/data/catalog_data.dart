import 'package:http/http.dart' as http;

import '../addons/vesper_catalog.dart';
import '../db.dart';
import '../log.dart';
import '../sources/tmdb.dart';
import '../store.dart';
import 'for_you_data.dart';
import 'title_data.dart';
import 'later_data.dart';

// A title with no IMDb id may get one later, so that answer is asked again.
const _askAgainAfter = 7 * 86400;

/// Vesper Catalog's key and memory. See ADR 0016.
extension CatalogData on Store {
  /// The TMDB key Vesper Catalog uses: the one built into Vesper, else the
  /// person's own, else null, and then it is not offered.
  Future<String?> watchCatalogKey() async {
    final built = tmdbBuiltInKey.trim();
    final k = built.isNotEmpty ? built : await tmdbKey();
    if (k == null || k.isEmpty) return null;
    vlog.hide([k]);
    return k;
  }

  /// Where this person lives, as TMDB names countries. US when not set.
  String get watchRegion => switch (forYouPlace?.country) {
    'CA' => 'CA',
    'UK' => 'GB',
    _ => 'US',
  };

  /// Vesper Catalog, or null with no key.
  Future<VesperCatalogClient?> vesperCatalog(http.Client client) async {
    final key = await watchCatalogKey();
    if (key == null || closed) return null;
    return VesperCatalogClient(key, client: client, region: watchRegion, recall: _recallImdb, remember: _rememberImdb, recallTmdb: _recallTmdb);
  }

  Map<int, String> _recallImdb(String media, List<int> ids) {
    if (closed || ids.isEmpty) return const {};
    final rows = sql(
      'SELECT tmdb_id, imdb_id FROM tmdb_imdb WHERE kind = ? AND tmdb_id IN (${List.filled(ids.length, '?').join(',')}) AND (imdb_id IS NOT NULL OR checked_at > ?)',
      [media, ...ids, nowS() - _askAgainAfter],
    );
    return {for (final r in rows) r['tmdb_id'] as int: (r['imdb_id'] as String?) ?? ''};
  }

  // The newest TMDB id kept for [imdb]. The table is small enough that this
  // reads it whole in under a millisecond, so it needs no index of its own.
  int? _recallTmdb(String media, String imdb) {
    if (closed) return null;
    return sql('SELECT tmdb_id FROM tmdb_imdb WHERE kind = ? AND imdb_id = ? ORDER BY checked_at DESC LIMIT 1', [media, imdb]).firstOrNull?['tmdb_id'] as int?;
  }

  void _rememberImdb(String media, Map<int, String> ids) {
    if (closed) return;
    final at = nowS();
    later.put((db) {
      for (final e in ids.entries) {
        db.execute('INSERT OR REPLACE INTO tmdb_imdb (kind, tmdb_id, imdb_id, checked_at) VALUES (?, ?, ?, ?)', [media, e.key, e.value.isEmpty ? null : e.value, at]);
      }
    });
  }
}

/// At most this many remembered ids, about a megabyte, so the file stays small.
const catalogIdsKept = 20000;

extension CatalogUpkeep on Store {
  /// Keeps `tmdb_imdb` small: ids kept over 90 days go, then the oldest
  /// past [catalogIdsKept]. A forgotten id costs one more call when it shows.
  void pruneCatalogMemory({int keep = catalogIdsKept}) {
    if (closed) return;
    later.put((db) => db.execute('DELETE FROM tmdb_imdb WHERE checked_at < ?', [nowS() - 90 * 86400]));
    later.put((db) => db.execute('DELETE FROM tmdb_imdb WHERE (kind, tmdb_id) IN (SELECT kind, tmdb_id FROM tmdb_imdb ORDER BY checked_at DESC LIMIT -1 OFFSET ?)', [keep]));
  }
}
