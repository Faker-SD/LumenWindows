import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../db.dart';
import '../log.dart';
import '../recorder.dart';
import '../store.dart';
import 'play_data.dart';
import 'later_data.dart';

const recordingDirPref = 'recording.dir';
const startEarlyPref = 'recording.early_s';
const endLatePref = 'recording.late_s';

/// In a row's `pad_s`: use Start early and End late from Settings, as they stand
/// when the recording runs. The two have one column between them, and a number
/// here for each row would freeze them at the moment it was scheduled.
const padFromSettings = -1;

/// Seconds either side of a programme.
typedef Pads = ({int early, int late});

const defaultPads = (early: 120, late: 120);
const padStepS = 60;
const padMostS = 30 * 60;

/// Adds a recording for later. `startAt` and `endAt` are the programme's own
/// times: padding is kept apart so the row still shows when it really airs.
/// Scheduling the same programme twice returns the first row. With no [padS]
/// it follows the two settings.
int scheduleCapture(Store store, String itemId, String title, int startAt, int endAt, {int? padS}) {
  if (endAt <= startAt) throw ArgumentError('A recording must end after it starts');
  final have = store.sql("SELECT id FROM capture WHERE item_id = ? AND start_at = ? AND state = 'scheduled'", [itemId, startAt]).firstOrNull;
  if (have != null) return have['id'] as int;
  store.db.execute("INSERT INTO capture (item_id, title, start_at, end_at, state, pad_s) VALUES (?, ?, ?, ?, 'scheduled', ?)", [itemId, title, startAt, endAt, padS == null ? padFromSettings : (padS < 0 ? 0 : padS)]);
  final id = store.db.lastInsertRowId;
  store.changed();
  return id;
}

enum CaptureStep { wait, start, missed }

int _pad(Row0 c, int fromSettings) {
  final own = (c['pad_s'] as int?) ?? 0;
  return own == padFromSettings ? fromSettings : own;
}

int captureOpensAt(Row0 c, [Pads pads = defaultPads]) => (c['start_at'] as int) - _pad(c, pads.early);
int captureClosesAt(Row0 c, [Pads pads = defaultPads]) => (c['end_at'] as int) + _pad(c, pads.late);

/// What a scheduled capture should do at a moment in time.
CaptureStep captureStep(Row0 c, int now, [Pads pads = defaultPads]) {
  if (now >= captureClosesAt(c, pads)) return CaptureStep.missed;
  return now >= captureOpensAt(c, pads) ? CaptureStep.start : CaptureStep.wait;
}

String captureFileName(String title, int stamp) {
  final safe = title.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final short = safe.length > 80 ? safe.substring(0, 80).trim() : safe;
  return '${short.isEmpty ? 'Recording' : short} $stamp.ts';
}

extension CaptureData on Store {
  Pads get capturePads => (early: int.tryParse(pref(startEarlyPref) ?? '') ?? defaultPads.early, late: int.tryParse(pref(endLatePref) ?? '') ?? defaultPads.late);

  /// Moves the recordings folder, once a file can really be written there.
  /// Null goes back to the first folder. False leaves things as they were.
  Future<bool> setRecordingsDir(String? path) async {
    if (path == null) {
      later.dropPref(recordingDirPref);
      db.execute('DELETE FROM pref WHERE name = ?', [recordingDirPref]);
      changed();
      return true;
    }
    try {
      await Directory(path).create(recursive: true);
      final probe = File(p.join(path, '.vesper-write-check'));
      await probe.writeAsString('');
      await probe.delete();
    } on FileSystemException {
      return false;
    }
    setPref(recordingDirPref, path);
    return true;
  }

  /// A recording started by hand in the player.
  int beginCapture(String itemId, String title, String path) {
    db.execute("INSERT INTO capture (item_id, title, path, start_at, state) VALUES (?, ?, ?, ?, 'recording')", [itemId, title, path, nowS()]);
    final id = db.lastInsertRowId;
    changed();
    return id;
  }

  void endCapture(int id, {String state = 'done'}) {
    db.execute('UPDATE capture SET state = ?, end_at = coalesce(end_at, ?) WHERE id = ?', [state, nowS(), id]);
    changed();
  }

  Future<String> capturePath(String title, int stamp) async {
    await Directory(recordingsDir).create(recursive: true);
    return p.join(recordingsDir, captureFileName(title, stamp));
  }

  /// A moment saved from the last few minutes of a live channel. It is finished
  /// the moment it is saved, so it goes straight in as done.
  int addClip(String itemId, String title, String path, int startAt, int endAt) {
    db.execute("INSERT INTO capture (item_id, title, path, start_at, end_at, state, kind) VALUES (?, ?, ?, ?, ?, 'done', 'clip')", [itemId, title, path, startAt, endAt]);
    final id = db.lastInsertRowId;
    changed();
    return id;
  }

  /// Where a new clip's file goes: a Clips folder inside the recordings folder.
  Future<String> clipFilePath(String title, int stamp) async {
    final dir = p.join(recordingsDir, 'Clips');
    await Directory(dir).create(recursive: true);
    return p.join(dir, captureFileName(title, stamp));
  }

  List<Row0> scheduledCaptures() => sql("SELECT * FROM capture WHERE state = 'scheduled' ORDER BY start_at");

  void cancelCapture(int id) {
    db.execute("DELETE FROM capture WHERE id = ? AND state = 'scheduled'", [id]);
    changed();
  }

  /// Recordings holding one of a source's connections right now.
  int recordingsOn(int sourceId) => sql("SELECT count(*) n FROM capture c JOIN item i ON i.id = c.item_id WHERE c.state = 'recording' AND i.source_id = ?", [sourceId]).first['n'] as int;

  /// Tidies rows left behind when a copy of Vesper closed mid-recording. One
  /// still on air goes back to waiting with its file, so the copy that takes
  /// over carries on in that same file.
  void sweepCaptures(int now, {bool Function(String path)? hasData}) {
    final has = hasData ?? (String path) => File(path).existsSync() && File(path).lengthSync() > 0;
    for (final c in sql("SELECT * FROM capture WHERE state = 'recording'")) {
      final path = c['path'] as String?;
      if (c['end_at'] != null && now < captureClosesAt(c, capturePads)) {
        db.execute("UPDATE capture SET state = 'scheduled' WHERE id = ?", [c['id']]);
      } else {
        endCapture(c['id'] as int, state: path != null && has(path) ? 'done' : 'failed');
      }
    }
    changed();
  }
}

/// Something that can record one channel to a file. Tests use a stand-in.
abstract class CaptureRecorder {
  Future<bool> start(String path);
  Future<void> stop();

  /// True once the stream has gone for good.
  bool get dead;
  Future<bool> hasData(String path);
}

typedef RecorderFor = CaptureRecorder Function(Row0 capture);

class _GrabRecorder implements CaptureRecorder {
  _GrabRecorder(this.store, this.itemId);
  final Store store;
  final String itemId;
  StreamGrab? _g;

  @override
  bool get dead => _g?.dead ?? true;

  // A feed that refuses is swapped for the next one that carries the channel.
  @override
  Future<bool> start(String path) async {
    final tried = {itemId};
    var pl = await store.playQuietly(itemId);
    while (pl != null) {
      final g = StreamGrab(pl.url, path);
      _g = g;
      if (await g.start()) return true;
      await g.stop();
      pl = await store.fallbackFeed(itemId, tried, quiet: true);
    }
    return false;
  }

  @override
  Future<void> stop() async {
    final g = _g;
    _g = null;
    await g?.stop();
  }

  @override
  Future<bool> hasData(String path) async {
    final f = File(path);
    return await f.exists() && await f.length() > 0;
  }
}

class _Job {
  _Job(this.id, this.path, this.closesAt, this.rec);
  final int id;
  final String path;
  final int closesAt;
  final CaptureRecorder rec;
}

/// When the next scheduled recording should begin, or null with none waiting.
int? nextCaptureOpensAt(Store store) {
  final pads = store.capturePads;
  int? next;
  for (final c in store.scheduledCaptures()) {
    final at = captureOpensAt(c, pads);
    if (next == null || at < next) next = at;
  }
  return next;
}

/// Only one copy of Vesper records: the one holding this file's lock. Another,
/// such as one started in the background while the window is open too, waits
/// its turn. The system lets go of the lock when its copy closes, however it
/// closes.
class RecordingLock {
  RecordingLock(this.dir);
  final String dir;
  RandomAccessFile? _file;

  bool get held => _file != null;

  Future<bool> take() async {
    if (_file != null) return true;
    RandomAccessFile? f;
    try {
      await Directory(dir).create(recursive: true);
      f = await File(p.join(dir, 'recording.lock')).open(mode: FileMode.append);
      // A fixed byte: Windows will not lock the empty range of an empty file.
      await f.lock(FileLock.exclusive, 0, 1);
      _file = f;
      return true;
    } catch (_) {
      await f?.close().catchError((Object _) => f!);
      return false;
    }
  }

  Future<void> release() async {
    final f = _file;
    _file = null;
    await f?.close().catchError((Object _) => f);
  }
}

/// Starts scheduled recordings on time while this copy of Vesper is running and
/// holds the [RecordingLock].
class CaptureScheduler {
  CaptureScheduler(this.store, {RecorderFor? recorder, int Function()? clock, this.onNext})
    : _make = recorder ?? ((c) => _GrabRecorder(store, c['item_id'] as String)),
      _clock = clock ?? nowS,
      lock = RecordingLock(store.supportDir);

  final Store store;
  final RecorderFor _make;
  final int Function() _clock;
  final RecordingLock lock;

  /// Told each time the next recording's start changes, with null when none is
  /// left, so the system can be asked to start Vesper for it while it is closed.
  final void Function(int? opensAt)? onNext;
  int? _told;
  bool _toldOnce = false;

  final _jobs = <int, _Job>{};
  Timer? _timer;
  bool _busy = false;

  int get running => _jobs.length;

  /// True while this copy is the one that records.
  bool get holding => lock.held;

  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => tick());
    tick();
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    for (final j in _jobs.values.toList()) {
      await _finish(j);
    }
    await lock.release();
  }

  /// Lets go of every recording without calling it done, for a copy closing
  /// while another takes over: the rows stay recording, and the next holder of
  /// the lock carries each on in its own file.
  Future<void> handOver() async {
    _timer?.cancel();
    _timer = null;
    for (final j in _jobs.values.toList()) {
      _jobs.remove(j.id);
      await j.rec.stop().catchError((Object _) {});
    }
    await lock.release();
  }

  /// One pass. Overlapping passes would start a recording twice.
  Future<void> tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final now = _clock();
      if (!lock.held) {
        // Another copy is recording. It tidies its own rows, so this one waits.
        if (!await lock.take()) return;
        store.sweepCaptures(now);
      }
      final next = nextCaptureOpensAt(store);
      if (onNext != null && (!_toldOnce || next != _told)) {
        _told = next;
        _toldOnce = true;
        onNext!(next);
      }
      final pads = store.capturePads;
      for (final j in _jobs.values.toList()) {
        if (now >= j.closesAt || j.rec.dead) await _finish(j);
      }
      for (final c in store.scheduledCaptures()) {
        final id = c['id'] as int;
        if (_jobs.containsKey(id)) continue;
        switch (captureStep(c, now, pads)) {
          case CaptureStep.wait:
            break;
          case CaptureStep.missed:
            store.endCapture(id, state: 'failed');
          case CaptureStep.start:
            await _begin(c, now);
        }
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _begin(Row0 c, int now) async {
    final id = c['id'] as int;
    final rec = _make(c);
    try {
      // A recording taken over from a copy that closed keeps its file.
      final path = (c['path'] as String?) ?? await store.capturePath(c['title'] as String, now);
      store.db.execute("UPDATE capture SET state = 'recording', path = ? WHERE id = ?", [path, id]);
      store.changed();
      if (await rec.start(path)) {
        _jobs[id] = _Job(id, path, captureClosesAt(c, store.capturePads), rec);
        vlog.info('recording', 'Started a scheduled recording');
        return;
      }
      vlog.info('recording', 'A scheduled recording could not start');
    } catch (_) {
      // Falls through: a recording that could not start is a failed recording.
    }
    await rec.stop().catchError((Object _) {});
    store.endCapture(id, state: 'failed');
  }

  /// A partial file is kept and counts as done: part of a programme beats none.
  Future<void> _finish(_Job j) async {
    _jobs.remove(j.id);
    var ok = false;
    try {
      await j.rec.stop();
      ok = await j.rec.hasData(j.path);
    } catch (_) {
      // Leaves ok false.
    }
    store.endCapture(j.id, state: ok ? 'done' : 'failed');
  }
}

CaptureScheduler? _scheduler;

/// The app's own scheduler, while it has one.
CaptureScheduler? get captureScheduler => _scheduler;

/// Safe to call more than once. The scheduler lives as long as the app.
Future<void> stopCaptureScheduler() async {
  await _scheduler?.stop();
  _scheduler = null;
}

/// [onNext] hears when the next recording starts, so the system can start
/// Vesper for it while it is closed.
void ensureCaptureScheduler(Store store, {void Function(int? opensAt)? onNext}) {
  if (_scheduler?.store == store) return;
  _scheduler?.stop();
  _scheduler = CaptureScheduler(store, onNext: onNext)..start();
}
