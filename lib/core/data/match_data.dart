import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;

import '../brain/match_model.dart';
import '../brain/match_parse.dart';
import '../brain/teams.dart';
import '../db.dart';
import '../log.dart';
import '../store.dart';
import 'sports_data.dart';

// Sports whose detail is in the league scoreboard: they have no `summary`.
const _boardSports = {'Golf', 'Racing', 'Fighting'};
const _feed = 'https://site.api.espn.com/apis/site/v2/sports';

// How long one reply stays good. Tier 2: easy to change.
const _liveKeepS = 30;
const _soonKeepS = 600;
const _doneKeepS = 3600;
const _ranksKeepS = 6 * 3600;
const _keepGames = 24;
const _parseAwayAt = 30000;
// Each of the two addresses gets this long before the next is tried.
const _timeout = Duration(seconds: 12);

/// The same request on ESPN's web address, which carries the same public reply.
Uri _webCopy(Uri u) => u.replace(host: 'site.web.api.espn.com', queryParameters: {...u.queryParameters, 'region': 'us', 'lang': 'en'});
const _mates = 16;

class MatchAsk {
  const MatchAsk(this.url, this.sport, this.id);
  final Uri url;
  final String sport;

  /// The feed's id for this game.
  final String id;
}

String _day(DateTime d) => '${d.year}${'${d.month}'.padLeft(2, '0')}${'${d.day}'.padLeft(2, '0')}';

/// What to ask the feed about a game, or null when it has no detail to give.
/// The scoreboard's day isn't always the viewer's, so bouts and sessions are
/// looked up across the days around their start.
MatchAsk? matchAsk(Row0 g) {
  final name = g['league'] as String?;
  final full = '${g['id']}';
  final league = leagueList.where((l) => l.name == name).firstOrNull;
  if (league == null || !full.startsWith('$name:')) return null;
  final id = full.substring(name!.length + 1);
  if (league.sport == 'Tennis') return isDoubles(g) ? null : MatchAsk(Uri.parse('$_feed/${league.path}/rankings'), 'Tennis', id);
  if (_boardSports.contains(league.sport)) {
    final at = DateTime.fromMillisecondsSinceEpoch(((g['start_at'] as int?) ?? 0) * 1000, isUtc: true);
    final from = _day(at.subtract(const Duration(days: 1)));
    final to = _day(at.add(const Duration(days: 1)));
    return MatchAsk(Uri.parse('$_feed/${league.path}/scoreboard?dates=$from-$to&limit=300'), league.sport, id);
  }
  return MatchAsk(Uri.parse('$_feed/${league.path}/summary?event=$id'), league.sport, id);
}

int matchKeepS(String? state, String sport) => sport == 'Tennis'
    ? _ranksKeepS
    : switch (state) {
        'in' => _liveKeepS,
        'post' => _doneKeepS,
        _ => _soonKeepS,
      };

// A plain function, so the isolate below takes only these strings and bytes.
// Each way a game's detail can fail is logged in plain words, never with the
// address or the reply, so a page that stays empty can be explained.
Future<MatchData?> _fetch(MatchAsk ask) async {
  final sport = ask.sport;
  final id = ask.id;
  // Asked apart from this function, whose own variables go to the isolate below and must stay sendable.
  final res = await _ask(ask);
  if (res == null) return null;
  final bytes = res.bodyBytes;
  // A game's reply can reach a megabyte, which would drop frames if read here.
  final got = bytes.length < _parseAwayAt
      ? readMatch(sport, utf8.decode(bytes, allowMalformed: true), id)
      : await Isolate.run(() => readMatch(sport, utf8.decode(bytes, allowMalformed: true), id));
  if (got == null) {
    vlog.info('match', '$sport game $id: a reply of ${bytes.length} bytes could not be read');
  } else if (got.stats.isEmpty && got.lineups.isEmpty && got.moments.isEmpty) {
    vlog.info('match', '$sport game $id: a reply of ${bytes.length} bytes held no stats, lineups or timeline');
  }
  return got;
}

/// The reply for a game, from whichever of ESPN's two addresses answers first.
Future<http.Response?> _ask(MatchAsk ask) {
  final sport = ask.sport;
  final id = ask.id;
  // ESPN's site serves the same reply from a second address. For soccer the first one stalls (seen on
  // Champions League games, November 2026), so the second is asked when the first is slow (4 s for soccer,
  // 3 s for others) or fails, rather than after 12 s (the owner, 2026-12-06: it loaded "lentísimo").
  final web = _webCopy(ask.url);
  final order = sport == 'Soccer' ? [web, ask.url] : [ask.url, web];
  Future<http.Response?> one(Uri url) async {
    final which = url == web ? "ESPN's web address" : 'the score feed';
    try {
      final got = await http.get(url).timeout(_timeout);
      if (got.statusCode == 200) return got;
      vlog.info('match', '$sport game $id: $which answered ${got.statusCode}');
    } on TimeoutException {
      vlog.info('match', '$sport game $id: $which took longer than ${_timeout.inSeconds} s');
    } catch (_) {
      vlog.info('match', '$sport game $id: $which could not be reached');
    }
    return null;
  }

  final first = Completer<http.Response?>();
  var going = 0;
  var both = false;
  void take(http.Response? r) {
    going--;
    if (first.isCompleted) return;
    if (r != null || (going == 0 && both)) first.complete(r);
  }

  void start(Uri url) {
    going++;
    unawaited(one(url).then(take));
  }

  Timer? wait;
  void other() {
    wait?.cancel();
    if (both || first.isCompleted) return;
    both = true;
    start(order[1]);
  }

  going++;
  unawaited(
    one(order[0]).then((r) {
      if (r == null && !both) {
        going--;
        other();
        return;
      }
      wait?.cancel();
      take(r);
    }),
  );
  // the other address only when the first is slow or fails, so ESPN is asked once as a rule (it refused
  // too many asks, the owner's log, 2026-12-06)
  wait = Timer(Duration(seconds: sport == 'Soccer' ? 4 : 3), other);
  return first.future;
}

class _Kept {
  _Kept(this.data, this.at, this.keepS);
  final MatchData? data;
  final int at;
  final int keepS;
}

class _Cache {
  final kept = <String, _Kept>{};
  final aged = <String, HeldBack<MatchData>>{};
  final going = <String, Future<MatchData?>>{};
}

final _caches = Expando<_Cache>();

/// One row in a fight card or a tennis round. Built only here, so a result of
/// another match can't reach the screen while scores are hidden.
class CardRow {
  const CardRow({required this.id, required this.away, required this.home, required this.here, this.note, this.status, this.sets, this.winner, this.startAt});
  final String id;
  final String away;
  final String home;

  /// The match this page is about.
  final bool here;
  final String? note;
  final String? status;
  final String? sets;
  final String? winner;

  /// Set until it begins.
  final int? startAt;
}

/// [hide] is the user's setting, not this page's reveal: showing one match's
/// score says nothing about wanting the others.
List<CardRow> cardRows(List<Row0> rows, {required String here, required bool hide, bool fights = false}) => [
  for (final g in rows)
    CardRow(
      id: '${g['id']}',
      away: '${g['away'] ?? 'TBD'}',
      home: '${g['home'] ?? 'TBD'}',
      here: g['id'] == here,
      note: fights ? g['round'] as String? : null,
      startAt: g['state'] == 'pre' ? g['start_at'] as int? : null,
      status: switch (g['state']) {
        'in' => hide ? 'Live' : '${g['clock'] ?? 'Live'}',
        'post' => hide ? 'Finished' : '${g['clock'] ?? 'Final'}',
        _ => null,
      },
      sets: hide || g['state'] == 'pre' ? null : _nonEmpty(setLine(g)),
      winner: hide ? null : g['winner'] as String?,
    ),
];

String? _nonEmpty(String s) => s.isEmpty ? null : s;

extension MatchStore on Store {
  _Cache get _cache => _caches[this] ??= _Cache();

  /// What is known already, for an instant first paint.
  MatchData? matchKnown(Row0 g) => _cache.kept[_key(g)]?.data;

  /// Stores data for a game, as a fetch does. Screens never call this.
  void keepMatch(String id, MatchData data, {int keepS = _doneKeepS}) {
    _keep(id, _Kept(data, nowS(), keepS));
  }

  void _keep(String id, _Kept k) {
    final kept = _cache.kept
      ..remove(id)
      ..[id] = k;
    if (kept.length > _keepGames) kept.remove(kept.keys.first);
  }

  // Rankings are one list for the whole tour, so its games share one entry.
  String _key(Row0 g) => matchAsk(g)?.sport == 'Tennis' ? 'ranks:${g['league']}' : '${g['id']}';

  /// The match centre's data for a game, from the feed at most once per
  /// [matchKeepS]. Only an open game page asks. A failure keeps what was known.
  Future<MatchData?> matchFor(Row0 g) async {
    final ask = matchAsk(g);
    if (ask == null || pref('sports_enabled') == '0') return null;
    final key = _key(g);
    final have = _cache.kept[key];
    if (have != null && nowS() - have.at < have.keepS) return have.data;
    return _cache.going[key] ??= () async {
      try {
        final got = await _fetch(ask).catchError((Object _) => null);
        final data = _delayed(key, got, g['state'] as String?) ?? have?.data;
        _keep(key, _Kept(data, nowS(), matchKeepS(data?.state ?? g['state'] as String?, ask.sport)));
        return data;
      } finally {
        _cache.going.remove(key);
      }
    }();
  }

  /// With Delay scores on, a live game's detail waits as long as its score, so
  /// a goal in the timeline can't arrive ahead of the score on the board.
  MatchData? _delayed(String key, MatchData? got, String? state) {
    final delay = scoreDelayS;
    if (delay <= 0 || state != 'in') return got;
    final held = _cache.aged[key] ??= HeldBack<MatchData>();
    if (got != null) held.add(nowS(), got);
    return held.release(nowS(), delay).lastOrNull;
  }

  void clearMatchCache() {
    _cache.kept.clear();
    _cache.aged.clear();
  }

  /// The other bouts on a card, main event first, or the other matches in a
  /// tennis round. Read from `game`, so these cost no request.
  List<Row0> matesOf(Row0 g) {
    if (g['kind'] != 'duel' || g['event'] == null) return const [];
    if (g['sport'] == 'Fighting') {
      return sql('SELECT * FROM game WHERE league = ? AND event = ? ORDER BY start_at DESC, id DESC LIMIT ?', [g['league'], g['event'], _mates]);
    }
    return sql(
      "SELECT * FROM game WHERE league = ? AND event = ? AND round IS ? AND draw IS ? ORDER BY CASE state WHEN 'in' THEN 0 WHEN 'pre' THEN 1 ELSE 2 END, start_at LIMIT ?",
      [g['league'], g['event'], g['round'], g['draw'], _mates],
    );
  }
}
