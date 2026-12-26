import 'dart:async';

/// A film playing in Movies' player: the account's sync every two minutes waits till it ends, since its reads
/// and writes made the picture stop a moment each time (the owner, 2026-12-23: every two minutes or so).
bool filmPlaying = false;

/// Where a film or an episode stopped was kept here and the account hasn't had it yet.
bool placeUnsent = false;

/// When this PC syncs with the account. What was just watched goes at once, and before Lumen closes: watched for
/// a moment and Lumen closed, it stayed on this PC alone, and Continue watching on the TV and the phone never had it
/// (the owner, 2026-12-25). Other changes go together, 45 seconds after the first.
class SyncClock {
  SyncClock(this.sync, {required this.running});

  /// Syncs now, or joins the sync going on.
  final Future<void> Function() sync;

  /// The sync going on, if any.
  final Future<void>? Function() running;

  Timer? _soon, _first, _watched, _every;

  void start() {
    _every = Timer.periodic(const Duration(minutes: 2), (_) => _quietly()); // as the phone
    _first = Timer(const Duration(seconds: 6), _quietly);
  }

  void stop() {
    for (final t in [_soon, _first, _watched, _every]) {
      t?.cancel();
    }
  }

  // Not over a film: [watched] sends it all once it ends.
  void _quietly() => filmPlaying ? null : unawaited(sync());

  /// Something changed here. Counted from the first change: put off by each new one, it never came, since Lumen
  /// tells its screens of something every few seconds.
  void moved() {
    if ((_first?.isActive ?? false) || (_soon?.isActive ?? false)) return;
    _soon = Timer(const Duration(seconds: 45), _quietly);
  }

  /// A film or an episode was left.
  void watched() {
    _watched?.cancel();
    _watched = Timer(const Duration(seconds: 2), () => filmPlaying ? null : unawaited(_afresh()));
  }

  /// Lumen closes: what was watched and not sent goes first, within [most].
  Future<void> closing({Duration most = const Duration(seconds: 8)}) async {
    if (placeUnsent) await _afresh().timeout(most, onTimeout: () {});
  }

  // One already going may have read this PC's places before the last was kept.
  Future<void> _afresh() async {
    await running();
    await sync();
  }
}
