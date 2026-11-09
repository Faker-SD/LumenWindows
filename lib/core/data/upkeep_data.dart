import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../log.dart';
import '../store.dart';
import 'backup_data.dart';
import 'capture_data.dart';
import 'match_data.dart';
import 'settings_data.dart';

// Everything for looking after what Vesper keeps on the device: how much room
// it takes, the report a person can read and save, and starting over.

/// Bytes each thing takes on disk.
class StorageReport {
  const StorageReport({required this.database, required this.guide, required this.schedule, required this.logs, required this.backups});
  final int database;
  final int guide;
  final int schedule;
  final int logs;
  final int backups;

  /// What is really on disk: guide and schedule rows live inside the database.
  int get total => database + logs + backups;
}

/// Size of some tables and their indexes. `dbstat` is exact when the build has
/// it. Otherwise the row sizes are added up, which is close enough to decide
/// whether clearing something is worth it.
(int, int) measureTables(Database db) {
  int exact(List<String> names) => db.select('SELECT coalesce(sum(pgsize), 0) n FROM dbstat WHERE name IN (${names.map((_) => '?').join(',')})', names).first['n'] as int;
  try {
    return (exact(['listing', 'listing_end', 'guide_name']), exact(['game', 'game_start']));
  } on SqliteException {
    final guide = db.select('SELECT coalesce(sum(length(guide_id) + length(title) + coalesce(length(blurb), 0) + 24), 0) n FROM main.listing').first['n'] as int;
    final names = db.select('SELECT coalesce(sum(length(name) + length(guide_id) + 8), 0) n FROM guide_name').first['n'] as int;
    final games = db.select('SELECT count(*) * 320 n FROM game').first['n'] as int;
    return (guide + names, games);
  }
}

/// A big guide takes seconds to add up, so it happens on its own connection.
Future<(int, int)> _measureAway(String path) => Isolate.run(() {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    db.execute('PRAGMA busy_timeout = 8000');
    return measureTables(db);
  } finally {
    db.close();
  }
});

Future<int> _folderBytes(String path) async {
  final dir = Directory(path);
  if (!await dir.exists()) return 0;
  var sum = 0;
  await for (final f in dir.list()) {
    if (f is File) sum += await f.length();
  }
  return sum;
}

/// A short report, in plain text, for a person to read first. It carries counts
/// and redacted log lines only: no names, addresses, logins or channels.
String buildReport({required String version, required String system, required Map<String, int> sources, required Map<String, int> library, required List<String> logLines, DateTime? now}) {
  final had = sources.entries.map((e) => '${e.value} ${e.key}').join(', ');
  final items = library.entries.map((e) => '${e.value} ${e.key}').join(', ');
  return [
    'Vesper problem report',
    'Made ${(now ?? DateTime.now()).toIso8601String()}',
    'Vesper $version on $system',
    'Sources: ${had.isEmpty ? 'none' : had}',
    'Library: ${items.isEmpty ? 'empty' : items}',
    '',
    'Recent log',
    if (logLines.isEmpty) 'Nothing logged yet.',
    ...logLines,
    '',
  ].join('\n');
}

const pendingResetFile = 'reset.pending';
const _exportNames = ['vesper-backup-', 'vesper-settings-', 'vesper-report-'];

Future<bool> _tryDelete(FileSystemEntity e) async {
  for (var i = 0; i < 3; i++) {
    try {
      await e.delete(recursive: true);
      return true;
    } on FileSystemException {
      if (!await e.exists()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }
  return false;
}

/// Deletes everything in [home], leaving [keep] and any folder holding it, along
/// with the videos inside. The files Vesper exported beside the videos go too.
/// Windows can refuse a file still held open, so whatever survives is left to
/// [finishReset] on the next launch. True when all of it went.
Future<bool> wipeAppData(String home, {required String keep}) async {
  var clean = true;
  final safe = p.normalize(p.absolute(keep));
  final dir = Directory(home);
  if (await dir.exists()) {
    await for (final e in dir.list()) {
      final path = p.normalize(p.absolute(e.path));
      if (p.equals(path, safe)) continue;
      if (p.isWithin(path, safe)) {
        clean = await wipeAppData(e.path, keep: keep) && clean;
      } else if (!await _tryDelete(e)) {
        clean = false;
      }
    }
  }
  final kept = Directory(keep);
  if (await kept.exists()) {
    await for (final e in kept.list()) {
      final name = p.basename(e.path);
      if (e is File && _exportNames.any(name.startsWith) && !await _tryDelete(e)) clean = false;
    }
  }
  return clean;
}

/// Finishes a reset that could not delete everything. Runs before the database opens.
Future<void> finishReset(String home, String keep) async {
  final mark = File(p.join(home, pendingResetFile));
  if (!await mark.exists()) return;
  final where = (await mark.readAsString()).trim();
  await wipeAppData(home, keep: where.isEmpty ? keep : where);
}

extension UpkeepData on Store {
  Future<StorageReport> storageReport() async {
    final (guide, schedule) = await _measureAway(dbPath);
    return StorageReport(database: databaseBytes, guide: guide, schedule: schedule, logs: await vlog.bytes(), backups: await _folderBytes(backupsDir));
  }

  /// The games and scores saved from the public feed. They come back on the
  /// next refresh, so this asks for one straight away.
  Future<void> clearSchedule({bool refetch = true}) async {
    db.execute('DELETE FROM game');
    clearMatchCache();
    changed();
    if (refetch) await refreshScores(days: 8);
  }

  Future<String> problemReport({int lines = 300}) async {
    final kinds = <String, int>{};
    for (final r in sql('SELECT type, count(*) n FROM source GROUP BY type')) {
      kinds[r['type'] == 'xtream' ? 'accounts' : (r['type'] == 'file' ? 'playlist files' : 'playlist links')] = r['n'] as int;
    }
    final items = {
      for (final e in libraryCounts().entries) (const {'live': 'channels', 'movie': 'movies', 'series': 'series'}[e.key] ?? e.key): e.value,
    };
    return vlog.clean(buildReport(version: vesperVersion, system: '${Platform.operatingSystem} ${Platform.operatingSystemVersion}', sources: kinds, library: items, logLines: await vlog.recent(lines: lines)));
  }

  /// Writes a report next to recordings and returns its path.
  Future<String> saveReport(String text) async {
    final d = DateTime.now();
    String two(int v) => '$v'.padLeft(2, '0');
    final path = p.join(recordingsDir, 'vesper-report-${d.year}-${two(d.month)}-${two(d.day)}-${two(d.hour)}${two(d.minute)}.txt');
    await Directory(recordingsDir).create(recursive: true);
    await File(path).writeAsBytes(utf8.encode(text));
    return path;
  }

  /// Deletes everything Vesper keeps here, keystore included, and leaves recorded
  /// videos where they are. The Store is finished afterwards: the database is
  /// gone, so the caller closes the app, and the next launch is a first run.
  Future<void> resetEverything() async {
    final home = supportDir;
    final keep = recordingsDir;
    try {
      await wipeSecrets();
    } catch (_) {
      // Keep going. A keystore that fails must not leave the rest behind.
    }
    await stopCaptureScheduler();
    await vlog.flush();
    vlog.close();
    dispose();
    if (!await wipeAppData(home, keep: keep)) {
      await File(p.join(home, pendingResetFile)).writeAsString(keep);
    }
  }
}
