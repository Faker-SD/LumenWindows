import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../db.dart';
import '../store.dart';
import 'for_you_data.dart';

const backupVersion = 1;
const autoBackupsKept = 7;
const _maxBackupBytes = 8 * 1024 * 1024;

final _secretName = RegExp(r'pass|pwd|secret|token|auth|cred|login|user|session|cookie|api.?key|url|host', caseSensitive: false);
final _secretValue = RegExp(r'://|password=|passwd=|pwd=|username=|/(live|movie|series|timeshift)/[^/\s]+/[^/\s]+/', caseSensitive: false);

/// True for text that could carry a login: any link, or a stream path with one
/// built in. Nothing in a backup has a reason to hold either.
bool looksSecret(String value) => _secretValue.hasMatch(value);

/// Whether a preference may enter or leave a backup. Checked on the way out
/// and again on the way in, so a hand-edited file cannot plant a login.
bool prefAllowed(String name, String value) => !_machinePrefs.contains(name) && !_secretName.hasMatch(name) && !looksSecret(name) && !looksSecret(value);

// True of this PC alone. A folder or a last screen means nothing on another one.
const _machinePrefs = {'recording.dir', 'ui.last_screen', 'about.seen', 'about.engine'};

List<String> _usernames(Database db) => [
  for (final r in q(db, 'SELECT DISTINCT username FROM source WHERE username IS NOT NULL'))
    if ((r['username'] as String).length > 2) r['username'] as String,
];

/// Only the preferences, for moving settings to another PC.
Map<String, Object?> buildSettings(Database db, {DateTime? now}) {
  final names = _usernames(db);
  return {
    'app': 'vesper',
    'version': backupVersion,
    'kind': 'settings',
    'exported_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
    'prefs': {
      for (final r in q(db, 'SELECT name, value FROM pref'))
        if (r['value'] != null && prefAllowed(r['name'] as String, r['value'] as String) && !names.any((r['value'] as String).contains)) r['name'] as String: r['value'] as String,
    },
  };
}

/// "a, b, c and d."
String _listed(List<String> parts) => '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}.';

String _forYouCount(int n) => '$n For You ${n == 1 ? 'choice' : 'choices'}';

/// What a file holds, to show before anything changes.
class BackupPeek {
  const BackupPeek({required this.prefs, required this.stars, required this.follows, required this.matches, this.forYou = 0, this.madeAt});
  final int prefs;
  final int stars;
  final int follows;
  final int matches;

  /// The person's For You place, settings, added channels and removed stations.
  final int forYou;
  final DateTime? madeAt;

  String get summary => _listed([
    '$prefs ${prefs == 1 ? 'preference' : 'preferences'}',
    '$stars ${stars == 1 ? 'star' : 'stars'}',
    '$follows followed ${follows == 1 ? 'team' : 'teams'}',
    '$matches guide ${matches == 1 ? 'match' : 'matches'}',
    if (forYou > 0) _forYouCount(forYou),
  ]);
}

/// Null when the text is not ours.
BackupPeek? peekBackup(String text) {
  try {
    final data = jsonDecode(text);
    if (data is! Map || data['app'] != 'vesper') return null;
    int n(String part) => data[part] is List ? (data[part] as List).length : 0;
    final personPrefs = data['person_prefs'] is Map ? (data['person_prefs'] as Map).length : 0;
    return BackupPeek(
      prefs: data['prefs'] is Map ? (data['prefs'] as Map).length : 0,
      stars: n('stars'),
      follows: n('follows'),
      matches: n('matches'),
      forYou: personPrefs + n('for_you_picks') + n('for_you_drops'),
      madeAt: DateTime.tryParse('${data['exported_at']}')?.toLocal(),
    );
  } on FormatException {
    return null;
  }
}

// Worked out from everything else, so it is made again rather than carried.
const _derivedPersonPrefs = {'fy.made'};

/// Whether one of the person's own preferences may enter or leave a backup.
bool _personPrefAllowed(String name, String value) => !_derivedPersonPrefs.contains(name) && prefAllowed(name, value);

/// A removed station For You knows by its key. A key made from a channel's id
/// ('p:') means nothing on another PC, and a key never holds a link.
bool _dropAllowed(Object? station, Object? label) =>
    station is String && station.isNotEmpty && !station.startsWith('p:') && !looksSecret(station) && (label == null || (label is String && !looksSecret(label)));

/// The whole backup. It reads named columns from named tables only. The source
/// table, item urls and the keystore are never touched, so a password has no
/// path in. The filters below are a second line of defence for preferences.
///
/// The open profile's For You parts are added only when it has some, so a
/// backup from before For You and one from a person who never used it read
/// the same. The list itself is not carried: it is made again from these.
Map<String, Object?> buildBackup(Database db, {DateTime? now}) {
  final names = _usernames(db);
  final personPrefs = {
    for (final r in q(db, 'SELECT name, value FROM person_pref'))
      if (r['value'] != null && _personPrefAllowed(r['name'] as String, r['value'] as String) && !names.any((r['value'] as String).contains)) r['name'] as String: r['value'] as String,
  };
  final picks = [
    for (final r in q(db, 'SELECT p.item_id, p.at, i.kind, i.title FROM for_you_pick p JOIN item i ON i.id = p.item_id ORDER BY p.at'))
      if (!looksSecret(r['title'] as String)) {'id': r['item_id'], 'kind': r['kind'], 'title': r['title'], 'at': r['at']},
  ];
  final drops = [
    for (final r in q(db, 'SELECT station, label, at FROM for_you_drop ORDER BY at'))
      if (_dropAllowed(r['station'], r['label'])) {'station': r['station'], 'label': r['label'], 'at': r['at']},
  ];
  return {
    'app': 'vesper',
    'version': backupVersion,
    'exported_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
    'prefs': {
      for (final r in q(db, 'SELECT name, value FROM pref'))
        if (r['value'] != null && prefAllowed(r['name'] as String, r['value'] as String) && !names.any((r['value'] as String).contains)) r['name'] as String: r['value'] as String,
    },
    'stars': [
      for (final r in q(db, 'SELECT s.item_id, s.at, i.kind, i.title FROM star s JOIN item i ON i.id = s.item_id ORDER BY s.at'))
        if (!looksSecret(r['title'] as String)) {'id': r['item_id'], 'kind': r['kind'], 'title': r['title'], 'at': r['at']},
    ],
    'follows': [
      for (final r in q(db, 'SELECT team, at FROM follow ORDER BY at')) {'team': r['team'], 'at': r['at']},
    ],
    'sports': [
      for (final r in q(db, 'SELECT sport, at FROM fav_sport ORDER BY at')) {'sport': r['sport'], 'at': r['at']},
    ],
    'matches': [
      // A null guide id is a choice too: the user cleared a wrong match.
      for (final r in q(db, "SELECT id, title, guide_id FROM item WHERE kind = 'live' AND guide_how = 'manual'"))
        if (!looksSecret(r['title'] as String) && !looksSecret('${r['guide_id']}')) {'id': r['id'], 'title': r['title'], 'guide_id': r['guide_id']},
    ],
    if (personPrefs.isNotEmpty) 'person_prefs': personPrefs,
    if (picks.isNotEmpty) 'for_you_picks': picks,
    if (drops.isNotEmpty) 'for_you_drops': drops,
  };
}

class BackupResult {
  const BackupResult({this.error, this.prefs = 0, this.stars = 0, this.follows = 0, this.matches = 0, this.forYou = 0, this.missing = 0});
  final String? error;
  final int prefs;
  final int stars;
  final int follows;
  final int matches;

  /// For You settings, added channels and removed stations that came back.
  final int forYou;

  /// Stars, matches and For You channels for titles this PC does not have yet.
  final int missing;

  String get summary {
    if (error != null) return error!;
    final parts = [
      '$prefs ${prefs == 1 ? 'preference' : 'preferences'}',
      '$stars ${stars == 1 ? 'star' : 'stars'}',
      '$follows followed ${follows == 1 ? 'team' : 'teams'}',
      '$matches ${matches == 1 ? 'match' : 'matches'}',
      if (forYou > 0) _forYouCount(forYou),
    ];
    final got = 'Restored ${_listed(parts)}';
    return missing == 0 ? got : '$got $missing saved ${missing == 1 ? 'item was' : 'items were'} not found on this PC. Add the same source, then import again.';
  }
}

List<Map<String, Object?>> _rows(Object? list) => list is List ? list.whereType<Map>().map((m) => m.cast<String, Object?>()).toList() : const [];

/// Finds an item by id when the title agrees, otherwise by kind and title.
/// Ids hold a source number, which can mean a different account on another PC.
class _Finder {
  _Finder(Database db, List<Map<String, Object?>> rows, this.kind) {
    final ids = rows.map((r) => r['id']).whereType<String>().toList();
    final titles = rows.map((r) => r['title']).whereType<String>().toList();
    for (final (column, values) in [('id', ids), ('title', titles)]) {
      for (var i = 0; i < values.length; i += 400) {
        final part = values.sublist(i, (i + 400).clamp(0, values.length));
        for (final r in q(db, 'SELECT id, kind, title FROM item WHERE $column IN (${part.map((_) => '?').join(',')})', part)) {
          byId[r['id'] as String] = r['title'] as String;
          byTitle.putIfAbsent('${r['kind']}|${r['title']}', () => r['id'] as String);
        }
      }
    }
  }
  final String kind;
  final byId = <String, String>{};
  final byTitle = <String, String>{};

  String? find(Map<String, Object?> r) {
    final id = r['id'];
    final title = r['title'];
    if (id is String && title is String && byId[id] == title) return id;
    return title is String ? byTitle['${r['kind'] ?? kind}|$title'] : null;
  }
}

/// Applies a backup to the database, all of it or none of it.
BackupResult applyBackup(Database db, String text) {
  final Object? data;
  try {
    data = jsonDecode(text);
  } on FormatException {
    return const BackupResult(error: 'That file is not a Vesper backup.');
  }
  if (data is! Map || data['app'] != 'vesper') return const BackupResult(error: 'That file is not a Vesper backup.');
  final version = data['version'];
  if (version is! int || version > backupVersion) return const BackupResult(error: 'This backup was made by a newer Vesper. Update Vesper, then import it.');

  final prefs = data['prefs'] is Map ? (data['prefs'] as Map).cast<Object?, Object?>() : const <Object?, Object?>{};
  final stars = _rows(data['stars']);
  final follows = _rows(data['follows']);
  final matches = _rows(data['matches']);
  final starFinder = _Finder(db, stars, 'live');
  final matchFinder = _Finder(db, matches, 'live');
  // Missing from a backup made before For You, which leaves For You as it is.
  final personPrefs = data['person_prefs'] is Map ? (data['person_prefs'] as Map).cast<Object?, Object?>() : const <Object?, Object?>{};
  final picks = _rows(data['for_you_picks']);
  final pickFinder = _Finder(db, picks, 'live');
  var prefCount = 0, starCount = 0, followCount = 0, matchCount = 0, forYouCount = 0, missing = 0;
  int stamp(Object? v) => v is int ? v : nowS();
  // For You keeps its moments in microseconds.
  int stampUs(Object? v) => v is int ? v : DateTime.now().microsecondsSinceEpoch;

  db.execute('BEGIN');
  try {
    prefs.forEach((name, value) {
      if (name is String && value is String && prefAllowed(name, value)) {
        db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [name, value]);
        prefCount++;
      }
    });
    for (final r in stars) {
      final id = starFinder.find(r);
      if (id == null) {
        missing++;
        continue;
      }
      db.execute('INSERT OR IGNORE INTO star (item_id, at) VALUES (?, ?)', [id, stamp(r['at'])]);
      starCount++;
    }
    for (final r in follows) {
      final team = r['team'];
      if (team is! String || team.isEmpty || looksSecret(team)) continue;
      db.execute('INSERT OR IGNORE INTO follow (team, at) VALUES (?, ?)', [team, stamp(r['at'])]);
      followCount++;
    }
    for (final r in _rows(data['sports'])) {
      final sport = r['sport'];
      if (sport is String && sport.isNotEmpty && !looksSecret(sport)) db.execute('INSERT OR IGNORE INTO fav_sport (sport, at) VALUES (?, ?)', [sport, stamp(r['at'])]);
    }
    for (final r in matches) {
      final id = matchFinder.find(r);
      final guide = r['guide_id'];
      if (id == null || (guide != null && guide is! String) || looksSecret('$guide')) {
        missing++;
        continue;
      }
      db.execute("UPDATE item SET guide_id = ?, guide_how = 'manual' WHERE id = ?", [guide, id]);
      matchCount++;
    }
    // The open profile's For You. Its settings replace the current ones, as
    // preferences do; added channels and removed stations join what is here.
    personPrefs.forEach((name, value) {
      if (name is String && value is String && _personPrefAllowed(name, value)) {
        db.execute('INSERT OR REPLACE INTO person_pref (name, value) VALUES (?, ?)', [name, value]);
        forYouCount++;
      }
    });
    for (final r in picks) {
      final id = pickFinder.find(r);
      if (id == null) {
        missing++;
        continue;
      }
      db.execute('INSERT OR IGNORE INTO for_you_pick (item_id, at) VALUES (?, ?)', [id, stampUs(r['at'])]);
      forYouCount++;
    }
    for (final r in _rows(data['for_you_drops'])) {
      if (!_dropAllowed(r['station'], r['label'])) continue;
      db.execute('INSERT OR IGNORE INTO for_you_drop (station, label, at) VALUES (?, ?, ?)', [r['station'], r['label'], stampUs(r['at'])]);
      forYouCount++;
    }
    db.execute('COMMIT');
  } catch (_) {
    db.execute('ROLLBACK');
    return const BackupResult(error: 'The backup could not be restored. Nothing was changed.');
  }
  return BackupResult(prefs: prefCount, stars: starCount, follows: followCount, matches: matchCount, forYou: forYouCount, missing: missing);
}

String _stamp(DateTime d, {bool minutes = true}) {
  String two(int v) => '$v'.padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}${minutes ? '-${two(d.hour)}${two(d.minute)}' : ''}';
}

/// One of the daily copies.
class AutoBackup {
  const AutoBackup(this.path, this.day, this.bytes);
  final String path;
  final String day;
  final int bytes;
}

extension BackupData on Store {
  String get backupsDir => p.join(supportDir, 'backups');

  /// Today's copy, unless it exists, keeping the newest [autoBackupsKept].
  /// [force] writes one anyway, as a way back from an import.
  Future<void> autoBackup({DateTime? now, bool force = false}) async {
    final d = now ?? DateTime.now();
    await Directory(backupsDir).create(recursive: true);
    final file = File(p.join(backupsDir, 'vesper-${_stamp(d, minutes: false)}.json'));
    if (force || !await file.exists()) await file.writeAsString(jsonEncode(buildBackup(db, now: d)));
    final all = await autoBackups();
    for (final old in all.skip(autoBackupsKept)) {
      await File(old.path).delete();
    }
  }

  /// Newest first.
  Future<List<AutoBackup>> autoBackups() async {
    final dir = Directory(backupsDir);
    if (!await dir.exists()) return const [];
    final out = <AutoBackup>[];
    await for (final f in dir.list()) {
      final name = p.basename(f.path);
      if (f is File && name.startsWith('vesper-') && name.endsWith('.json')) out.add(AutoBackup(f.path, name.substring(7, name.length - 5), await f.length()));
    }
    return out..sort((a, b) => b.day.compareTo(a.day));
  }

  /// Reads a file for the question asked before restoring it.
  Future<BackupPeek?> peekBackupFile(String path) async {
    try {
      final f = File(path);
      return await f.length() > _maxBackupBytes ? null : peekBackup(await f.readAsString());
    } on FileSystemException {
      return null;
    }
  }

  /// Writes the settings alone, next to recordings.
  Future<String> exportSettings() async {
    final d = DateTime.now();
    final path = p.join(recordingsDir, 'vesper-settings-${_stamp(d)}.json');
    await Directory(recordingsDir).create(recursive: true);
    await File(path).writeAsString(const JsonEncoder.withIndent('  ').convert(buildSettings(db, now: d)));
    return path;
  }

  /// Writes a backup next to recordings and returns the file's path.
  Future<String> exportBackup() async {
    final d = DateTime.now();
    final path = p.join(recordingsDir, 'vesper-backup-${_stamp(d)}.json');
    await Directory(recordingsDir).create(recursive: true);
    await File(path).writeAsString(const JsonEncoder.withIndent('  ').convert(buildBackup(db, now: d)));
    return path;
  }

  Future<BackupResult> importBackup(String path) async {
    try {
      final f = File(path);
      if (await f.length() > _maxBackupBytes) return const BackupResult(error: 'That file is too large to be a Vesper backup.');
      final text = await f.readAsString();
      // What this replaces goes first, so an import can always be undone.
      if (peekBackup(text) != null) await autoBackup(force: true).catchError((Object _) {});
      final r = applyBackup(db, text);
      if (r.error == null) {
        // For You is made from what just came back, so it is made again now.
        // That tells screens too. If it fails, the next change makes it.
        if (r.forYou == 0) {
          changed();
        } else {
          try {
            composeForYou();
          } catch (_) {
            changed();
          }
        }
      }
      return r;
    } on FileSystemException {
      return const BackupResult(error: 'That file could not be read.');
    } on FormatException {
      return const BackupResult(error: 'That file is not a Vesper backup.');
    }
  }
}
