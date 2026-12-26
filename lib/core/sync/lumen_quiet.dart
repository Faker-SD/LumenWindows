part of 'lumen_sync.dart';

/// A sync with nothing to do, done: neither the account nor this PC changed since the last one. It used to read every
/// add-on's link from Windows' keystore, put every part together again and draw every screen again, every two minutes.
extension LumenQuiet on LumenSync {
  /// Every write this run has made to the database.
  int _changes() => s.sql('SELECT total_changes() AS n').first['n'] as int;

  // A whole one now and then all the same: the keys live outside the database, and the other devices show when this
  // PC was last here.
  static const _restsMost = 5;

  bool _quiet(bool unsent) {
    if (_parts.moved || unsent || placeUnsent || _changesThen < 0 || _changesThen != _changes() || _rests >= _restsMost) return false;
    _rests++;
    return true;
  }

  // [then] is counted after its own writes, so they aren't something new to send.
  void _settled(int then) {
    _changesThen = then;
    _rests = 0;
  }
}
