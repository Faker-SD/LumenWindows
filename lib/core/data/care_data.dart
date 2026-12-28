import '../play_log.dart';
import '../store.dart';
import '../sync/vesper_account.dart';
import '../updates.dart';
import 'auto_report_data.dart';

/// How things played on this PC, kept as [PlayLog] writes it.
const playLogPref = 'plays.log';

/// As Vesper starts: how things play is kept in [s], and new versions are looked for, before everyone gets them where
/// that is on.
void startCare(Store s) {
  PlayLog.i
    ..read = (() => s.closed ? '' : s.pref(playLogPref) ?? '')
    ..write = ((t) => s.closed ? null : s.setPref(playLogPref, t));
  updateEarly = s.updatesEarly;
  startAutoReport(s);
  watchForUpdates(() => s.pref(updateCheckPref) != '0');
}
