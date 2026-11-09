part of 'db.dart';

// Later migrations and the For You tables, kept apart so db.dart stays short.

// A clip is a moment saved from the last few minutes, kept beside recordings
// and shown apart. Every row already here is a recording. See ADR 0012.
void _addClips(Database db) {
  final have = db.select('PRAGMA table_info(capture)').map((r) => r['name']).toSet();
  _inTransaction(db, () {
    if (!have.contains('kind')) db.execute("ALTER TABLE capture ADD COLUMN kind TEXT NOT NULL DEFAULT 'recording'");
    db.execute('PRAGMA user_version = 11');
  });
}

/// Set while rows from before grouping still need their keys. See `settleTitles`.
const titlesPendingPref = 'titles.pending';

// Copies of a film share `title_key`. Rows already here get theirs in the
// background, because a big account would stall the first screen, so the column
// is empty until then and such a row is simply its own title.
void _addTitleGrouping(Database db) {
  final have = db.select('PRAGMA table_info(item)').map((r) => r['name']).toSet();
  _inTransaction(db, () {
    if (!have.contains('title_key')) {
      db.execute('''
        ALTER TABLE item ADD COLUMN title_key TEXT;
        ALTER TABLE item ADD COLUMN hdr INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE item ADD COLUMN lang TEXT;
      ''');
    }
    db.execute('''
      DROP INDEX IF EXISTS item_recent;
      CREATE INDEX IF NOT EXISTS item_titles ON item(kind, title_key, hidden, adult, category_id);
      CREATE INDEX IF NOT EXISTS item_shelf ON item(kind, category_id, title_key, hidden, adult);
      CREATE INDEX IF NOT EXISTS item_added ON item(kind, added_at DESC, title COLLATE NOCASE);
      CREATE INDEX IF NOT EXISTS item_named ON item(kind, title COLLATE NOCASE);
      CREATE INDEX IF NOT EXISTS item_dated ON item(kind, year DESC, title COLLATE NOCASE);
      CREATE INDEX IF NOT EXISTS item_rated ON item(kind, NULLIF(rating, 0) DESC, title COLLATE NOCASE);
    ''');
    if (db.select("SELECT 1 FROM item WHERE kind IN ('movie', 'series') LIMIT 1").isNotEmpty) {
      db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [titlesPendingPref, '1']);
    }
    db.execute('PRAGMA user_version = 10');
  });
}

// What For You recognized in each channel, the same for every profile. See
// brain/recognize.dart. Rebuilt after every import.
const _forYouShared = '''
CREATE TABLE IF NOT EXISTS station_mark (
  item_id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,
  key TEXT NOT NULL,
  network TEXT,
  places TEXT,
  side TEXT,
  sure INTEGER NOT NULL,
  why TEXT
) WITHOUT ROWID;
''';

/// A person's For You: their place and choices, and the list made from them.
const forYouPersonTables = ['person_pref', 'for_you_part', 'for_you_pick', 'for_you_drop'];

String _forYouPerson(String schema) => '''
CREATE TABLE IF NOT EXISTS $schema.person_pref (name TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.for_you_part (item_id TEXT PRIMARY KEY, part INTEGER NOT NULL, label TEXT NOT NULL, sure INTEGER NOT NULL, station TEXT NOT NULL, why TEXT) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.for_you_pick (item_id TEXT PRIMARY KEY, at INTEGER NOT NULL) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.for_you_drop (station TEXT PRIMARY KEY, label TEXT, at INTEGER NOT NULL) WITHOUT ROWID;
''';

/// A person's Movies & Shows: their addons and the replies kept from them, so
/// pages paint before the network answers. An addon's link holds the user's
/// debrid key, so it lives in the OS keystore and only its hash is here. See ADR 0016.
/// `watch_up_next` holds each finished show's next episode, worked out from its
/// details, so Continue watching paints it at once; `hidden` is a show taken off.
/// `watch_download` is a film or episode kept on this PC: the title's facts for
/// the Downloads page, and the file's addon, name and size for finding it again.
/// Never its link, which holds the debrid key. ADR 0019.
const watchPersonTables = ['addon', 'addon_cache', 'watch_progress', 'watch_library', 'watch_up_next', 'watch_download'];

String _watchPerson(String schema) => '''
CREATE TABLE IF NOT EXISTS $schema.addon (id INTEGER PRIMARY KEY AUTOINCREMENT, addon_key TEXT NOT NULL UNIQUE, manifest TEXT NOT NULL, pos REAL NOT NULL, enabled INTEGER NOT NULL DEFAULT 1, added_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS $schema.addon_cache (addon_id INTEGER NOT NULL, path TEXT NOT NULL, body TEXT NOT NULL, fetched_at INTEGER NOT NULL, PRIMARY KEY (addon_id, path)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.watch_progress (type TEXT NOT NULL, id TEXT NOT NULL, video_id TEXT NOT NULL, pos_ms INTEGER NOT NULL, len_ms INTEGER NOT NULL, name TEXT NOT NULL, poster TEXT, background TEXT, label TEXT, pick TEXT, at INTEGER NOT NULL, PRIMARY KEY (type, id, video_id)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.watch_library (type TEXT NOT NULL, id TEXT NOT NULL, name TEXT NOT NULL, poster TEXT, background TEXT, release_info TEXT, added_at INTEGER NOT NULL, PRIMARY KEY (type, id)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.watch_up_next (type TEXT NOT NULL, id TEXT NOT NULL, after_id TEXT NOT NULL, video_id TEXT, label TEXT, released INTEGER, checked_at INTEGER NOT NULL, hidden INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (type, id)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.watch_download (type TEXT NOT NULL, id TEXT NOT NULL, video_id TEXT NOT NULL, name TEXT NOT NULL, year TEXT, poster TEXT, background TEXT, logo TEXT, season INTEGER, episode INTEGER, episode_name TEXT, thumb TEXT, pick TEXT, file_name TEXT, quality INTEGER, size INTEGER, got INTEGER NOT NULL DEFAULT 0, path TEXT, state TEXT NOT NULL, problem TEXT, pos REAL NOT NULL, added_at INTEGER NOT NULL, done_at INTEGER, PRIMARY KEY (type, id, video_id)) WITHOUT ROWID;
''';

// TMDB ids and the IMDb ids they stand for, the same for every profile, so a
// Vesper Catalog page asks TMDB for each title's id only once. A null imdb_id
// means TMDB had none, and is asked again after a week. Nothing secret.
const _catalogShared = '''
CREATE TABLE IF NOT EXISTS tmdb_imdb (kind TEXT NOT NULL, tmdb_id INTEGER NOT NULL, imdb_id TEXT, checked_at INTEGER NOT NULL, PRIMARY KEY (kind, tmdb_id)) WITHOUT ROWID;
''';
