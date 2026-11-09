import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'brain/linker.dart' show markNoGuide;
import 'data/guide_data.dart' show applyGuideShift, guideShiftFrom, guideShiftPref;
import 'kids.dart';
import 'knobs.dart';

part 'db_later.dart';

typedef Row0 = Map<String, Object?>;

int nowS() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

const _schema = r'''
CREATE TABLE IF NOT EXISTS pref (name TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS source (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  type TEXT NOT NULL,          -- xtream | m3u | file | portal | tuner
  host TEXT,
  username TEXT,
  url TEXT,
  synced_at INTEGER,
  last_error TEXT
);

CREATE TABLE IF NOT EXISTS category (
  id INTEGER PRIMARY KEY,
  source_id INTEGER NOT NULL REFERENCES source(id) ON DELETE CASCADE,
  kind TEXT NOT NULL,
  name TEXT NOT NULL,
  pos INTEGER NOT NULL DEFAULT 0,
  remote_id TEXT,
  UNIQUE (source_id, kind, name)
);

-- Live channels, movies and shows share one table so lists and search stay simple.
CREATE TABLE IF NOT EXISTS item (
  id TEXT PRIMARY KEY,
  source_id INTEGER NOT NULL REFERENCES source(id) ON DELETE CASCADE,
  kind TEXT NOT NULL,          -- live | movie | series
  category_id INTEGER,
  number INTEGER,
  name TEXT NOT NULL,
  title TEXT NOT NULL,
  logo TEXT,
  guide_id TEXT,
  quality TEXT,
  feed TEXT,
  remote_id TEXT,
  ext TEXT,                     -- file extension; on a portal channel, a command holding no token
  url TEXT,
  year INTEGER,
  rating REAL,
  plot TEXT,
  added_at INTEGER,
  seen_at INTEGER NOT NULL
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS item_list ON item(kind, category_id, number);
CREATE INDEX IF NOT EXISTS item_feed ON item(source_id, feed);

CREATE TABLE IF NOT EXISTS episode (
  id TEXT PRIMARY KEY,
  show_id TEXT NOT NULL REFERENCES item(id) ON DELETE CASCADE,
  season INTEGER NOT NULL,
  number INTEGER NOT NULL,
  title TEXT,
  remote_id TEXT,
  ext TEXT,
  url TEXT
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS episode_show ON episode(show_id, season, number);

CREATE TABLE IF NOT EXISTS listing (
  guide_id TEXT NOT NULL,
  start_at INTEGER NOT NULL,
  end_at INTEGER NOT NULL,
  title TEXT NOT NULL,
  blurb TEXT,
  PRIMARY KEY (guide_id, start_at)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS guide_name (name TEXT PRIMARY KEY, guide_id TEXT NOT NULL) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS game (
  id TEXT PRIMARY KEY,
  league TEXT NOT NULL,
  home TEXT, away TEXT,
  home_short TEXT, away_short TEXT,
  home_score TEXT, away_score TEXT,
  state TEXT NOT NULL,         -- pre | in | post
  clock TEXT,
  start_at INTEGER,
  networks TEXT
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS capture (
  id INTEGER PRIMARY KEY,
  item_id TEXT NOT NULL,
  title TEXT NOT NULL,
  path TEXT,
  start_at INTEGER NOT NULL,
  end_at INTEGER,
  state TEXT NOT NULL,         -- scheduled | recording | done | failed
  kind TEXT NOT NULL DEFAULT 'recording'  -- recording | clip
);

CREATE INDEX IF NOT EXISTS listing_end ON listing(end_at);

CREATE VIRTUAL TABLE IF NOT EXISTS find USING fts5(
  kind UNINDEXED, ref UNINDEXED, text,
  tokenize = "unicode61 remove_diacritics 2",
  prefix = '2 3'
);
''';

/// What belongs to one person. See docs/adr/0004-profiles.md. These tables must
/// never exist in the main file: SQLite looks there first, so an empty copy
/// would silently hide everything in the attached one.
const personTables = ['star', 'watched', 'resume', 'follow', 'fav_sport', 'feed_vote', 'my_group', 'my_group_item', ...forYouPersonTables, ...watchPersonTables];

String _personSchema(String schema) => '''
CREATE TABLE IF NOT EXISTS $schema.star (item_id TEXT PRIMARY KEY, at INTEGER NOT NULL) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.watched (item_id TEXT PRIMARY KEY, at INTEGER NOT NULL) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.resume (item_id TEXT PRIMARY KEY, pos_ms INTEGER NOT NULL, len_ms INTEGER, at INTEGER NOT NULL) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.follow (team TEXT PRIMARY KEY, at INTEGER NOT NULL, remind INTEGER NOT NULL DEFAULT 1, alerts INTEGER NOT NULL DEFAULT 1, record INTEGER NOT NULL DEFAULT 0) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.fav_sport (sport TEXT PRIMARY KEY, at INTEGER NOT NULL) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.feed_vote (
  team TEXT NOT NULL,
  item_id TEXT NOT NULL,
  vote INTEGER NOT NULL,
  at INTEGER NOT NULL,
  PRIMARY KEY (team, item_id)
) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS $schema.my_group (id INTEGER PRIMARY KEY, name TEXT NOT NULL, pos REAL NOT NULL);
CREATE TABLE IF NOT EXISTS $schema.my_group_item (
  group_id INTEGER NOT NULL,
  item_id TEXT NOT NULL,
  pos REAL NOT NULL,
  PRIMARY KEY (group_id, item_id)
) WITHOUT ROWID;
${_forYouPerson(schema)}${_watchPerson(schema)}''';

/// One file per profile, next to the database. Ids are never reused.
String profileFile(String dbPath, int id) => p.join(p.dirname(dbPath), 'profiles', '$id.db');

int activeProfile(Database db) => q(db, 'SELECT id FROM profile ORDER BY active DESC, id LIMIT 1').first['id'] as int;

/// Attaches one profile's file, so unqualified table names reach its tables.
void attachProfile(Database db, String dbPath, int id, {String schema = 'me'}) {
  final file = profileFile(dbPath, id);
  Directory(p.dirname(file)).createSync(recursive: true);
  db.execute('ATTACH DATABASE ? AS $schema', [file]);
  db.execute('PRAGMA $schema.journal_mode = WAL; PRAGMA $schema.synchronous = NORMAL;');
  db.execute(_personSchema(schema));
}

/// Runs [work] once per profile with the schema that reaches its tables. For
/// anything that has to hold for everybody, such as removing a source.
void eachProfile(Database db, String dbPath, void Function(String schema) work) {
  final open = activeProfile(db);
  work('me');
  for (final r in q(db, 'SELECT id FROM profile WHERE id <> ?', [open])) {
    attachProfile(db, dbPath, r['id'] as int, schema: 'other');
    try {
      work('other');
    } finally {
      db.execute('DETACH DATABASE other');
    }
  }
}

/// [profile] false is for a connection that never touches a person's tables,
/// such as the importer, so it holds no profile's file open.
Database openDb(String path, {bool profile = true}) {
  final db = sqlite3.open(path);
  db.execute('''
    PRAGMA busy_timeout = 8000;
    PRAGMA journal_mode = WAL;
    PRAGMA synchronous = NORMAL;
    PRAGMA foreign_keys = ON;
    PRAGMA temp_store = MEMORY;
    PRAGMA cache_size = -64000;
  ''');
  db.execute('$_schema$_forYouShared$_catalogShared');
  // Where each group stands in the sidebar, so the whole list follows it.
  db.execute('CREATE TABLE IF NOT EXISTS group_rank (id INTEGER PRIMARY KEY, at INTEGER NOT NULL)');
  // The guide by time, so finding a game's feeds and searching what is on now
  // read only the hours asked for, not the whole guide. Built once.
  db.execute('CREATE INDEX IF NOT EXISTS listing_start ON listing(start_at)');
  // A programme's picture from the guide, added where missing.
  if (!{for (final r in db.select('PRAGMA table_info(listing)')) r['name']}.contains('icon')) db.execute('ALTER TABLE listing ADD COLUMN icon TEXT');
  _migrate(db, path);
  if (profile) attachProfile(db, path, activeProfile(db));
  return db;
}

/// A read-only connection for an isolate, with the open profile attached so
/// the brain still sees watch history and feed corrections.
Database openReader(String path) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  db.execute('PRAGMA busy_timeout = 8000');
  db.execute('ATTACH DATABASE ? AS me', [profileFile(path, activeProfile(db))]);
  // The Guide time is per connection, and the brain reads guide times here too.
  applyGuideShift(db, guideShiftFrom(q(db, 'SELECT value FROM pref WHERE name = ?', [guideShiftPref]).firstOrNull?['value'] as String?));
  return db;
}

void _inTransaction(Database db, void Function() work) {
  db.execute('BEGIN');
  try {
    work();
    db.execute('COMMIT');
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
}

// Each step can run again after a crash. Rows are copied and confirmed in the
// profile's file first, and only then dropped from the main file, because a
// transaction across two WAL files is not atomic if the machine dies.
void _moveToProfiles(Database db, String path) {
  List<Object?> columns(String table) => db.select('PRAGMA table_info($table)').map((r) => r['name']).toList();
  _inTransaction(db, () {
    if (!columns('item').contains('adult')) db.execute('ALTER TABLE item ADD COLUMN adult INTEGER NOT NULL DEFAULT 0');
    if (!columns('category').contains('adult')) {
      db.execute('''
        ALTER TABLE category ADD COLUMN adult INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE category ADD COLUMN kids_block INTEGER NOT NULL DEFAULT 0;
      ''');
    }
    db.execute('''
      CREATE TABLE IF NOT EXISTS profile (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        kids INTEGER NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE IF NOT EXISTS kids_lock (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        salt TEXT NOT NULL,
        hash TEXT NOT NULL,
        fails INTEGER NOT NULL DEFAULT 0,
        locked_until INTEGER NOT NULL DEFAULT 0
      );
      INSERT OR IGNORE INTO profile (id, name, active) VALUES (1, 'Main', 1);
    ''');
    markAdult(db);
  });
  attachProfile(db, path, 1);
  db.execute('PRAGMA me.synchronous = FULL');
  final tables = [
    for (final t in personTables)
      if (db.select('SELECT 1 FROM main.sqlite_master WHERE type = ? AND name = ?', ['table', t]).isNotEmpty) t,
  ];
  _inTransaction(db, () {
    for (final t in tables) {
      db.execute('INSERT OR REPLACE INTO me.$t SELECT * FROM main.$t');
    }
  });
  int count(String table) => db.select('SELECT count(*) n FROM $table').first['n'] as int;
  for (final t in tables) {
    if (count('me.$t') < count('main.$t')) throw StateError('Moving $t into the first profile lost rows.');
  }
  db.execute('PRAGMA me.wal_checkpoint(TRUNCATE)');
  _inTransaction(db, () {
    for (final t in tables) {
      db.execute('DROP TABLE main.$t');
    }
    db.execute('PRAGMA user_version = 7');
  });
  db.execute('DETACH DATABASE me');
}

// A refresh rewrites a channel's provider fields, so what the user sets lives in
// columns the importer never touches. Each column is checked first, so this can
// run again after a crash, and it needs nothing from any step but 7.
void _addChannelEdits(Database db) {
  bool has(String table, String column) => db.select('PRAGMA table_info($table)').any((r) => r['name'] == column);
  void add(String table, String column, String type) {
    if (!has(table, column)) db.execute('ALTER TABLE $table ADD COLUMN $column $type');
  }

  _inTransaction(db, () {
    add('item', 'custom_number', 'INTEGER');
    add('item', 'place', 'REAL');
    add('item', 'shift_s', 'INTEGER NOT NULL DEFAULT 0');
    add('item', 'catchup_days', 'INTEGER NOT NULL DEFAULT 0');
    add('category', 'my_pos', 'INTEGER');
    add('source', 'clock_s', 'INTEGER NOT NULL DEFAULT 0');
    add('listing', 'kind', 'TEXT');
    db.execute('''
      CREATE INDEX IF NOT EXISTS item_place ON item(source_id, COALESCE(place, custom_number, number, 0), id) WHERE kind = 'live';
      PRAGMA user_version = 9;
    ''');
  });
}

// More kinds of source, any number of guides on one, and what match review
// needs in SQL. See docs/adr/0006-more-sources.md.
void _toV8(Database db) {
  _inTransaction(db, () {
    db.execute('''
      CREATE TABLE IF NOT EXISTS source_guide (
        id INTEGER PRIMARY KEY,
        source_id INTEGER NOT NULL REFERENCES source(id) ON DELETE CASCADE,
        url TEXT NOT NULL,           -- a link or a file path, refused if it holds a login
        synced_at INTEGER,
        programmes INTEGER,
        last_error TEXT,
        UNIQUE (source_id, url)
      );
      CREATE TABLE IF NOT EXISTS guide_offset (guide_id TEXT PRIMARY KEY, shift_s INTEGER NOT NULL) WITHOUT ROWID;
      CREATE TABLE IF NOT EXISTS guide_hint (
        item_id TEXT PRIMARY KEY REFERENCES item(id) ON DELETE CASCADE,
        guide_id TEXT NOT NULL,
        name TEXT NOT NULL,
        score INTEGER NOT NULL
      ) WITHOUT ROWID;
    ''');
    if (db.select('PRAGMA table_info(source)').any((r) => r['name'] == 'guide_url')) {
      db.execute("INSERT OR IGNORE INTO source_guide (source_id, url) SELECT id, guide_url FROM source WHERE guide_url IS NOT NULL AND guide_url <> ''");
      db.execute('ALTER TABLE source DROP COLUMN guide_url');
    }
    void add(String table, String column, String type) {
      if (!db.select('PRAGMA table_info($table)').any((r) => r['name'] == column)) db.execute('ALTER TABLE $table ADD COLUMN $column $type');
    }

    add('source', 'color', 'TEXT');
    add('source', 'icon', 'TEXT');
    add('source', 'guide_own', 'INTEGER NOT NULL DEFAULT 1');
    add('source', 'guide_hours', 'INTEGER NOT NULL DEFAULT 0');
    add('source', 'guide_shift_min', 'INTEGER NOT NULL DEFAULT 0');
    add('source', 'guide_at', 'INTEGER');
    add('source', 'guide_count', 'INTEGER');
    add('source', 'guide_error', 'TEXT');
    add('item', 'no_guide', 'INTEGER NOT NULL DEFAULT 0');
    markNoGuide(db);
    db.execute('PRAGMA user_version = 8');
  });
}

// Numbered steps for databases created before a column existed.
void _migrate(Database db, String path) {
  final v = db.select('PRAGMA user_version').first.values.first as int;
  if (v < 1) {
    final cols = db.select('PRAGMA table_info(item)').map((r) => r['name']);
    if (!cols.contains('guide_how')) db.execute('ALTER TABLE item ADD COLUMN guide_how TEXT');
    db.execute('PRAGMA user_version = 1');
  }
  if (v < 2) {
    db.execute('ALTER TABLE game ADD COLUMN home_logo TEXT');
    db.execute('ALTER TABLE game ADD COLUMN away_logo TEXT');
    db.execute('PRAGMA user_version = 2');
  }
  if (v < 3) {
    db.execute('''
      ALTER TABLE item ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0;
      ALTER TABLE item ADD COLUMN custom_name TEXT;
      ALTER TABLE category ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0;
      ALTER TABLE source ADD COLUMN stream_limit INTEGER;
      ALTER TABLE source ADD COLUMN refresh_hours INTEGER NOT NULL DEFAULT 12;
      ALTER TABLE source ADD COLUMN expires_at INTEGER;
      ALTER TABLE capture ADD COLUMN pad_s INTEGER NOT NULL DEFAULT 0;
      CREATE TABLE IF NOT EXISTS follow (team TEXT PRIMARY KEY, at INTEGER NOT NULL) WITHOUT ROWID;
      PRAGMA user_version = 3;
    ''');
  }
  if (v < 4) {
    // Earlier builds could store a raw network error, which may quote a password.
    db.execute('''
      UPDATE source SET last_error = NULL;
      CREATE INDEX IF NOT EXISTS item_recent ON item(kind, added_at DESC);
      PRAGMA user_version = 4;
    ''');
  }
  if (v < 5) {
    // Tennis, fights and races do not fit home and away, so a game gains a shape.
    // Rows are only a cache of the score feed, so old ones can simply go.
    db.execute('''
      DELETE FROM game;
      ALTER TABLE game ADD COLUMN sport TEXT;
      ALTER TABLE game ADD COLUMN kind TEXT;
      ALTER TABLE game ADD COLUMN event TEXT;
      ALTER TABLE game ADD COLUMN round TEXT;
      ALTER TABLE game ADD COLUMN draw TEXT;
      ALTER TABLE game ADD COLUMN home_lines TEXT;
      ALTER TABLE game ADD COLUMN away_lines TEXT;
      ALTER TABLE game ADD COLUMN winner TEXT;
      ALTER TABLE game ADD COLUMN leader TEXT;
      ALTER TABLE game ADD COLUMN end_at INTEGER;
      CREATE INDEX IF NOT EXISTS game_start ON game(start_at);
      PRAGMA user_version = 5;
    ''');
  }
  if (v < 6) {
    // What each follow does, one reminder list for programmes and games, and
    // fetched title details so a title page opens without waiting on the network.
    db.execute('''
      ALTER TABLE follow ADD COLUMN remind INTEGER NOT NULL DEFAULT 1;
      ALTER TABLE follow ADD COLUMN alerts INTEGER NOT NULL DEFAULT 1;
      ALTER TABLE follow ADD COLUMN record INTEGER NOT NULL DEFAULT 0;
      CREATE TABLE IF NOT EXISTS reminder (
        id INTEGER PRIMARY KEY,
        kind TEXT NOT NULL,          -- programme | game
        ref TEXT NOT NULL,           -- a game id, or guide id and start for a programme
        item_id TEXT,
        title TEXT NOT NULL,
        at INTEGER NOT NULL,
        done INTEGER NOT NULL DEFAULT 0,
        UNIQUE (kind, ref)
      );
      CREATE TABLE IF NOT EXISTS title_info (
        item_id TEXT PRIMARY KEY,
        tmdb_id INTEGER,
        overview TEXT,
        rating REAL,
        cast_names TEXT,
        trailer TEXT,
        backdrop TEXT,
        similar TEXT,
        fetched_at INTEGER NOT NULL
      ) WITHOUT ROWID;
      PRAGMA user_version = 6;
    ''');
  }
  if (v < 7) _moveToProfiles(db, path);
  if (v < 8) _toV8(db);
  if (v < 9) _addChannelEdits(db);
  if (v < 10) _addTitleGrouping(db);
  if (v < 11) _addClips(db);
  if (v < 12) _addTeamColors(db);
}

// Team colours from the score feed, for the picture band on a game card. The
// game table is only a cache of the feed, so nothing is lost, and each column
// is checked first so this can run twice. ADR 0018.
void _addTeamColors(Database db) {
  bool has(String column) => db.select('PRAGMA table_info(game)').any((r) => r['name'] == column);
  if (!has('home_color')) db.execute('ALTER TABLE game ADD COLUMN home_color TEXT');
  if (!has('away_color')) db.execute('ALTER TABLE game ADD COLUMN away_color TEXT');
  db.execute('PRAGMA user_version = 12');
}

List<Row0> q(Database db, String sql, [List<Object?> args = const []]) =>
    db.select(sql, args).map((r) => Map<String, Object?>.of(r)).toList();

/// Seconds the Guide time setting adds to programme times. Set only by
/// `applyGuideShift` in guide_data.dart, which also covers plain `listing` reads.
int guideShiftS = 0;

/// The number a channel answers to: the user's, or else the provider's.
const chanNumber = 'COALESCE(i.custom_number, i.number)';

/// Where a channel sorts inside its source. A moved channel keeps its number and
/// carries a `place` between two neighbours, so a move rewrites one row however
/// long the list is. `item_place` indexes exactly this expression.
const chanPlace = 'COALESCE(i.place, i.custom_number, i.number, 0)';

/// Every channel list that is not sorted by something else.
const chanOrder = 'i.source_id, $chanPlace, i.id';

/// What every channel list needs: the row plus what is on right now.
///
/// This is the one hot read of `listing`, so it goes to the stored table and
/// keeps the index: a page of 100 channels takes seconds through the shifted view.
/// A source's own guide time arrives per channel through `guide_offset`.
String channelSql(int now) {
  final s = guideShiftS;
  final t = now - s;
  const own = '(i.shift_s + COALESCE(gs.shift_s, 0))';
  return '''
  SELECT i.id, i.name, i.custom_name, i.category_id, COALESCE(i.custom_name, $channelNameColumn) AS title, $chanNumber AS number, i.logo, i.quality, i.feed, i.source_id, i.guide_id, i.shift_s, i.catchup_days,
    (SELECT 1 FROM star s WHERE s.item_id = i.id) AS starred,
    n.title AS now_title, n.start_at + $s + $own AS now_start, n.end_at + $s + $own AS now_end, n.blurb AS now_blurb, n.icon AS now_icon,
    (SELECT title FROM main.listing x WHERE x.guide_id = i.guide_id AND x.start_at >= n.end_at ORDER BY x.start_at LIMIT 1) AS next_title,
    (SELECT start_at + $s + $own FROM main.listing x WHERE x.guide_id = i.guide_id AND x.start_at >= n.end_at ORDER BY x.start_at LIMIT 1) AS next_start
  FROM item i
  LEFT JOIN main.guide_offset gs ON gs.guide_id = i.guide_id
  LEFT JOIN main.listing n ON n.guide_id = i.guide_id AND n.start_at = (
    SELECT max(start_at) FROM main.listing y WHERE y.guide_id = i.guide_id AND y.start_at <= $t - $own
  ) AND n.end_at > $t - $own
''';
}
