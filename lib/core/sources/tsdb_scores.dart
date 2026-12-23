import 'dart:convert';

import 'package:http/http.dart' as http;

/// TheSportsDB, free, for the few competitions ESPN does not carry (the owner,
/// 2026-12-23: the Saudi Super Cup). A league's path is `tsdb/<its id>`. Its
/// day is read and given back in the shape of ESPN's scoreboard, so the rest
/// of Lumen reads it as any other league. The free key is TheSportsDB's public
/// one; nothing about the person is sent.
const tsdbPrefix = 'tsdb/';

bool isTsdb(String path) => path.startsWith(tsdbPrefix);

/// One day (`yyyymmdd`) of a TheSportsDB league, as an ESPN-shaped reply.
Future<http.Response> tsdbScoreboard(String path, String day, {http.Client? client}) async {
  final id = path.substring(tsdbPrefix.length);
  final d = day.length == 8 ? '${day.substring(0, 4)}-${day.substring(4, 6)}-${day.substring(6)}' : day;
  final u = Uri.parse('https://www.thesportsdb.com/api/v1/json/123/eventsday.php?d=$d&l=$id');
  final res = await (client?.get(u) ?? http.get(u)).timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) return res;
  return http.Response(jsonEncode(tsdbAsEspn(res.body)), 200, headers: const {'content-type': 'application/json'});
}

/// TheSportsDB's `events` as ESPN's `events`: the two sides, their scores and
/// badges, and the state (before, on, over, off).
Map<String, Object?> tsdbAsEspn(String body) {
  final j = jsonDecode(body);
  final list = j is Map && j['events'] is List ? (j['events'] as List).whereType<Map>() : const <Map>[];
  return {'events': [for (final e in list) ?_event(e)]};
}

Map<String, Object?>? _event(Map e) {
  final home = '${e['strHomeTeam'] ?? ''}', away = '${e['strAwayTeam'] ?? ''}';
  final ts = '${e['strTimestamp'] ?? ''}';
  if (home.isEmpty || away.isEmpty || ts.isEmpty) return null;
  final date = ts.endsWith('Z') || ts.contains('+') ? ts : '${ts}Z';
  final st = '${e['strStatus'] ?? ''}'.trim();
  final up = st.toUpperCase();
  final hs = '${e['intHomeScore'] ?? ''}', as = '${e['intAwayScore'] ?? ''}';
  final off = RegExp('POSTPONED|CANCEL|ABANDON').hasMatch(up);
  final over = const {'FT', 'AET', 'PEN', 'AP', 'MATCH FINISHED', 'FINISHED'}.contains(up);
  final before = !off && !over && (up.isEmpty || up == 'NS' || up == 'NOT STARTED' || up == 'TBD');
  final state = off ? 'post' : over ? 'post' : before ? 'pre' : 'in';
  final minute = '${e['strProgress'] ?? ''}'.trim();
  final detail = off ? 'Postponed' : over ? (up == 'PEN' || up == 'AP' ? 'FT (Pens)' : up == 'AET' ? 'AET' : 'FT') : before ? '' : (int.tryParse(minute) != null ? "$minute'" : st);
  final h = int.tryParse(hs), a = int.tryParse(as);
  Map<String, Object?> side(String where, int order, String name, String score, String? badge, bool won) => {
        'homeAway': where,
        'order': order,
        if (!before && score.isNotEmpty) 'score': score,
        'winner': won,
        'team': {'displayName': name, 'logo': badge},
      };
  final c = {
    'id': '${e['idEvent']}',
    'date': date,
    'status': {
      'type': {'state': state, 'name': off ? 'STATUS_POSTPONED' : '', 'shortDetail': detail},
    },
    'competitors': [
      side('home', 1, home, hs, e['strHomeTeamBadge'] as String?, over && h != null && a != null && h > a),
      side('away', 2, away, as, e['strAwayTeamBadge'] as String?, over && h != null && a != null && a > h),
    ],
  };
  return {'id': '${e['idEvent']}', 'name': '${e['strEvent'] ?? '$home vs $away'}', 'date': date, 'competitions': [c]};
}
