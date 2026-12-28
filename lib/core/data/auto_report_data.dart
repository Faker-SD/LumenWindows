import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import '../auto_report.dart';
import '../log.dart';
import '../play_log.dart';
import '../report_issue.dart';
import '../store.dart';
import '../sync/vesper_account.dart';
import 'settings_data.dart';
import 'upkeep_data.dart';

/// '0' when turned off by hand; only ever looked at on the owner's own account (ADR 0022).
const autoReportPref = 'report.auto';
const _told = 'report.auto_told';

/// [report] (what `Store.problemReport` wrote) in two: its first lines, and its log, the newest line first.
(String, List<String>) reportHalves(String report) {
  final at = report.indexOf('\nRecent log\n');
  if (at < 0) return (report, const []);
  return (report.substring(0, at), report.substring(at + 12).split('\n').where((l) => l.trim().isNotEmpty).toList().reversed.toList());
}

/// Lumen's own errors among the log's [lines], from [from] on, each once.
List<Wrong> errorsSince(List<String> lines, DateTime from) {
  final after = from.toIso8601String(), out = <String, Wrong>{};
  for (final l in lines) {
    final at = l.indexOf(' error: ');
    if (at < 0 || at > 27 || l.compareTo(after) < 0 || outsideError(l)) continue;
    final said = l.substring(at + 8), short = said.length > 90 ? said.substring(0, 90) : said;
    final key = short.replaceAll(RegExp(r'\d+'), '#');
    out[key] ??= (key: key, said: 'error: $short');
  }
  return out.values.toList();
}

AutoReport? _auto;

/// Whatever went wrong until now was sent by hand, or is to be left.
void autoReportUpToNow() => _auto?.upToNow();

/// Problem reports by themselves, from the owner's own account and nobody else's: looked for as Lumen opens and every
/// five minutes, never while something plays.
void startAutoReport(Store s) {
  // an error nobody waited for, which only the console had: its kind and where, never its words (rule 8)
  PlatformDispatcher.instance.onError = (e, stack) {
    final where = '$stack'.split('\n').where((l) => l.contains('package:vesper')).firstOrNull ?? '';
    vlog.now('error', '${e.runtimeType} $where');
    return false;
  };
  final a = _auto = AutoReport(
    read: () => s.closed ? '' : s.pref(_told) ?? '',
    write: (t) => s.closed ? null : s.setPref(_told, t),
    allowed: () async => !s.closed && s.pref(autoReportPref) != '0' && await s.ownersAccount(),
    busy: () => PlayLog.i.busy,
    plays: () => PlayLog.i.all,
    errors: (from) async => errorsSince(await vlog.recent(unsent: true), from),
    send: (title, part) async {
      final at = DateTime.now();
      final (about, log) = reportHalves(await s.problemReport());
      final w = reportWords(version: vesperVersion, said: title, about: about, parts: [part, ...log]);
      final ok = await s.sendReport(w.title, w.body);
      if (ok) vlog.reportSent(at);
      return ok;
    },
  );
  Future<void> look() async {
    try {
      await a.look();
    } on Object {
      // a report of a problem never makes another
    }
  }

  Timer(const Duration(seconds: 90), look);
  Timer.periodic(const Duration(minutes: 5), (_) => look());
}
