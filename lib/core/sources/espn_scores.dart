import 'dart:async';

import 'package:http/http.dart' as http;

import 'tsdb_scores.dart';

// Each address gets this long before the other is tried.
const _wait = Duration(seconds: 8);

// When ESPN stops answering (it can stop answering a connection that asked
// too much), this many failures in a row rest the scores for a while, so
// requests do not pile up behind each other and the refresh key answers fast.
const _failsBeforeRest = 6;
const _rest = Duration(minutes: 1);
var _failsInRow = 0;
DateTime? _restUntil;

/// Whether ESPN has not been answering, so scores are resting for a minute.
bool get espnResting => _restUntil != null && DateTime.now().isBefore(_restUntil!);

/// One day of a league's scoreboard from ESPN's public feed. ESPN serves the
/// same reply from its web address too. For soccer the feed's own address
/// can stall or answer late, as its game pages did (November 2026), so soccer
/// asks the web address first; every sport tries the other address when the
/// first fails or is slow. Gives back a refusal (a 403, say) when both
/// refuse, and throws when neither answers. [client]: one for a whole reading.
Future<http.Response> espnScoreboard(String path, String sport, String day, {http.Client? client}) async {
  // a competition ESPN does not carry comes from TheSportsDB, in ESPN's shape (the owner, 2026-12-23)
  if (isTsdb(path)) return tsdbScoreboard(path, day);
  // A new word every 20 seconds, so a cache between Vesper and ESPN (a VPN's,
  // or the site's own) cannot hand back a reply that is minutes old.
  final fresh = DateTime.now().millisecondsSinceEpoch ~/ 20000;
  final feed = Uri.parse('https://site.api.espn.com/apis/site/v2/sports/$path/scoreboard?dates=$day&limit=300&_=$fresh');
  final web = feed.replace(host: 'site.web.api.espn.com', queryParameters: {...feed.queryParameters, 'region': 'us', 'lang': 'en'});
  if (espnResting) throw TimeoutException('ESPN is not answering; trying again in a minute');
  final order = sport == 'Soccer' ? [web, feed] : [feed, web];
  http.Response? refused;
  Object? failed;
  for (final u in order) {
    try {
      final res = await (client?.get(u) ?? http.get(u)).timeout(_wait);
      if (res.statusCode == 200) {
        _failsInRow = 0;
        _restUntil = null;
        return res;
      }
      refused = res;
    } catch (e) {
      failed = e;
    }
  }
  if (++_failsInRow >= _failsBeforeRest) _restUntil = DateTime.now().add(_rest);
  // A refusal says more than a timeout, so it is what comes back.
  if (refused != null) return refused;
  throw failed ?? TimeoutException('ESPN did not answer');
}
