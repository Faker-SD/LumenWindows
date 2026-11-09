import 'dart:convert';

import '../addons/watch_playing.dart';
import '../store.dart';
import 'addon_data.dart';

/// Where a profile keeps the intro it learned for show [showId] from its own
/// skips: `{"from": ms, "to": ms}` in `person_pref`. See `addons/skip_learn.dart`.
String learnedIntroPref(String showId) => 'watch.intro.$showId';

/// Intros learned from the person's own skips, one per show, per profile.
extension SkipData on Store {
  SkipSpot? learnedIntro(String showId) {
    try {
      final v = jsonDecode(watchPref(learnedIntroPref(showId)) ?? '');
      if (v case {'from': final int from, 'to': final int to} when to > from && from >= 0) {
        return SkipSpot(SkipKind.intro, Duration(milliseconds: from), Duration(milliseconds: to));
      }
    } catch (_) {}
    return null;
  }

  /// Written without telling the screens: nothing shows it, and the player may
  /// be closing, when listeners must not rebuild.
  void keepLearnedIntro(String showId, SkipSpot s) {
    if (closed) return;
    db.execute('INSERT OR REPLACE INTO me.person_pref (name, value) VALUES (?, ?)', [
      learnedIntroPref(showId),
      jsonEncode({'from': s.start.inMilliseconds, 'to': s.to.inMilliseconds}),
    ]);
  }
}
