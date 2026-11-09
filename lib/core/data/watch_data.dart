import 'dart:io';

import 'package:path/path.dart' as p;

import '../db.dart';
import '../kids.dart';
import '../store.dart';

const openLastPref = 'player.open_last';

/// The `resume` and `watched` key of a recording, which has no `item` row.
String clipId(int captureId) => 'clip:$captureId';

enum ClipState { ready, missing, failed }

/// What a finished recording can do. Only [ClipState.ready] plays.
ClipState clipState(Row0 capture, {required bool exists, required int size}) {
  if (capture['state'] == 'failed') return ClipState.failed;
  return capture['path'] == null || !exists || size <= 0 ? ClipState.missing : ClipState.ready;
}

/// The playing length once a viewing has measured it. Before that, a recording
/// started by hand ran from its start to its stop. A scheduled one can end early
/// and its padding varies, so its programme times do not say how long the file is.
int? clipLengthMs(Row0 capture, int? measuredMs) {
  if (measuredMs != null && measuredMs > 0) return measuredMs;
  final start = capture['start_at'] as int;
  final end = capture['end_at'] as int?;
  if (((capture['pad_s'] as int?) ?? 0) != 0 || end == null || end <= start) return null;
  return (end - start) * 1000;
}

/// One row of the Recordings page.
class Clip {
  const Clip(this.row, this.state, this.size);
  final Row0 row;
  final ClipState state;
  final int size;

  int get id => row['id'] as int;
  String get title => row['title'] as String;

  /// A moment saved from the last few minutes, rather than a recording.
  bool get isClip => row['kind'] == 'clip';
  String? get path => row['path'] as String?;
  int get startAt => row['start_at'] as int;
  int? get lengthMs => clipLengthMs(row, row['len_ms'] as int?);

  /// Finishing a clip clears its resume point and stamps it as watched.
  bool get watched => row['seen_at'] != null;

  /// How far through, from 0 to 1, or null if it has not been started.
  double? get progress {
    final pos = row['pos_ms'] as int?;
    final len = row['len_ms'] as int?;
    return pos == null || len == null || len <= 0 ? null : pos / len;
  }
}

/// Shows a file in the system's file manager.
Future<void> revealFile(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.run('explorer.exe', ['/select,', path]);
    } else if (Platform.isMacOS) {
      await Process.run('open', ['-R', path]);
    } else {
      await Process.run('xdg-open', [p.dirname(path)]);
    }
  } on ProcessException {
    // No file manager to open. The path is on the Playback page of Settings.
  }
}

/// Opens a folder in the system's file manager.
Future<void> openFolder(String path) async {
  try {
    await Directory(path).create(recursive: true);
    await Process.run(Platform.isWindows ? 'explorer.exe' : (Platform.isMacOS ? 'open' : 'xdg-open'), [path]);
  } on Exception {
    // No file manager to open. The path is on screen beside the button.
  }
}

/// Opening straight into the player, and recordings as things to watch.
extension WatchData on Store {
  bool get openLast => pref(openLastPref) == '1';

  /// The channel to open at launch, or null to start on Home. A channel that
  /// has gone or been hidden is a reason to stop, not to pick a different one:
  /// the setting promises the last channel, so a stand-in would be a surprise.
  String? startChannel() {
    if (!openLast) return null;
    final last = sql("SELECT item_id FROM watched WHERE item_id GLOB 's[0-9]*:l*' ORDER BY at DESC LIMIT 1").firstOrNull?['item_id'] as String?;
    if (last == null) return null;
    return sql('SELECT 1 FROM item i WHERE i.id = ? AND $liveVisible', [last]).isEmpty ? null : last;
  }

  /// Recordings that have finished, one way or another. Newest first.
  Future<List<Clip>> clips() async {
    final rows = sql(
      "SELECT c.*, r.pos_ms, r.len_ms, w.at AS seen_at FROM capture c LEFT JOIN resume r ON r.item_id = 'clip:' || c.id LEFT JOIN watched w ON w.item_id = 'clip:' || c.id "
      "WHERE c.state IN ('done', 'failed') AND $kidsSafeClip ORDER BY c.start_at DESC LIMIT 500",
    );
    final out = <Clip>[];
    for (final r in rows) {
      final path = r['path'] as String?;
      final stat = path == null ? null : await File(path).stat();
      final exists = stat != null && stat.type != FileSystemEntityType.notFound;
      final size = exists ? stat.size : 0;
      out.add(Clip(r, clipState(r, exists: exists, size: size), size));
    }
    return out;
  }

  /// What is scheduled or recording now, the running ones first.
  List<Row0> pendingCaptures() => sql("SELECT * FROM capture c WHERE state IN ('recording', 'scheduled') AND $kidsSafeClip ORDER BY state, start_at");

  Future<Playable?> clipPlayable(int id) async {
    final c = sql("SELECT * FROM capture WHERE id = ? AND state = 'done'", [id]).firstOrNull;
    final path = c?['path'] as String?;
    if (path == null || !await File(path).exists()) return null;
    return Playable(path, false, c!['title'] as String, itemId: clipId(id));
  }

  /// Removes the file, then the row and its history. False when the file could
  /// not be removed, usually because something has it open, and the row stays
  /// so it can be tried again. A recording in progress is never touched.
  Future<bool> deleteClip(int id) async {
    final c = sql("SELECT path FROM capture WHERE id = ? AND state IN ('done', 'failed')", [id]).firstOrNull;
    if (c == null) return false;
    final path = c['path'] as String?;
    if (path != null) {
      final f = File(path);
      try {
        if (await f.exists()) await f.delete();
      } on FileSystemException {
        return false;
      }
    }
    db.execute('DELETE FROM capture WHERE id = ?', [id]);
    // Capture ids can come round again, so nobody's history of this one may stay.
    eachProfile(db, dbPath, (schema) {
      db.execute('DELETE FROM $schema.resume WHERE item_id = ?', [clipId(id)]);
      db.execute('DELETE FROM $schema.watched WHERE item_id = ?', [clipId(id)]);
    });
    changed();
    return true;
  }
}
