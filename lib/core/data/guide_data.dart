import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import '../brain/guide_match.dart';
import '../brain/scores.dart';
import '../db.dart';
import '../sources/normalize.dart';
import '../store.dart';
import 'alert_data.dart';

// A bad far-future listing must not stretch the day bar forever.
const _maxDays = 30;
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

DateTime _at(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000);
int _sec(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

// Guide time
// ----------
// A provider's guide can run early or late, so every programme time can be
// moved by a set amount. Stored listings are never rewritten: the importer's
// horizon stays on the provider's real times, a big guide needs no update, and
// no number of changes can drift, because the shift is one value and not a sum.
//
// A temp view named `listing` shadows the table on the connection that needs
// it, so every read, in any file, sees shifted times with no change to its SQL.
// The importer and guide clearing run on their own connections and see the
// table. A view cannot use the time indexes, which matters only for
// `channelSql` and `guideDays`, so those two read `main.listing` and add the
// shift themselves. At +00:00 there is no view at all.
//
// A source can move by its own amount as well. Listings belong to a guide id,
// not a source, so `guide_offset` holds the shift of every guide id a shifted
// source's channels use, and the view and `channelSql` both join it. Two
// sources sharing a guide id share its times: the lowest source id wins.

const guideShiftPref = 'guide.shift_min';
const guideShiftStep = 15;
const guideShiftMost = 12 * 60;

/// The nearest allowed value: whole steps, within twelve hours either way.
int snapGuideShift(int minutes) => (minutes.clamp(-guideShiftMost, guideShiftMost) / guideShiftStep).round() * guideShiftStep;

int guideShiftFrom(String? text) => snapGuideShift(int.tryParse(text ?? '') ?? 0);

/// Reads like a clock offset: +00:00, -01:30.
String guideShiftLabel(int minutes) {
  final m = minutes.abs();
  return '${minutes < 0 ? '-' : '+'}${'${m ~/ 60}'.padLeft(2, '0')}:${'${m % 60}'.padLeft(2, '0')}';
}

/// Points this connection's `listing` reads at the shift, and at nothing when it is zero.
void applyGuideShift(Database db, int minutes) {
  final s = minutes * 60;
  guideShiftS = s;
  db.execute('DROP VIEW IF EXISTS temp.listing');
  final moved = db.select('SELECT 1 FROM main.guide_offset LIMIT 1').isNotEmpty;
  if (s == 0 && !moved) return;
  final by = moved ? '$s + COALESCE(o.shift_s, 0)' : '$s';
  db.execute('CREATE TEMP VIEW listing AS SELECT l.guide_id, l.start_at + $by AS start_at, l.end_at + $by AS end_at, l.title, l.blurb, l.kind FROM main.listing l ${moved ? 'LEFT JOIN main.guide_offset o ON o.guide_id = l.guide_id' : ''}');
}

/// Works out `guide_offset` again from each source's guide time and the guide
/// ids its channels use. Costs nothing while no source has a guide time.
void rebuildGuideOffsets(Database db) {
  db.execute('DELETE FROM main.guide_offset');
  db.execute('''
    INSERT OR IGNORE INTO main.guide_offset (guide_id, shift_s)
    SELECT i.guide_id, s.guide_shift_min * 60 FROM source s JOIN item i ON i.source_id = s.id AND i.kind = 'live'
    WHERE s.guide_shift_min <> 0 AND i.guide_id IS NOT NULL ORDER BY s.id
  ''');
}

/// Local midnight of the day holding [s].
int dayStart(int s) {
  final d = _at(s);
  return _sec(DateTime(d.year, d.month, d.day));
}

/// The next local midnight. Calendar steps, so daylight saving changes stay correct.
int dayAfter(int day, [int by = 1]) {
  final d = _at(day);
  return _sec(DateTime(d.year, d.month, d.day + by));
}

String dayName(int s) {
  final d = _at(s);
  return '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}

String dayLabel(int day, int today) {
  if (day == today) return 'Today';
  if (day == dayAfter(today)) return 'Tomorrow';
  if (day == dayAfter(today, -1)) return 'Yesterday';
  final d = _at(day);
  return '${_weekdays[d.weekday - 1]} ${d.day}';
}

/// Whether a programme is inside what a provider keeps for a channel.
bool catchUpOpen(int days, int start, int now) => days > 0 && start < now && start >= now - days * 86400;

/// One hour of a local day. Calendar steps, so a daylight saving day still lands.
int hourOf(int day, int hour) {
  final d = _at(day);
  return _sec(DateTime(d.year, d.month, d.day, hour));
}

/// How a channel reached the guide, in plain words. [bars] is 0 to 3.
class GuideLink {
  const GuideLink(this.bars, this.words);
  final int bars;
  final String words;
}

GuideLink guideLink({String? how, String? guideId, required bool listed}) {
  if (guideId == null) return how == 'manual' ? const GuideLink(0, 'Cleared by you. Refreshes leave it empty.') : const GuideLink(0, 'Nothing links this channel to the guide.');
  if (!listed) return GuideLink(0, 'Linked to $guideId, but the guide has no listings for it.');
  return switch (how) {
    'manual' => const GuideLink(3, 'Set by you. Refreshes keep it.'),
    'id' => const GuideLink(3, "The provider's guide id matches exactly."),
    'id_norm' => const GuideLink(2, 'The guide id matches once spacing and punctuation are ignored.'),
    'name' => const GuideLink(2, 'The channel name matches a guide name exactly.'),
    'name_bare' => const GuideLink(2, 'The name matches once the country prefix is removed.'),
    'token' => const GuideLink(1, 'A best guess from shared words in the name. Worth checking.'),
    'auto' => const GuideLink(2, 'The name matches a guide in the same country. Linked on its own, and a refresh can improve it.'),
    _ => const GuideLink(2, 'Linked by the provider.'),
  };
}

/// One word or two for the status column of match review.
String matchStatus({String? how, String? guideId, required bool listed, required bool noGuide}) {
  if (how == 'manual') return guideId == null ? 'Cleared' : 'Set by hand';
  if (guideId != null && listed) return how == 'token' ? 'Low confidence' : 'Matched';
  return noGuide ? 'No guide needed' : 'Unmatched';
}

class GuideHit {
  const GuideHit(this.name, this.guideId, this.score);
  final String name;
  final String guideId;
  final int score;
}

/// Half of what the linker needs to link on its own.
const _suggestFloor = Score.linkTokenMatch ~/ 2;
// Rare words go first, so a capped scan still reaches the likely names.
const _scanCap = 1500;

/// Guide names by word, so a suggestion never scans the whole guide.
class GuideIndex {
  GuideIndex(Iterable<(String, String)> entries) {
    for (final (name, id) in entries) {
      final at = _names.length;
      final parsed = guideWords(name);
      _names.add(name);
      _ids.add(id);
      _parsed.add(parsed);
      for (final t in parsed.words) {
        if (t.length > 1) (_byWord[t] ??= []).add(at);
      }
    }
  }

  final _names = <String>[];
  final _ids = <String>[];
  final _parsed = <GuideName>[];
  final _byWord = <String, List<int>>{};

  /// Best guide for a normalized channel name, one hit per guide, strongest
  /// first. [country] is the channel's, from its group, and [plus] says its
  /// name had a `+`. See guide_match.dart.
  List<GuideHit> suggest(String feed, {int limit = 3, String? except, String? country, bool plus = false}) {
    final mine = guideWords(feed);
    final keys = mine.words.where(_byWord.containsKey).toList()..sort((a, b) => _byWord[a]!.length.compareTo(_byWord[b]!.length));
    final seen = <int>{};
    final best = <String, GuideHit>{};
    for (final k in keys) {
      for (final at in _byWord[k]!) {
        if (seen.length >= _scanCap) break;
        if (!seen.add(at)) continue;
        final name = _names[at];
        if (_ids[at] == except) continue;
        final score = scoreNames(mine, _parsed[at], country: country, plus: plus);
        if (score < _suggestFloor) continue;
        final had = best[_ids[at]];
        if (had == null || score > had.score) best[_ids[at]] = GuideHit(name, _ids[at], score);
      }
    }
    final out = best.values.toList()..sort((a, b) => b.score != a.score ? b.score.compareTo(a.score) : a.name.compareTo(b.name));
    return out.take(limit).toList();
  }
}

GuideIndex _readIndex(String path) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    db.execute('PRAGMA busy_timeout = 8000');
    final rows = db.select('SELECT g.name, g.guide_id FROM guide_name g WHERE EXISTS (SELECT 1 FROM listing l WHERE l.guide_id = g.guide_id) AND $usableGuide');
    return GuideIndex(rows.map((r) => (r['name'] as String, r['guide_id'] as String)));
  } finally {
    db.close();
  }
}

/// Built off the UI isolate: a big guide has tens of thousands of names.
Future<GuideIndex> loadGuideIndex(String dbPath) => Isolate.run(() => _readIndex(dbPath));

/// The guide's date range, single listings and the review of guide links.
extension GuideData on Store {
  /// The Guide time setting, in minutes.
  int get guideShift => guideShiftFrom(pref(guideShiftPref));

  /// Brings this connection in line with the stored setting. Cheap when nothing
  /// moved, so anything that may have written the preference can call it.
  void syncGuideShift() {
    final m = guideShift;
    final moved = sql('SELECT 1 FROM main.guide_offset LIMIT 1').isNotEmpty;
    if (m == guideShiftOn && moved == guideMovedOn) return;
    guideShiftOn = m;
    guideMovedOn = moved;
    applyGuideShift(db, m);
  }

  /// Changes the setting. Reminders and scheduled recordings hold a copy of
  /// their programme's time, so they move by the difference with it, in one
  /// step. A recording set from a game keeps its time: the score feed's clock
  /// is not the guide's.
  void setGuideShift(int minutes) {
    final next = snapGuideShift(minutes);
    final was = guideShift;
    if (next == was) return;
    final by = (next - was) * 60;
    db.execute('BEGIN');
    try {
      db.execute(
        "UPDATE capture SET start_at = start_at + ?, end_at = end_at + ? WHERE state = 'scheduled' AND EXISTS (SELECT 1 FROM main.listing l JOIN item i ON i.guide_id = l.guide_id WHERE i.id = capture.item_id AND l.start_at + i.shift_s + ? + COALESCE((SELECT o.shift_s FROM main.guide_offset o WHERE o.guide_id = l.guide_id), 0) = capture.start_at AND l.title = capture.title)",
        [by, by, was * 60],
      );
      _moveReminders(sql("SELECT id, kind, ref, at FROM reminder WHERE kind = 'programme' AND done = 0"), by);
      db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [guideShiftPref, '$next']);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    changed();
  }

  // Latest first when moving later, so a row never lands on one still to move.
  void _moveReminders(List<Row0> rows, int by) {
    rows.sort((a, b) => by > 0 ? (b['at'] as int).compareTo(a['at'] as int) : (a['at'] as int).compareTo(b['at'] as int));
    for (final r in rows) {
      final ref = r['ref'] as String;
      final guide = ref.substring(0, ref.lastIndexOf('|'));
      db.execute('UPDATE OR REPLACE reminder SET ref = ?, at = at + ? WHERE id = ?', [programmeRef(guide, reminderStart(r) + by), by, r['id']]);
    }
  }

  /// One channel's own guide time in minutes, on top of the whole guide's. A
  /// channel with a late feed can share its listings with one that runs on time.
  int channelShift(String id) => ((sql('SELECT shift_s FROM item WHERE id = ?', [id]).firstOrNull?['shift_s'] as int?) ?? 0) ~/ 60;

  /// What it holds moves with it, as [setGuideShift] moves everything.
  void setChannelShift(String id, int minutes) {
    final next = snapGuideShift(minutes);
    final was = channelShift(id);
    if (next == was) return;
    final by = (next - was) * 60;
    db.execute('BEGIN');
    try {
      db.execute(
        "UPDATE capture SET start_at = start_at + ?, end_at = end_at + ? WHERE state = 'scheduled' AND item_id = ? AND EXISTS (SELECT 1 FROM main.listing l JOIN item i ON i.guide_id = l.guide_id WHERE i.id = capture.item_id AND l.start_at + ? + COALESCE((SELECT o.shift_s FROM main.guide_offset o WHERE o.guide_id = l.guide_id), 0) = capture.start_at AND l.title = capture.title)",
        [by, by, id, (guideShift + was) * 60],
      );
      _moveReminders(sql("SELECT id, kind, ref, at FROM reminder WHERE kind = 'programme' AND done = 0 AND item_id = ?", [id]), by);
      db.execute('UPDATE item SET shift_s = ? WHERE id = ?', [next * 60, id]);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    changed();
  }

  /// One source's own guide time, on top of the Guide time for everything.
  int sourceGuideShift(int id) => (sql('SELECT guide_shift_min FROM source WHERE id = ?', [id]).firstOrNull?['guide_shift_min'] as int?) ?? 0;

  Map<String, int> _offsets() => {for (final r in sql('SELECT guide_id, shift_s FROM main.guide_offset')) r['guide_id'] as String: r['shift_s'] as int};

  /// Changes one source's guide time. As with `setGuideShift`, nothing stored is
  /// rewritten, and reminders and scheduled recordings keep up with what they
  /// were set from, whichever guide ids moved.
  void setSourceGuideShift(int id, int minutes) {
    final next = snapGuideShift(minutes);
    if (next == sourceGuideShift(id)) return;
    final was = _offsets();
    db.execute('BEGIN');
    try {
      db.execute('UPDATE source SET guide_shift_min = ? WHERE id = ?', [next, id]);
      rebuildGuideOffsets(db);
      final now = _offsets();
      int by(String guide) => (now[guide] ?? 0) - (was[guide] ?? 0);
      for (final c in sql("SELECT c.id, c.start_at, c.title, i.guide_id, i.shift_s FROM capture c JOIN item i ON i.id = c.item_id WHERE c.state = 'scheduled' AND i.guide_id IS NOT NULL")) {
        final guide = c['guide_id'] as String;
        final move = by(guide);
        if (move == 0) continue;
        final held = guideShiftS + (was[guide] ?? 0) + (c['shift_s'] as int);
        final same = sql('SELECT 1 FROM main.listing WHERE guide_id = ? AND start_at + ? = ? AND title = ?', [guide, held, c['start_at'], c['title']]).isNotEmpty;
        if (same) db.execute('UPDATE capture SET start_at = start_at + ?, end_at = end_at + ? WHERE id = ?', [move, move, c['id']]);
      }
      final rows = sql("SELECT id, kind, ref, at FROM reminder WHERE kind = 'programme' AND done = 0");
      rows.sort((a, b) => (b['at'] as int).compareTo(a['at'] as int));
      for (final r in rows) {
        final ref = r['ref'] as String;
        final guide = ref.substring(0, ref.lastIndexOf('|'));
        final move = by(guide);
        if (move != 0) db.execute('UPDATE OR REPLACE reminder SET ref = ?, at = at + ? WHERE id = ?', [programmeRef(guide, reminderStart(r) + move), move, r['id']]);
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    changed();
  }

  /// Whether a programme can be played from its start: it has begun, and it is
  /// still inside what the provider keeps for this channel.
  bool canCatchUp(Row0 channel, int start, {int? now}) {
    return catchUpOpen((channel['catchup_days'] as int?) ?? 0, start, now ?? nowS());
  }

  /// Yesterday when listings reach back to it, today, and every day listed ahead.
  List<int> guideDays([int? now]) {
    final today = dayStart(now ?? nowS());
    final r = sql('SELECT (SELECT min(end_at) FROM main.listing) + $guideShiftS AS lo, (SELECT max(end_at) FROM main.listing) + $guideShiftS + COALESCE((SELECT max(shift_s) FROM main.guide_offset), 0) AS hi').first;
    final lo = r['lo'] as int?;
    final hi = r['hi'] as int?;
    final days = [if (lo != null && lo < today) dayAfter(today, -1), today];
    if (hi != null) {
      for (var d = dayAfter(today); d < hi && days.length < _maxDays; d = dayAfter(d)) {
        days.add(d);
      }
    }
    return days;
  }

  /// One listing with its description, for the details view.
  Row0? programme(String guideId, int startAt, {int shiftS = 0}) => sql(
    'SELECT guide_id, start_at + ? AS start_at, end_at + ? AS end_at, title, blurb, kind FROM listing WHERE guide_id = ? AND start_at = ?',
    [shiftS, shiftS, guideId, startAt - shiftS],
  ).firstOrNull;

  String? onNowTitle(String guideId) {
    final now = nowS();
    return sql('SELECT title, end_at FROM listing WHERE guide_id = ? AND start_at <= ? ORDER BY start_at DESC LIMIT 1', [guideId, now])
        .where((r) => (r['end_at'] as int) > now)
        .firstOrNull?['title'] as String?;
  }

  /// Guide names holding every typed word, each with what it is showing now.
  List<Row0> searchGuide(String text, {int limit = 40}) {
    final t = norm(text);
    if (t.isEmpty) return const [];
    final now = nowS();
    return sql(
      '''SELECT g.name, g.guide_id,
        (SELECT title FROM listing l WHERE l.guide_id = g.guide_id AND l.start_at <= ? AND l.end_at > ? ORDER BY l.start_at DESC LIMIT 1) AS now_title
      FROM guide_name g WHERE g.name LIKE ? ORDER BY length(g.name), g.name LIMIT ?''',
      [now, now, '%${t.replaceAll(' ', '%')}%', limit],
    );
  }

  /// Accepting a suggestion and picking from search are both the user's decision,
  /// so both are protected from the linker.
  void linkGuideTo(String id, String guideId) => setGuideLink(id, guideId, 'manual');

  /// Stays empty after a refresh. A cleared link that came back would be a bug to the user.
  void clearGuideLink(String id) => setGuideLink(id, null, 'manual');

  void lockGuideLink(String id) {
    db.execute("UPDATE item SET guide_how = 'manual' WHERE id = ?", [id]);
    changed();
  }

  /// Hands the channel back to the linker on the next refresh.
  void unlockGuideLink(String id) {
    db.execute('UPDATE item SET guide_how = NULL WHERE id = ?', [id]);
    changed();
  }

  void setGuideLink(String id, String? guideId, String? how) {
    db.execute('UPDATE item SET guide_id = ?, guide_how = ? WHERE id = ?', [guideId, how, id]);
    rebuildGuideOffsets(db);
    changed();
  }
}
