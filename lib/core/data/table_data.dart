import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../brain/league_table.dart';
import '../brain/teams.dart';
import '../db.dart';
import '../log.dart';

// A competition's full table, from ESPN's standings and its scoreboard over
// the season for each team's form and next game. Both are the same public
// feed the scores come from.
//
// To be quick: the last table is kept on disk and shown at once, then brought
// up to date; a finished day's games never change, so each is asked for once
// and kept; and many days are asked at the same time.
const _standings = 'https://site.api.espn.com/apis/v2/sports';
const _feed = 'https://site.api.espn.com/apis/site/v2/sports';
// A table changes when a game ends; asked again at most every half hour, so ESPN isn't asked too much
// (the owner's log, 2026-12-06: ESPN answered 403 and timed out after the board asked for every league).
const _keepS = 1800;
const _timeout = Duration(seconds: 12);

// The season's games are read a day to a request, on the days its calendar
// lists: ESPN refuses a range of days for soccer (400, seen November 2026).
// Enough days back for five results each, a few ahead for the next game,
// a handful at a time.
const _daysBack = 30;
const _daysAhead = 8;
// Gently, so a table never crowds out the score feed the same site serves.
const _atOnce = 6;

// Without a calendar: enough days back for a cup's four or five matchdays.
const _plainDaysBack = 63;
const _plainDaysAhead = 24;

final _kept = <String, (int, List<TableGroup>?)>{};
final _going = <String, Stream<List<TableGroup>?>>{};

String _day(DateTime d) => '${d.year}${'${d.month}'.padLeft(2, '0')}${'${d.day}'.padLeft(2, '0')}';

// ESPN serves the same reply from its web address, which answers soccer
// standings better, so that is asked first and the feed after it. A day's
// games go to the feed first: its reply carries the season's calendar, and
// the web address's may not (seen November 2026).
Future<String?> _get(Uri u, String what, {bool webFirst = true, bool both = false}) async {
  final web = u.replace(host: 'site.web.api.espn.com', queryParameters: {...u.queryParameters, 'region': 'us', 'lang': 'en'});
  Future<String?> one(Uri url) async {
    try {
      final got = await http.get(url).timeout(_timeout);
      if (got.statusCode == 200) return utf8.decode(got.bodyBytes, allowMalformed: true);
      vlog.info('table', '$what answered ${got.statusCode}');
    } on TimeoutException {
      vlog.info('table', '$what took longer than ${_timeout.inSeconds} s');
    } catch (_) {
      vlog.info('table', '$what could not be reached');
    }
    return null;
  }

  // both addresses at once, the first answer taken: one of them stalls at times (the owner, 2026-12-06)
  if (both) {
    final first = Completer<String?>();
    var left = 2;
    for (final url in [web, u]) {
      unawaited(
        one(url).then((r) {
          left--;
          if (!first.isCompleted && (r != null || left == 0)) first.complete(r);
        }),
      );
    }
    return first.future;
  }
  for (final url in webFirst ? [web, u] : [u, web]) {
    final got = await one(url);
    if (got != null) return got;
  }
  return null;
}

/// The table of the competition named [league]: the one kept from last time
/// first, when there is one, then the fresh one. A null is ESPN having none
/// or not being reached. [folder] is where tables are kept between visits.
/// A competition's standings only, for the records under a team's name on the board: the table kept on this
/// device when there is one, otherwise one ask for the standings, never the season's games. Kept like the table.
final _records = <String, (int, List<TableGroup>?)>{};
final _recordsGoing = <String, Future<List<TableGroup>?>>{};

Future<List<TableGroup>?> leagueStandings(String league, String folder) {
  final kept = _kept[league] ?? _records[league];
  if (kept != null && nowS() - kept.$1 < _keepS) return Future.value(kept.$2);
  return _recordsGoing[league] ??= () async {
    try {
      final l = leagueList.where((x) => x.name == league).firstOrNull;
      // no table for a competition ESPN does not carry (TheSportsDB's)
      if (l == null || l.path.startsWith('tsdb/')) return null;
      final saved = await _Saved.open(folder, l.path);
      var standings = saved.standings;
      final fresh = await saved.file.exists() && DateTime.now().difference(await saved.file.lastModified()).inSeconds < _keepS;
      if (standings == null || !fresh) {
        final got = await _get(Uri.parse('$_standings/${l.path}/standings'), '$league standings');
        if (got != null) standings = got;
      }
      if (standings == null) return null;
      final read = await _read(standings, saved.games);
      _records[league] = (nowS(), read);
      return read;
    } catch (_) {
      return null;
    } finally {
      _recordsGoing.remove(league);
    }
  }();
}

Stream<List<TableGroup>?> leagueTable(String league, String folder) {
  final kept = _kept[league];
  if (kept != null && nowS() - kept.$1 < _keepS) return Stream.value(kept.$2);
  return _going[league] ??= _load(league, folder).asBroadcastStream();
}

/// Starts fetching a competition's table, so it is ready when its tab opens.
void warmLeagueTable(String league, String folder) => unawaited(leagueTable(league, folder).drain<void>());

// The kept table and days of one competition, in one small file.
class _Saved {
  _Saved(this.file, this.standings, this.days);
  final File file;
  String? standings;
  final Map<String, List<DayGame>> days;

  static Future<_Saved> open(String folder, String path) async {
    final file = File(p.join(folder, 'tables', '${path.replaceAll('/', '_')}.json'));
    try {
      final j = jsonDecode(await file.readAsString());
      final days = <String, List<DayGame>>{
        for (final MapEntry(:key, :value) in (j['days'] as Map? ?? const {}).entries) '$key': [for (final g in value as List? ?? const []) ?DayGame.fromJson(g)],
      };
      return _Saved(file, j['standings'] as String?, days);
    } catch (_) {
      return _Saved(file, null, {});
    }
  }

  List<DayGame> get games => [for (final d in days.values) ...d];

  Future<void> write(String today) async {
    // Only finished days are kept; today and ahead are asked for each time.
    final done = {for (final MapEntry(:key, :value) in days.entries) if (key.compareTo(today) < 0) key: [for (final g in value) g.toJson()]};
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({'standings': standings, 'days': done}));
    } on FileSystemException {
      // Keeping it is only to be quicker next time.
    }
  }
}

Stream<List<TableGroup>?> _load(String league, String folder) async* {
  try {
    final l = leagueList.where((x) => x.name == league).firstOrNull;
    if (l == null || l.path.startsWith('tsdb/')) {
      yield null;
      return;
    }
    final saved = await _Saved.open(folder, l.path);
    final old = saved.standings;
    if (old != null) {
      final games = saved.games;
      yield await _read(old, games);
    }
    final now = DateTime.now().toUtc();
    final today = _day(now);
    // The table shows as soon as the standings come, with the games already kept; the season's days
    // (dozens of asks the first time) fill its form and next games after (the owner, 2026-12-06: slow).
    final season = _season(l.path, league, today, saved);
    final table = await _get(Uri.parse('$_standings/${l.path}/standings'), '$league standings');
    if (table != null) {
      saved.standings = table;
      try {
        final first = await _read(table, saved.games);
        if (first != null) {
          _kept[league] = (nowS(), first);
          yield first;
        }
      } catch (_) {
        // read again below, with the season
      }
    }
    final fresh = await season;
    saved.days.addAll(fresh);
    final standings = saved.standings;
    List<TableGroup>? got;
    if (standings != null) {
      final games = saved.games;
      try {
        got = await _read(standings, games);
      } catch (e) {
        vlog.info('table', '$league: the reply could not be read (${e.runtimeType})');
      }
    }
    if (table != null && got == null) vlog.info('table', '$league: a standings reply of ${table.length} characters held no table');
    if (got != null) vlog.info('table', '$league: ${got.fold(0, (n, g) => n + g.lines.length)} teams, with ${saved.days.length} days of games, ${fresh.length} asked now');
    _kept[league] = (nowS(), got);
    unawaited(saved.write(today));
    yield got;
  } finally {
    _going.remove(league);
  }
}

// The days of the season around today, each day's games read on their own.
// Days kept from before are not asked again, but today and ahead always are.
Future<Map<String, List<DayGame>>> _season(String path, String league, String today, _Saved saved) async {
  Uri day(String d) => Uri.parse('$_feed/$path/scoreboard?dates=$d&limit=300');
  final first = await _get(day(today), '$league games of today', webFirst: false);
  if (first == null) return const {};
  final raw = <String, String>{today: first};
  var days = seasonDays(first).where((d) => d != today).toList();
  final listed = days.isNotEmpty;
  // With no calendar, every day around today is asked instead.
  if (!listed) {
    final at = DateTime.utc(int.parse(today.substring(0, 4)), int.parse(today.substring(4, 6)), int.parse(today.substring(6)));
    days = [for (var i = -_plainDaysBack; i <= _plainDaysAhead; i++) if (i != 0) _day(at.add(Duration(days: i)))];
  }
  final past = days.where((d) => d.compareTo(today) < 0).toList();
  final ahead = days.where((d) => d.compareTo(today) > 0).take(listed ? _daysAhead : _plainDaysAhead);
  final ask = [...(listed ? past.skip(past.length > _daysBack ? past.length - _daysBack : 0) : past).where((d) => !saved.days.containsKey(d)), ...ahead];
  for (var i = 0; i < ask.length; i += _atOnce) {
    final batch = ask.skip(i).take(_atOnce).toList();
    final got = await [for (final d in batch) _get(day(d), '$league games of $d', webFirst: false)].wait;
    for (final (j, reply) in got.indexed) {
      if (reply != null) raw[batch[j]] = reply;
    }
  }
  return _days(raw);
}

// The reading runs away from the screen's thread: a season of replies is
// megabytes. Plain functions, so each isolate takes only these values.
Future<List<TableGroup>?> _read(String standings, List<DayGame> games) => Isolate.run(() => readLeagueTable(standings, games));

Future<Map<String, List<DayGame>>> _days(Map<String, String> raw) => Isolate.run(() => {for (final MapEntry(:key, :value) in raw.entries) key: dayGames(value)});
