import 'dart:isolate';

import '../brain/scoreboard.dart';
import '../brain/teams.dart';
import '../db.dart';
import '../sources/espn_scores.dart';
import '../store.dart';
import 'sports_data.dart';

/// The games on now in the leagues the board leaves out (the owner, 2026-12-08: Multi's Add a game should list
/// every game on, with its crests, followed league or not). Read for that list and not kept, so the board stays
/// as he chose it; eight leagues at a time, none waited on past 10 seconds.
extension LiveEverywhere on Store {
  /// [onSome] hears the games found so far as each league answers; a second ask within a minute reuses the last (the
  /// owner, 2026-12-21: Finding the games in every league took long).
  Future<List<Row0>> liveElsewhere({void Function(List<Row0> sofar)? onSome}) async {
    final last = _lastElsewhere;
    if (last != null && DateTime.now().difference(last.at) < const Duration(minutes: 1)) return last.rows;
    final wanted = {for (final l in wantedLeagues(leagueList)) l.name};
    final queue = [for (final l in leagueList) if (!wanted.contains(l.name)) l];
    final d = DateTime.now();
    final day = '${d.year}${'${d.month}'.padLeft(2, '0')}${'${d.day}'.padLeft(2, '0')}';
    final out = <Row0>[];
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final l = queue.removeLast();
        try {
          final res = await espnScoreboard(l.path, l.sport, day).timeout(const Duration(seconds: 10));
          if (res.statusCode != 200) continue;
          final body = res.body, now = nowS();
          final rows = body.length < 30000 ? parseScoreboard(l, body, now) : await Isolate.run(() => parseScoreboard(l, body, now));
          final on = rows.where((r) => r['state'] == 'in').toList();
          if (on.isNotEmpty) {
            out.addAll(on);
            onSome?.call(List.of(out));
          }
        } on Object {
          // that league left out this time
        }
      }
    }

    await Future.wait([for (var n = 0; n < 12; n++) worker()]);
    _lastElsewhere = (at: DateTime.now(), rows: out);
    return out;
  }
}

({DateTime at, List<Row0> rows})? _lastElsewhere;
