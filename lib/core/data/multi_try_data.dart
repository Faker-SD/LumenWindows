import '../store.dart';
import 'later_data.dart';

/// How many streams can run at once. [most] is null when nobody has said.
/// [byHand] is when the person typed that number on the source page.
class MultiRoom {
  const MultiRoom(this.most, {this.byHand = false});
  final int? most;
  final bool byHand;

  /// One stream in all, as far as anyone has said.
  bool get single => most == 1;

  /// Many providers report fewer streams than they allow, so one stream is a
  /// reason to try a second tile, unless the person set it that way.
  bool get worthTrying => single && !byHand;

  /// The line beside the layouts, for a page showing [tiles].
  String line(int tiles) {
    final m = most;
    if (m == null) return "Your provider doesn't say how many streams your account allows. Each tile uses one.";
    if (worthTrying) return 'Each tile uses one stream.';
    if (m == 1) return 'You set this account to 1 at a time. Each tile uses one.';
    final allowed = 'Your account allows $m at a time.';
    return tiles > m ? '$allowed Only $m of these tiles can play together.' : '$allowed Each tile uses one.';
  }
}

MultiRoom multiRoomFrom(List<int?> limits, {bool byHand = false}) =>
    limits.isEmpty || limits.any((l) => l == null || l <= 0) ? const MultiRoom(null) : MultiRoom(limits.fold<int>(0, (n, l) => n + l!), byHand: byHand);

/// Said once, when tiles playing together raise what Multi allows.
String workedNote(int n) => 'Your account played $n at once, so Multi now allows $n.';

/// Counts, per source, how many tiles show a moving picture together, and
/// answers once that has held for [hold]. Each new high is answered once.
class TogetherTally {
  TogetherTally({this.hold = const Duration(seconds: 6)});
  final Duration hold;
  final _runs = <int, ({int n, DateTime since})>{};
  final _told = <int, int>{};

  /// [showing] is how many tiles of each source have a moving picture now.
  Map<int, int> see(Map<int, int> showing, DateTime now) {
    final out = <int, int>{};
    _runs.removeWhere((k, _) => !showing.containsKey(k));
    for (final e in showing.entries) {
      final run = _runs[e.key];
      if (run == null || run.n != e.value) {
        _runs[e.key] = (n: e.value, since: now);
      } else if (e.value >= 2 && now.difference(run.since) >= hold && e.value > (_told[e.key] ?? 0)) {
        _told[e.key] = e.value;
        out[e.key] = e.value;
      }
    }
    return out;
  }
}

// Prefs, so no schema change. removeSource clears both with the source.
String _workedKey(int id) => 'multi.worked.$id';
String _handKey(int id) => 'multi.byhand.$id';

extension MultiTryData on Store {
  /// What the provider reported, or the person typed, for this source.
  int? streamLimit(int sourceId) => sql('SELECT stream_limit FROM source WHERE id = ?', [sourceId]).firstOrNull?['stream_limit'] as int?;

  /// The most tiles of this source that have played together here.
  int? workedLimit(int sourceId) => int.tryParse(pref(_workedKey(sourceId)) ?? '');

  bool limitByHand(int sourceId) => pref(_handKey(sourceId)) == '1';

  /// The limit Multi and the player go by. What worked here outranks a lower
  /// number from the provider, never one the person set. Unknown stays unknown,
  /// since what worked is a floor, not the most an account allows.
  int? multiLimit(int sourceId) {
    final said = streamLimit(sourceId);
    if (said == null || said <= 0 || limitByHand(sourceId)) return said;
    final worked = workedLimit(sourceId) ?? 0;
    return worked > said ? worked : said;
  }

  /// The source page's Stream limit field.
  void setLimitByHand(int sourceId, int? limit) {
    final on = limit != null && limit > 0;
    db.execute('UPDATE source SET stream_limit = ? WHERE id = ?', [on ? limit : null, sourceId]);
    if (on) {
      setPref(_handKey(sourceId), '1');
    } else {
      later.dropPref(_handKey(sourceId));
      db.execute('DELETE FROM pref WHERE name = ?', [_handKey(sourceId)]);
      changed();
    }
  }

  /// Keeps [n] tiles that played together. Returns what to say when that
  /// raised what Multi allows, and null otherwise.
  String? noteWorked(int sourceId, int n) {
    if (n <= (workedLimit(sourceId) ?? 0)) return null;
    final before = multiLimit(sourceId);
    setPref(_workedKey(sourceId), '$n');
    final after = multiLimit(sourceId);
    return after != null && after != before ? workedNote(after) : null;
  }

  /// What the accounts holding channels allow in Multi. A file has no limit of its
  /// own, and a source the provider says nothing about leaves the total unknown.
  MultiRoom multiRoom() {
    final ids = [for (final r in sql("SELECT s.id FROM source s WHERE s.type <> 'file' AND EXISTS (SELECT 1 FROM item i WHERE i.source_id = s.id AND i.kind = 'live')")) r['id'] as int];
    return multiRoomFrom([for (final id in ids) multiLimit(id)], byHand: ids.length == 1 && limitByHand(ids.first));
  }
}
