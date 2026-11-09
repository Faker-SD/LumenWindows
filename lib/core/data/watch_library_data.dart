import '../addons/stremio.dart';
import '../store.dart';
import 'addon_data.dart' show holdsAddonLink;
import 'profile_data.dart';

/// What a profile saved to watch later, in Movies & Shows' Library.
extension WatchLibraryData on Store {
  /// Saves [m], or moves it to the front if it is saved already. Kids keep none.
  void saveToLibrary(MetaPreview m) {
    if (kidsMode) return;
    String? art(String? u) => holdsAddonLink(u) ? null : u;
    db.execute(
      'INSERT OR REPLACE INTO me.watch_library (type, id, name, poster, background, release_info, added_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [m.type, m.id, m.name, art(m.poster), art(m.background), m.releaseInfo, DateTime.now().microsecondsSinceEpoch],
    );
    changed();
  }

  void removeFromLibrary(String type, String id) {
    db.execute('DELETE FROM me.watch_library WHERE type = ? AND id = ?', [type, id]);
    changed();
  }

  bool inLibrary(String type, String id) => sql('SELECT 1 FROM me.watch_library WHERE type = ? AND id = ?', [type, id]).isNotEmpty;

  /// Newest first, optionally only films or only series.
  List<MetaPreview> watchLibrary({String? type}) {
    if (kidsMode) return const [];
    return [
      for (final r in sql('SELECT * FROM me.watch_library ${type == null ? '' : 'WHERE type = ? '}ORDER BY added_at DESC', [?type]))
        MetaPreview(id: r['id'] as String, type: r['type'] as String, name: r['name'] as String, poster: r['poster'] as String?, background: r['background'] as String?, releaseInfo: r['release_info'] as String?),
    ];
  }
}
