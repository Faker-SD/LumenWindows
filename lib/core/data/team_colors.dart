import 'dart:convert';

import 'package:http/http.dart' as http;

import '../brain/teams.dart';

const _feed = 'https://site.api.espn.com/apis/site/v2/sports';
final _kept = <String, Map<String, String>>{};
final _asking = <String, Future<Map<String, String>>>{};

/// Every team's colour in a competition, by its name and by its short name ("FFFFFF"), from the score feed's
/// list of teams (the board's table showed some teams grey: the owner, 2026-12-05). Asked once a run.
Future<Map<String, String>> teamColors(String league) {
  final hit = _kept[league];
  if (hit != null) return Future.value(hit);
  return _asking[league] ??= _read(league);
}

Future<Map<String, String>> _read(String league) async {
  final l = leagueList.where((x) => x.name == league).firstOrNull;
  final out = <String, String>{};
  // TheSportsDB's competitions have no ESPN team list
  if (l != null && !l.path.startsWith('tsdb/')) {
    try {
      final r = await http.get(Uri.parse('$_feed/${l.path}/teams?limit=200')).timeout(const Duration(seconds: 12));
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body);
        for (final s in ((j['sports'] as List?) ?? const [])) {
          for (final lg in (((s as Map)['leagues'] as List?) ?? const [])) {
            for (final t in (((lg as Map)['teams'] as List?) ?? const [])) {
              final team = (t as Map)['team'] as Map? ?? const {};
              final c = '${team['color'] ?? ''}';
              if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(c)) continue;
              for (final k in ['displayName', 'shortDisplayName', 'name', 'location']) {
                final n = '${team[k] ?? ''}';
                if (n.isNotEmpty) out.putIfAbsent(n, () => c);
              }
            }
          }
        }
      }
    } catch (_) {}
  }
  _kept[league] = out;
  _asking.remove(league);
  return out;
}
