import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:sqlite3/sqlite3.dart';

import '../brain/places.dart';
import '../brain/recognize.dart';
import '../brain/stations.dart';
import '../brain/teams.dart';
import '../db.dart';
import '../log.dart';
import '../sources/normalize.dart';
import '../store.dart';
import 'channel_data.dart';
import 'profile_data.dart';
import 'sports_data.dart';

/// For You lives in a My group of its own, which no list of My groups shows,
/// so moving, Edit channels and Ch + and - work on it as on any group.
const forYouGroup = -1;

/// Stations closer than this are the person's own.
const homeMiles = 60.0;

/// Other cities' stations within this reach show under their city's name.
const nearMiles = 400.0;

/// A regional sports channel this close, or one carrying a followed team, belongs.
const regionalMiles = 150.0;

const _maxRows = 300;
const _maxAdded = 500;
const _maxMaybe = 12;
/// Set once every channel has been read for For You.
const forYouMarkedPref = 'fy.marked_at';
const _placePref = 'fy.place';
const _nearbyPref = 'fy.nearby';
const _setupPref = 'fy.setup';
const _madePref = 'fy.made';

/// Where a person lives, as they set it.
class ForYouPlace {
  const ForYouPlace(this.country, {this.city, this.state});
  final String country;
  final String? city;
  final String? state;

  Place? get place => country == 'US' && city != null && state != null ? placeNamed(city!, state) : null;
  String get label => city != null && state != null ? '$city, $state' : (forYouCountries[country] ?? country);

  String toJson() => jsonEncode({'country': country, 'city': ?city, 'state': ?state});

  static ForYouPlace? fromJson(String? s) {
    if (s == null || s.isEmpty) return null;
    try {
      final m = jsonDecode(s) as Map<String, Object?>;
      return ForYouPlace(m['country'] as String? ?? 'US', city: m['city'] as String?, state: m['state'] as String?);
    } catch (_) {
      return null;
    }
  }
}

const forYouCountries = {'US': 'United States', 'CA': 'Canada', 'UK': 'United Kingdom', 'XX': 'Somewhere else'};

String _places(List<Place> ps) => ps.map((p) => '${p.name}|${p.state}').join(';');

List<Place> _readPlaces(String? s) => [
  if (s != null && s.isNotEmpty)
    for (final part in s.split(';'))
      if (part.split('|') case [final n, final st]) ?placeNamed(n, st),
];

/// Reads every live channel's name and stores what For You recognized. On the
/// importer's own connection, away from the UI isolate.
void markStations(Database db) {
  final rows = db.select("SELECT i.id, i.name, (SELECT name FROM category c WHERE c.id = i.category_id) AS g FROM item i WHERE i.kind = 'live'");
  // Read every name first, so other writers wait only for the short write.
  final marks = [
    for (final r in rows)
      if (recognize(r['name'] as String? ?? '', r['g'] as String?) case final m?) (r['id'], m),
  ];
  db.execute('BEGIN');
  try {
    db.execute('DELETE FROM station_mark');
    final put = db.prepare('INSERT OR REPLACE INTO station_mark (item_id, kind, key, network, places, side, sure, why) VALUES (?, ?, ?, ?, ?, ?, ?, ?)');
    try {
      for (final (id, m) in marks) {
        put.execute([id, m.kind, m.key, m.network, _places(m.places), m.side, m.sure ? 1 : 0, m.why]);
      }
    } finally {
      put.close();
    }
    db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [forYouMarkedPref, '${DateTime.now().microsecondsSinceEpoch}']);
    db.execute('COMMIT');
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
}

Future<void> markStationsAway(String dbPath) => Isolate.run(() {
  final db = openDb(dbPath, profile: false);
  try {
    markStations(db);
  } finally {
    db.close();
  }
});

/// Where a team plays, from Vesper's own list or the city in its name.
Place? teamHome(Team t) {
  final known = teamHomes[t.key];
  if (known != null) {
    final [city, st] = known.split('|');
    return placeNamed(city, st);
  }
  final city = t.name.substring(0, t.name.length - t.nick.length).trim();
  return city.isEmpty ? null : placeNamed(city);
}

/// One row of For You as it is being made.
class _Pick {
  _Pick(this.id, this.station, this.part, this.label, this.rank, {this.sure = true, this.why});
  final String id;
  final String station;
  final int part;
  final String label;
  final double rank;
  final bool sure;
  final String? why;
}

/// One section of For You, for the list's headings.
typedef ForYouPart = ({String label, int part, bool sure, String? why});

const _parts = {'sports': 3, 'news': 4, 'entertainment': 5, 'premium': 6};
const _partNames = {3: 'Sports', 4: 'News', 5: 'Entertainment', 6: 'Premium'};
const _feedPart = 7;
const _nearPart = 100;
const _addedPart = 900;
const _maybePart = 1000;

final _networkOrder = localNetworks.keys.toList();
int _netRank(String? n) => n == null ? 99 : (_networkOrder.contains(n) ? _networkOrder.indexOf(n) : 98);

int _sideRank(String? side, bool west) => side == null ? 1 : ((side == 'west') == west ? 0 : 2);

extension ForYouData on Store {
  /// Reads every channel for For You away from the UI, then makes the list.
  /// A failure leaves For You as it was; the next refresh tries again.
  Future<void> markForYou() async {
    try {
      await markStationsAway(dbPath);
      if (!closed) await composeForYouAway();
    } catch (_) {
      vlog.info('foryou', 'Could not read the channels for For You');
    }
  }

  String? _personPref(String name) => sql('SELECT value FROM person_pref WHERE name = ?', [name]).firstOrNull?['value'] as String?;
  void _setPersonPref(String name, String? value) => value == null
      ? db.execute('DELETE FROM person_pref WHERE name = ?', [name])
      : db.execute('INSERT OR REPLACE INTO person_pref (name, value) VALUES (?, ?)', [name, value]);

  ForYouPlace? get forYouPlace => ForYouPlace.fromJson(_personPref(_placePref));

  void setForYouPlace(ForYouPlace? p) {
    _setPersonPref(_placePref, p?.toJson());
    // Sports already ranks a game's feeds by a home area; it starts from this one.
    final city = p?.city;
    if (city != null && (pref(homeAreaPref) ?? '').isEmpty) db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [homeAreaPref, city]);
    composeForYou();
  }

  bool get forYouNearby => _personPref(_nearbyPref) != '0';
  set forYouNearby(bool on) {
    _setPersonPref(_nearbyPref, on ? null : '0');
    composeForYou();
  }

  /// '' until the person has finished or skipped the setup.
  String get forYouSetup => _personPref(_setupPref) ?? '';
  void setForYouSetup(String state) {
    _setPersonPref(_setupPref, state);
    changed();
  }

  /// True when For You is part of this profile at all.
  bool get hasForYou => !kidsMode;

  String _inputs() {
    final follows = (followed.toList()..sort()).join(',');
    final picks = sql('SELECT count(*) n, COALESCE(max(at), 0) m FROM for_you_pick').first;
    final drops = sql('SELECT count(*) n, COALESCE(max(at), 0) m FROM for_you_drop').first;
    // A hidden channel, group or source changes which copies can be chosen.
    final seen = sql('SELECT count(*) n FROM station_mark m JOIN item i ON i.id = m.item_id WHERE $liveVisible').first['n'];
    return '${pref(forYouMarkedPref)}|${_personPref(_placePref)}|${_personPref(_nearbyPref)}|$follows|${picks['n']}.${picks['m']}|${drops['n']}.${drops['m']}|$kidsMode|${westByClock()}|$seen';
  }

  /// Makes For You again when anything it is made from has moved, and tells
  /// screens only then. Call it after a frame, never while building.
  Future<void> ensureForYou() async {
    if (!hasForYou || _personPref(_madePref) == _inputs()) return;
    await composeForYouAway();
  }

  /// The same, with the reading and sorting on another isolate, for rebuilds
  /// nobody is waiting on, such as after a refresh.
  Future<void> composeForYouAway() async {
    final path = dbPath;
    try {
      final made = await Isolate.run(() {
        final db = openReader(path);
        try {
          return _makeOn((s, [a = const []]) => q(db, s, a));
        } finally {
          db.close();
        }
      });
      if (closed) return;
      _compose(made);
    } catch (_) {
      vlog.info('foryou', 'Could not make For You');
    }
    if (!closed) changed();
  }

  /// Makes For You again and tells screens. A failure leaves it as it was.
  void composeForYou() {
    try {
      _compose();
    } catch (_) {
      vlog.info('foryou', 'Could not make For You');
    }
    changed();
  }

  void _compose([List<_Pick>? ready]) {
    final made = ready ?? _make();
    // A row keeps where the person moved it inside its own section. A row whose
    // section changed, as after a move to another city, starts fresh there.
    final had = {
      for (final r in sql('SELECT p.station, p.part, g.pos FROM for_you_part p JOIN my_group_item g ON g.item_id = p.item_id AND g.group_id = ?', [forYouGroup])) r['station'] as String: (part: r['part'] as int, pos: (r['pos'] as num).toDouble()),
    };
    final sure = made.where((p) => p.sure).toList();
    final pos = <_Pick, double>{
      for (final p in sure)
        if (had[p.station]?.part == p.part) p: had[p.station]!.pos,
    };
    // New rows go after the last kept row of their section, or between the
    // sections around theirs, and never between two rows of another section.
    for (final part in ({for (final p in sure) p.part}.toList()..sort())) {
      final fresh = [for (final p in sure) if (p.part == part && !pos.containsKey(p)) p];
      if (fresh.isEmpty) continue;
      final mine = [for (final e in pos.entries) if (e.key.part == part) e.value];
      final lower = mine.isNotEmpty ? mine.reduce(math.max) : [for (final e in pos.entries) if (e.key.part < part) e.value].fold(-1.0, math.max);
      final above = [for (final v in pos.values) if (v > lower) v];
      final upper = above.isEmpty ? lower + fresh.length + 1 : above.reduce(math.min);
      for (final (i, p) in fresh.indexed) {
        pos[p] = lower + (upper - lower) * (i + 1) / (fresh.length + 1);
      }
    }
    final order = {for (final (i, p) in (sure.toList()..sort((a, b) => pos[a]!.compareTo(pos[b]!))).indexed) p: i.toDouble()};
    db.execute('BEGIN');
    try {
      db.execute('INSERT OR IGNORE INTO my_group (id, name, pos) VALUES (?, ?, ?)', [forYouGroup, 'For You', -1.0]);
      db.execute('DELETE FROM my_group_item WHERE group_id = ?', [forYouGroup]);
      db.execute('DELETE FROM for_you_part');
      final place = db.prepare('INSERT OR REPLACE INTO for_you_part (item_id, part, label, sure, station, why) VALUES (?, ?, ?, ?, ?, ?)');
      final put = db.prepare('INSERT OR REPLACE INTO my_group_item (group_id, item_id, pos) VALUES (?, ?, ?)');
      try {
        for (final p in made) {
          place.execute([p.id, p.part, p.label, p.sure ? 1 : 0, p.station, p.why]);
          if (p.sure) put.execute([forYouGroup, p.id, order[p]]);
        }
      } finally {
        place.close();
        put.close();
      }
      _setPersonPref(_madePref, _inputs());
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<_Pick> _make() => _makeOn(sql);

  /// Each For You row's section, by channel id.
  Map<String, ForYouPart> forYouParts() => {
    for (final r in sql('SELECT item_id, part, label, sure, why FROM for_you_part')) r['item_id'] as String: (label: r['label'] as String, part: r['part'] as int, sure: r['sure'] == 1, why: r['why'] as String?),
  };

  /// Guesses, which only play when the person presses Watch.
  List<Row0> forYouMaybe() => sql("SELECT p.item_id AS id, p.why FROM for_you_part p JOIN item i ON i.id = p.item_id WHERE p.sure = 0 AND $liveVisible ORDER BY p.label, p.item_id");

  /// The For You row standing for [id]: its own, or that of another copy of
  /// the same station, as with an SD copy of a station shown in HD.
  String? _stationOf(String id, {bool sureOnly = true}) {
    final own = sql('SELECT station FROM for_you_part WHERE item_id = ?${sureOnly ? ' AND sure = 1' : ''}', [id]).firstOrNull?['station'] as String?;
    if (own != null) return own;
    final m = sql('SELECT kind, key FROM station_mark WHERE item_id = ?', [id]).firstOrNull;
    if (m == null) return null;
    final key = '${switch (m['kind']) { 'national' => 'n', 'regional' => 'r', 'feed' => 'f', _ => 'l' }}:${m['key']}';
    return sql('SELECT 1 FROM for_you_part WHERE station = ? AND sure = 1', [key]).isEmpty ? null : key;
  }

  bool inForYou(String id) => _stationOf(id) != null;

  void addToForYou(String id) => addManyToForYou([id]);

  /// Adds channels in the order given, skipping any For You already shows,
  /// and makes the list once.
  int addManyToForYou(Iterable<String> ids) {
    var added = 0;
    db.execute('BEGIN');
    try {
      var at = DateTime.now().microsecondsSinceEpoch;
      for (final id in ids) {
        if (added >= _maxAdded) break;
        if (inForYou(id)) continue;
        db.execute('DELETE FROM for_you_drop WHERE station = ?', ['p:$id']);
        db.execute('INSERT OR REPLACE INTO for_you_pick (item_id, at) VALUES (?, ?)', [id, at++]);
        added++;
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    composeForYou();
    return added;
  }

  /// Adds a whole list, such as one of the provider's groups, in its order.
  int addViewToForYou(ChannelView v) => addManyToForYou(channelIdsOn(db, v, limit: _maxAdded));

  /// Takes the station out, every copy of it, until the person puts it back.
  void removeFromForYou(String id) {
    final station = _stationOf(id, sureOnly: false);
    db.execute('DELETE FROM for_you_pick WHERE item_id = ?', [id]);
    if (station != null && !station.startsWith('p:')) {
      final label = sql('SELECT COALESCE(custom_name, title) AS t FROM item WHERE id = ?', [id]).firstOrNull?['t'] as String?;
      db.execute('INSERT OR REPLACE INTO for_you_drop (station, label, at) VALUES (?, ?, ?)', [station, label, DateTime.now().microsecondsSinceEpoch]);
    }
    composeForYou();
  }

  List<Row0> forYouDropped() => sql('SELECT station, label FROM for_you_drop ORDER BY at DESC');

  void restoreToForYou(String station) {
    db.execute('DELETE FROM for_you_drop WHERE station = ?', [station]);
    composeForYou();
  }

  /// Clears additions, removals and order. Place, sports and teams stay.
  void startForYouOver() {
    db.execute('DELETE FROM for_you_pick');
    db.execute('DELETE FROM for_you_drop');
    db.execute('DELETE FROM my_group_item WHERE group_id = ?', [forYouGroup]);
    db.execute('DELETE FROM for_you_part');
    composeForYou();
  }

  /// How many of the person's own stations a place would find, for the setup.
  int homeStationsFor(ForYouPlace p) {
    final me = p.place;
    if (me == null) return 0;
    final seen = <String>{};
    for (final r in sql("SELECT m.key, m.network, m.places FROM station_mark m JOIN item i ON i.id = m.item_id WHERE m.kind = 'local' AND m.sure = 1 AND $liveVisible")) {
      final settled = settleLocal(Mark('local', r['key'] as String, network: r['network'] as String?, places: _readPlaces(r['places'] as String?)), me);
      if (settled.place != null && milesTo(settled.place!, me) <= homeMiles) seen.add(settled.key);
    }
    return seen.length;
  }

  /// Names of up to [n] of those stations, for the setup's preview.
  List<String> homeStationNames(ForYouPlace p, {int n = 4}) {
    final me = p.place;
    if (me == null) return const [];
    final out = <String, String>{};
    for (final r in sql("SELECT m.key, m.network, m.places, COALESCE(i.custom_name, i.title) AS t FROM station_mark m JOIN item i ON i.id = m.item_id WHERE m.kind = 'local' AND m.sure = 1 AND $liveVisible ORDER BY i.title")) {
      final settled = settleLocal(Mark('local', r['key'] as String, network: r['network'] as String?, places: _readPlaces(r['places'] as String?)), me);
      if (settled.place != null && milesTo(settled.place!, me) <= homeMiles) out.putIfAbsent(settled.key, () => plainLabel(r['t'] as String));
    }
    return out.values.take(n).toList();
  }
}

/// Makes For You from the database alone, so it can run on another isolate.
List<_Pick> _makeOn(List<Row0> Function(String sql, [List<Object?> args]) sql) {
  String? pp(String name) => sql('SELECT value FROM person_pref WHERE name = ?', [name]).firstOrNull?['value'] as String?;
  if (sql('SELECT 1 FROM profile WHERE active = 1 AND kids = 1').isNotEmpty) return const [];
  final where = ForYouPlace.fromJson(pp(_placePref));
  // Outside the US For You holds only what the person adds, until Vesper
  // knows that country's channels.
  final usOnly = where == null || where.country == 'US';
  final me = where?.place;
  final west = me != null ? westOf(me.state) : westByClock();
  final nearby = pp(_nearbyPref) != '0';
  final follows = {for (final r in sql('SELECT team FROM follow')) r['team'] as String};
  final drops = {for (final r in sql('SELECT station FROM for_you_drop')) r['station'] as String};
  final rows = usOnly ? sql('SELECT m.*, i.quality, COALESCE(i.custom_number, i.number) AS num FROM station_mark m JOIN item i ON i.id = m.item_id WHERE $liveVisible') : const <Row0>[];
  final cityMiles = <String, double>{};

  // Every copy of a station, under its key, with where it sorts.
  final copies = <String, List<Row0>>{};
  final info = <String, ({int part, String label, double rank, bool sure, String? why})>{};
  final homeNets = <String>{};
  void add(String key, Row0 r, int part, String label, double rank, {bool sure = true, String? why}) {
    (copies[key] ??= []).add(r);
    final old = info[key];
    if (old == null || rank < old.rank) info[key] = (part: part, label: label, rank: rank, sure: sure, why: why);
  }

  for (final r in rows) {
    final kind = r['kind'] as String;
    final key = r['key'] as String;
    final network = r['network'] as String?;
    final sure = r['sure'] == 1;
    switch (kind) {
      case 'national':
        final n = nationals.where((x) => x.key == key).firstOrNull;
        if (n == null) continue;
        final part = _parts[n.part]!;
        add('n:$key', r, part, _partNames[part]!, nationals.indexOf(n).toDouble());
      case 'regional':
        final reg = regionals.where((x) => x.key == key).firstOrNull;
        if (reg == null) continue;
        final home = placeNamed(reg.city, reg.state);
        final mine = reg.teams.any(follows.contains);
        final miles = me == null || home == null ? double.infinity : milesTo(home, me);
        if (!mine && miles > regionalMiles) continue;
        add('r:$key', r, 2, 'Your sports channels', (mine ? 0 : 1000) + (miles.isFinite ? miles : 999));
      case 'feed':
        add('f:$key', r, _feedPart, 'Networks', _netRank(network).toDouble());
      case 'local':
        if (!sure) {
          add('m:$key', r, _maybePart, 'Maybe for you', _netRank(network).toDouble(), sure: false, why: r['why'] as String?);
          continue;
        }
        if (me == null) continue;
        final m = Mark('local', key, network: network, places: _readPlaces(r['places'] as String?));
        final settled = settleLocal(m, me);
        final at = settled.place;
        if (at == null) continue;
        final miles = milesTo(at, me);
        if (miles <= homeMiles) {
          if (network != null) homeNets.add(network);
          add('l:${settled.key}', r, 0, me.name, _netRank(network) * 1000 + miles);
        } else if (nearby && miles <= nearMiles) {
          final city = '${at.name} · ${miles.round()} miles';
          cityMiles[city] = miles;
          add('l:${settled.key}', r, _nearPart, city, _netRank(network).toDouble());
        }
    }
  }
  // One section per nearby city, nearest first.
  final cities = cityMiles.keys.toList()..sort((a, b) => cityMiles[a]!.compareTo(cityMiles[b]!));
  for (final k in info.keys.toList()) {
    final i = info[k]!;
    if (i.part == _nearPart) info[k] = (part: _nearPart + cities.indexOf(i.label), label: i.label, rank: i.rank, sure: i.sure, why: i.why);
  }

  // A network's own feed only stands in where no station of it is home.
  copies.removeWhere((k, _) => k.startsWith('f:') && homeNets.contains(k.substring(2)));
  copies.removeWhere((k, _) => drops.contains(k));

  final out = <_Pick>[];
  for (final e in copies.entries) {
    final best = e.value.toList()
      ..sort((a, b) {
        final s = _sideRank(a['side'] as String?, west).compareTo(_sideRank(b['side'] as String?, west));
        if (s != 0) return s;
        final q = qualityRank((b['quality'] as String?)?.toLowerCase()).compareTo(qualityRank((a['quality'] as String?)?.toLowerCase()));
        if (q != 0) return q;
        return ((a['num'] as int?) ?? 1 << 30).compareTo((b['num'] as int?) ?? 1 << 30);
      });
    final i = info[e.key]!;
    out.add(_Pick(best.first['item_id'] as String, e.key, i.part, i.label, i.rank, sure: i.sure, why: i.why));
  }
  out.sort((a, b) => a.part != b.part ? a.part.compareTo(b.part) : a.rank.compareTo(b.rank));

  // A guess the person kept is theirs now, under Added by you.
  final shown = {for (final p in out) if (p.sure) p.id};
  final picks = [for (final r in sql('SELECT p.item_id FROM for_you_pick p JOIN item i ON i.id = p.item_id WHERE $liveVisible ORDER BY p.at')) r['item_id'] as String];
  out.removeWhere((p) => !p.sure && picks.contains(p.id));
  for (final id in picks) {
    final key = 'p:$id';
    if (shown.contains(id) || drops.contains(key)) continue;
    out.add(_Pick(id, key, _addedPart, 'Added by you', out.length.toDouble()));
  }
  // What Vesper found is capped, so it never fills the list; what the person added has its own room.
  final found = out.where((p) => p.sure && p.part != _addedPart).take(_maxRows);
  final added = out.where((p) => p.part == _addedPart).take(_maxAdded);
  final sure = [...found, ...added];
  final maybe = out.where((p) => !p.sure).take(_maxMaybe).toList();
  return [...sure, ...maybe];
}
