import 'dart:async';

import 'package:sqlite3/sqlite3.dart';

import '../store.dart';

/// Small writes Lumen makes by itself (the last page, settings, remembered ids, scores). They never wait for
/// another writer: while a channel list is being filed the database is that import's for many seconds, and a
/// write on the screens' own connection would hold the whole window still until it ended (the owner,
/// 2027-01-01: Movies black and frozen while Live TV loaded). One that can't land now is kept here, in order,
/// and lands as soon as the database is free. See ADR 0023.
class LaterWrites {
  LaterWrites(this._db);
  final Database _db;
  final _waiting = <(String?, void Function(Database), void Function()?)>[];
  final _prefs = <String, String>{};
  Timer? _again;

  /// How often what waits is tried again.
  static const every = Duration(milliseconds: 400);

  /// How many writes wait now.
  int get waiting => _waiting.length;

  /// A setting still waiting to land, so it reads back as set at once.
  String? pref(String name) => _prefs[name];

  /// Runs [work] now, or once the database is free. A later one with the same [key] takes an earlier one's place.
  /// [after] runs once it landed, with the database free again.
  void put(void Function(Database db) work, {String? key, void Function()? after}) {
    if (key != null) _waiting.removeWhere((w) => w.$1 == key);
    // inside a transaction of ours, it belongs to that
    if (!_db.autocommit) {
      work(_db);
      return after?.call();
    }
    if (_waiting.isEmpty && _try(work)) return after?.call();
    _waiting.add((key, work, after));
    _again ??= Timer.periodic(every, (_) => _flush());
  }

  void putPref(String name, String value) {
    _prefs[name] = value;
    put((db) {
      _prefs.remove(name);
      db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [name, value]);
    }, key: 'pref $name');
  }

  /// Forgets a setting's waiting write, for one that is being taken away.
  void dropPref(String name) {
    _prefs.remove(name);
    _waiting.removeWhere((w) => w.$1 == 'pref $name');
  }

  /// Whether another connection is writing now.
  bool get busy => !_try((_) {});

  // False when another connection is writing; then nothing was done.
  bool _try(void Function(Database db) work) {
    if (!_db.autocommit) {
      work(_db);
      return true;
    }
    _db.execute('PRAGMA busy_timeout = 0');
    try {
      _db.execute('BEGIN IMMEDIATE');
    } on SqliteException catch (e) {
      if (e.resultCode == 5) return false;
      rethrow;
    } finally {
      _db.execute('PRAGMA busy_timeout = 8000');
    }
    try {
      work(_db);
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    return true;
  }

  void _flush() {
    while (_waiting.isNotEmpty) {
      final w = _waiting.first;
      var done = true;
      try {
        done = _try(w.$2);
        if (done) w.$3?.call();
      } catch (_) {
        // one that can't be written is let go, so those after it land
      }
      if (!done) return;
      _waiting.remove(w);
    }
    _again?.cancel();
    _again = null;
  }

  /// Lumen is closing: what waits gets one last chance, waiting a moment for it.
  void close() {
    _again?.cancel();
    final end = DateTime.now().add(const Duration(seconds: 2));
    _flush();
    _again?.cancel();
    if (_waiting.isEmpty) return;
    for (final w in _waiting) {
      final left = end.difference(DateTime.now()).inMilliseconds;
      if (left <= 0) break;
      try {
        _db.execute('PRAGMA busy_timeout = $left');
        w.$2(_db);
      } catch (_) {
        // still held: a small thing lost, not a window that won't close
      }
    }
    _waiting.clear();
  }
}

final _of = Expando<LaterWrites>();

extension LaterData on Store {
  LaterWrites get later => _of[db] ??= LaterWrites(db);
}
