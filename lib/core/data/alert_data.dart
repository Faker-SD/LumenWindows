import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../brain/finder.dart';
import '../brain/scores.dart';
import '../db.dart';
import '../kids.dart';
import '../store.dart';
import 'capture_data.dart';
import 'guide_data.dart';
import 'settings_data.dart';
import 'sports_data.dart';
import 'later_data.dart';

const alertsPref = 'sports.alerts';

/// How long before a followed team's game its reminder appears.
const gameRemindLeadS = 15 * 60;

/// How long before a programme its reminder appears.
const programmeRemindLeadS = 5 * 60;

/// A reminder older than this when the app reaches it is dropped without a word.
const missedForS = 30 * 60;

/// Game reminders exist this far ahead, so they can be seen and cancelled.
const _remindAheadS = 24 * 3600;

/// Automatic recording looks at games starting this soon.
const recordAheadS = 45 * 60;

/// With no sure feed this close to the start, the user decides.
const pickWithinS = 15 * 60;

/// Notes on screen at once.
const notesAtOnce = 2;

// Ticks of the Store's 30 second timer. Ten minutes, offset so the first pass
// runs soon after launch without landing on the same tick as anything else.
const _rareEvery = 20;
const _syncAt = 2;
const _recordAt = 3;

const _keptForS = 7 * 86400;

// Kept in the reminder table so a decision survives a restart. Lists never show these.
const _recordKind = 'record';
const _shownKinds = "('programme', 'game')";

// Long enough for overtime, so a close game is not cut off at the end.
const _gameLengthS = {
  'Football': 12600,
  'Basketball': 10800,
  'Baseball': 12600,
  'Hockey': 10800,
  'Soccer': 9000,
  'Tennis': 12600,
  'Racing': 10800,
  'Fighting': 12600,
  'Rugby': 9000,
  'Cricket': 14400,
  'Volleyball': 9000,
  'Lacrosse': 9000,
  'Aussie rules': 10800,
  'Field hockey': 7200,
};
const _gameLengthElseS = 10800;

int gameLengthS(String? sport) => _gameLengthS[sport] ?? _gameLengthElseS;

/// A moment in a game worth telling someone about.
enum GameEvent { started, scored, finished }

class GameChange {
  const GameChange(this.event, this.mark);
  final GameEvent event;

  /// Names this moment of this game, so it is only ever announced once.
  final String mark;
}

/// A small floating note. [itemId] opens a channel on Watch, and without one
/// [gameId] opens the game page. A note with neither has only Dismiss.
class AlertNote {
  AlertNote(this.title, {this.detail, this.startAt, this.gameId, this.itemId, this.alert = false, this.spoils = false, this.pick = false});
  final String title;
  final String? detail;

  /// When the thing a reminder is about begins.
  final int? startAt;
  final String? gameId;
  final String? itemId;

  /// A game alert. It goes stale fast, so a newer one replaces it.
  final bool alert;

  /// Holds a score, so it must not stay up if Hide scores is turned on.
  final bool spoils;

  /// Offers Pick beside Watch, because the brain is not sure of a feed.
  final bool pick;

  final int id = _nextNote++;
  static int _nextNote = 1;
}

/// What the alerts remember while the app is open, and the notes on screen.
class AlertBook extends ChangeNotifier {
  /// Games already read once this session. Until then the stored row may be
  /// hours old, and a change from it would announce something long past.
  final seen = <String>{};

  /// Moments already announced. Replies can arrive out of order.
  final fired = <String>{};

  final shown = <AlertNote>[];
  final _waiting = <AlertNote>[];
  bool scanning = false;

  void raise(AlertNote n) {
    final same = n.alert ? shown.indexWhere((s) => s.alert && s.gameId == n.gameId) : -1;
    if (same >= 0) {
      shown[same] = n;
    } else if (shown.length < notesAtOnce) {
      shown.add(n);
    } else if (!n.alert) {
      _waiting.add(n);
      return;
    } else {
      // Two reminders on screen keep their place: a score is stale once they clear.
      final old = shown.indexWhere((s) => s.alert);
      if (old < 0) return;
      shown
        ..removeAt(old)
        ..add(n);
    }
    notifyListeners();
  }

  void dismiss(int id) {
    shown.removeWhere((n) => n.id == id);
    if (_waiting.isNotEmpty && shown.length < notesAtOnce) shown.add(_waiting.removeAt(0));
    notifyListeners();
  }
}

int? _num(Object? v) => int.tryParse('${v ?? ''}');

// Only whole numbers count. A cricket score moves every ball and would never stop.
(int, int)? _points(Row0 g) {
  final a = _num(g['away_score']);
  final h = _num(g['home_score']);
  return a == null || h == null ? null : (a, h);
}

int _setsPlayed(Row0 g) {
  final line = setLine(g);
  return line.isEmpty ? 0 : line.split(' ').length;
}

/// What happened between two readings of a game, if anything worth a note.
/// A corrected score, a postponement or a game going backward reports nothing.
GameChange? gameChange(Row0 was, Row0 now) {
  final id = now['id'];
  final from = was['state'];
  final to = now['state'];
  if (from == 'in' && to == 'post') return GameChange(GameEvent.finished, '$id|post');
  if (from == 'pre' && to == 'in') return GameChange(GameEvent.started, '$id|in');
  if (from != 'in' || to != 'in') return null;
  if (now['kind'] == 'duel') {
    // A new set rather than every game, which would be a note a minute.
    final sets = _setsPlayed(now);
    return sets > 1 && sets > _setsPlayed(was) ? GameChange(GameEvent.scored, '$id|set$sets') : null;
  }
  final before = _points(was);
  final after = _points(now);
  if (before == null || after == null || after.$1 + after.$2 <= before.$1 + before.$2) return null;
  return GameChange(GameEvent.scored, '$id|${after.$1}-${after.$2}');
}

String gameMatchup(Row0 g) {
  final league = g['league'] as String;
  final away = teamNick(league, g['away'] as String?);
  final home = teamNick(league, g['home'] as String?);
  return g['kind'] == 'duel' ? '$away vs $home' : '$away at $home';
}

String _scoredLine(Row0 was, Row0 g) {
  if (g['kind'] == 'duel') return '${gameMatchup(g)}, ${setLine(g)}';
  final league = g['league'] as String;
  final (a0, h0) = _points(was)!;
  final (a1, h1) = _points(g)!;
  if (a1 > a0 && h1 <= h0) return '${teamNick(league, g['away'] as String?)} scored, $a1 to $h1';
  if (h1 > h0 && a1 <= a0) return '${teamNick(league, g['home'] as String?)} scored, $h1 to $a1';
  return '${gameMatchup(g)}, $a1 to $h1';
}

String _finishedLine(Row0 g) {
  final league = g['league'] as String;
  final side = g['winner'] as String?;
  final name = side == null ? null : teamNick(league, g[side] as String?);
  if (g['kind'] == 'duel') {
    final sets = setLine(g);
    return name == null ? '${gameMatchup(g)} has finished' : '$name won${sets.isEmpty ? '' : ', $sets'}';
  }
  final p = _points(g);
  if (p == null) return name == null ? '${gameMatchup(g)} has finished' : '$name won';
  final (a, h) = p;
  return switch (side) {
    'home' => '$name won, $h to $a',
    'away' => '$name won, $a to $h',
    _ => '${gameMatchup(g)} finished, $a to $h',
  };
}

/// The note for a change, or null when Hide scores means it should not appear.
/// With scores hidden a score change shows nothing at all: "Warriors scored",
/// even without the numbers, tells you who is ahead and how the game is going.
/// Started and finished still show, with no score and no winner.
AlertNote? gameNote(Row0 was, Row0 g, GameChange c, {required bool hidden}) {
  final id = g['id'] as String;
  final league = g['league'] as String;
  final matchup = gameMatchup(g);
  AlertNote note(String title, {String? detail, bool spoils = false}) => AlertNote(title, detail: detail, gameId: id, alert: true, spoils: spoils);
  return switch (c.event) {
    GameEvent.started => note('$matchup has started', detail: league),
    GameEvent.scored => hidden ? null : note(_scoredLine(was, g), detail: g['clock'] as String? ?? league, spoils: true),
    GameEvent.finished => hidden ? note('$matchup has finished', detail: league) : note(_finishedLine(g), detail: league, spoils: true),
  };
}

/// Guide id and start, which is how a listing is known.
String programmeRef(String guideId, int start) => '$guideId|$start';

/// When the thing a reminder row is about begins.
int reminderStart(Row0 r) {
  if (r['kind'] != 'programme') return (r['at'] as int) + gameRemindLeadS;
  final ref = r['ref'] as String;
  return int.parse(ref.substring(ref.lastIndexOf('|') + 1));
}

typedef FeedSearch = Future<Map<String, List<Feed>>> Function(String dbPath, List<(Row0, List<String>)> games, int shiftMin);

Map<String, List<Feed>> _scanFeeds(String path, List<(Row0, List<String>)> games, int shiftMin) {
  final db = openReader(path);
  try {
    applyGuideShift(db, shiftMin);
    final scout = Scout(db);
    return {for (final (g, keys) in games) g['id'] as String: scout.feeds(g, keys)};
  } finally {
    db.close();
  }
}

/// Finding feeds scans every channel name, so it runs off the UI isolate.
Future<Map<String, List<Feed>>> feedsAway(String dbPath, List<(Row0, List<String>)> games, int shiftMin) => Isolate.run(() => _scanFeeds(dbPath, games, shiftMin));

/// Game alerts, reminders and automatic recording for followed teams.
extension AlertData on Store {
  /// Off until turned on: the score feed is usually ahead of a provider's
  /// stream, so an alert would spoil the play before it is seen. Delay scores
  /// holds alerts back too (the owner's call, 2026-11-07).
  bool get alertsOn => pref(alertsPref) == '1';
  void setAlertsOn(bool on) => setPref(alertsPref, on ? '1' : '0');

  Set<String> _following(String option) => {for (final r in sql('SELECT team FROM follow WHERE $option = 1')) r['team'] as String};

  /// The three switches of a followed team.
  Row0? followOptions(String team) => sql('SELECT remind, alerts, record FROM follow WHERE team = ?', [team]).firstOrNull;

  void setFollowOption(String team, String option, bool on) {
    if (!const {'remind', 'alerts', 'record'}.contains(option)) throw ArgumentError.value(option);
    db.execute('UPDATE follow SET $option = ? WHERE team = ?', [on ? 1 : 0, team]);
    if (option == 'remind') syncGameReminders(nowS());
    changed();
  }

  /// The stored rows of games in [rows] that alert someone, read before they
  /// are overwritten. A null value is a game not stored yet.
  Map<String, Row0?> gamesBefore(List<Row0> rows) {
    if (!alertsOn) return const {};
    final teams = _following('alerts');
    if (teams.isEmpty) return const {};
    final ids = [
      for (final r in rows)
        if (gameKeys(r).any(teams.contains)) r['id'] as String,
    ];
    if (ids.isEmpty) return const {};
    final stored = sql('SELECT * FROM game WHERE id IN (${ids.map((_) => '?').join(',')})', ids);
    final byId = {for (final g in stored) g['id'] as String: g};
    return {for (final id in ids) id: byId[id]};
  }

  /// Compares a new reply with what [gamesBefore] read. The first reading of a
  /// game stays silent, and a moment already announced is never raised again.
  void noticeGames(List<Row0> rows, Map<String, Row0?> was) {
    if (was.isEmpty) return;
    final hidden = hideScores;
    for (final g in rows) {
      final id = g['id'] as String;
      if (!was.containsKey(id)) continue;
      final first = alertBook.seen.add(id);
      final old = was[id];
      if (first || old == null) continue;
      final change = gameChange(old, g);
      if (change == null || !alertBook.fired.add(change.mark)) continue;
      final note = gameNote(old, g, change, hidden: hidden);
      if (note != null) alertBook.raise(note);
    }
  }

  /// Run from the Store's 30 second timer.
  void alertTick(int tick, {int? now}) {
    final at = now ?? nowS();
    if (tick % _rareEvery == _syncAt) syncGameReminders(at);
    fireReminders(at);
    if (tick % _rareEvery == _recordAt) unawaited(recordPass(now: now).catchError((Object _) {}));
  }

  /// Keeps a reminder row for each coming game of a team with Remind me on.
  /// A cancelled row stays, marked done, so this does not bring it back.
  void syncGameReminders(int now) {
    if (!sportsEnabled || later.busy) return; // next time, not waiting for an import
    final teams = _following('remind');
    final games = sql("SELECT * FROM game WHERE state = 'pre' AND start_at > ? AND start_at <= ?", [now, now + _remindAheadS]);
    final wanted = <String>{};
    for (final g in games) {
      if (timeUnset(g) || !gameKeys(g).any(teams.contains)) continue;
      final id = g['id'] as String;
      wanted.add(id);
      db.execute(
        "INSERT INTO reminder (kind, ref, title, at) VALUES ('game', ?, ?, ?) ON CONFLICT (kind, ref) DO UPDATE SET title = excluded.title, at = excluded.at WHERE done = 0",
        [id, gameMatchup(g), (g['start_at'] as int) - gameRemindLeadS],
      );
    }
    for (final r in sql("SELECT id, ref FROM reminder WHERE kind = 'game' AND done = 0 AND at > ?", [now])) {
      if (!wanted.contains(r['ref'])) db.execute('DELETE FROM reminder WHERE id = ?', [r['id']]);
    }
    db.execute('DELETE FROM reminder WHERE done = 1 AND at < ?', [now - _keptForS]);
    changed();
  }

  /// Each reminder is marked done before its note goes up, so it can only show once.
  void fireReminders(int now) {
    final due = sql('SELECT * FROM reminder WHERE done = 0 AND at <= ? AND kind IN $_shownKinds ORDER BY at', [now]);
    if (due.isEmpty || later.busy) return;
    for (final r in due) {
      db.execute('UPDATE reminder SET done = 1 WHERE id = ?', [r['id']]);
      if (now - (r['at'] as int) >= missedForS) continue;
      final note = _reminderNote(r);
      if (note != null) alertBook.raise(note);
    }
    changed();
  }

  AlertNote? _reminderNote(Row0 r) {
    if (r['kind'] == 'programme') {
      final id = r['item_id'] as String?;
      final c = id == null ? null : channel(id);
      return AlertNote(r['title'] as String, detail: c?['title'] as String?, startAt: reminderStart(r), itemId: c == null ? null : id);
    }
    final g = game(r['ref'] as String);
    // Over, or the team was unfollowed since this row was written.
    if (g == null || g['state'] == 'post' || !gameKeys(g).any(_following('remind').contains)) return null;
    return AlertNote(r['title'] as String, detail: g['league'] as String?, startAt: g['start_at'] as int?, gameId: g['id'] as String);
  }

  bool programmeReminded(String guideId, int start) => sql("SELECT 1 FROM reminder WHERE kind = 'programme' AND ref = ? AND done = 0", [programmeRef(guideId, start)]).isNotEmpty;

  void toggleProgrammeReminder(String itemId, String guideId, int start, String title) {
    final ref = programmeRef(guideId, start);
    if (programmeReminded(guideId, start)) {
      db.execute("UPDATE reminder SET done = 1 WHERE kind = 'programme' AND ref = ?", [ref]);
    } else {
      db.execute(
        "INSERT INTO reminder (kind, ref, item_id, title, at) VALUES ('programme', ?, ?, ?, ?) ON CONFLICT (kind, ref) DO UPDATE SET item_id = excluded.item_id, title = excluded.title, at = excluded.at, done = 0",
        [ref, itemId, title, start - programmeRemindLeadS],
      );
    }
    changed();
  }

  /// Soonest first, with the channel a programme is on. See [reminderStart].
  List<Row0> upcomingReminders({int limit = 8}) => sql(
    'SELECT r.*, COALESCE(i.custom_name, i.title) AS channel FROM reminder r LEFT JOIN item i ON i.id = r.item_id '
    'WHERE r.done = 0 AND r.kind IN $_shownKinds AND $kidsSafeReminder ORDER BY r.at LIMIT ?',
    [limit],
  );

  void cancelReminder(int id) {
    db.execute('UPDATE reminder SET done = 1 WHERE id = ?', [id]);
    changed();
  }

  bool _recordDecided(String gameId) => sql('SELECT 1 FROM reminder WHERE kind = ? AND ref = ?', [_recordKind, gameId]).isNotEmpty;

  void _decideRecord(Row0 g) {
    db.execute('INSERT OR IGNORE INTO reminder (kind, ref, title, at, done) VALUES (?, ?, ?, ?, 1)', [_recordKind, g['id'], gameMatchup(g), g['start_at']]);
  }

  /// Sets up recordings for followed teams with Record on, once per game. Only
  /// a sure feed is recorded unasked. Near the start with none, the user decides.
  Future<void> recordPass({int? now, FeedSearch search = feedsAway}) async {
    if (alertBook.scanning || !sportsEnabled) return;
    final teams = _following('record');
    if (teams.isEmpty) return;
    final at = now ?? nowS();
    final rows = sql("SELECT * FROM game WHERE state = 'pre' AND start_at > ? AND start_at <= ?", [at, at + recordAheadS]);
    final games = [
      for (final g in rows)
        if (!timeUnset(g) && gameKeys(g).any(teams.contains) && !_recordDecided(g['id'] as String)) g,
    ];
    if (games.isEmpty) return;
    alertBook.scanning = true;
    try {
      final found = await search(dbPath, [for (final g in games) (g, gameKeys(g))], guideShift);
      for (final g in games) {
        final feeds = found[g['id']] ?? const <Feed>[];
        final sure = feeds.where((f) => f.score >= Score.sure).firstOrNull;
        final start = g['start_at'] as int;
        if (sure != null) {
          _decideRecord(g);
          scheduleCapture(this, sure.id, gameTitle(g), start, start + gameLengthS(g['sport'] as String?));
          alertBook.raise(AlertNote('Recording ${gameMatchup(g)}', detail: '${sure.title}. ${sure.certainty}. ${sure.why}.'));
        } else if (start - at <= pickWithinS) {
          _decideRecord(g);
          final best = feeds.firstOrNull;
          alertBook.raise(AlertNote(
            'No sure feed for ${gameMatchup(g)}',
            detail: best == null ? 'Pick a channel to watch it.' : 'Best guess ${best.title}. ${best.certainty}. ${best.why}.',
            gameId: g['id'] as String,
            itemId: best?.id,
            pick: true,
          ));
        }
      }
    } finally {
      alertBook.scanning = false;
    }
  }
}
