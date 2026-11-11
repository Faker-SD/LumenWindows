import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart' show sha1;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../data/addon_data.dart';
import '../data/title_data.dart' show tmdbKeyName;
import '../data/tracking_data.dart' show mdbListKeyName;
import '../data/profile_data.dart';
import '../data/profile_look_data.dart';
import '../db.dart';
import '../log.dart';
import '../store.dart';
import 'vesper_account.dart';

// Keeping a Vesper account's devices the same (the owner's ask, 2026-11-10).
//
// The account holds one copy of everything worth carrying: the profiles, the
// settings, each profile's addons, Library, Continue watching and what it
// follows, and the Live TV sources. Each device merges three copies: the
// account's, its own, and the one both agreed on last time (kept in a file
// beside the database). A row that only one side changed takes that side's
// change, deletions included; a row both changed takes the newer, or the
// account's. Nothing here may stop Vesper: every failure is logged and the
// next try comes later.
//
// What never leaves the device: downloads, kept addon replies, file paths,
// window places, hardware choices, the Trakt sign-in and the PIN. The TMDB
// and MDBList keys travel, so the web setup page can set them.

const _tables = ['person_pref', 'watch_progress', 'watch_library', 'watch_up_next', 'star', 'watched', 'resume', 'follow', 'fav_sport'];
const _itemTables = {'star', 'watched', 'resume'};
const _stamps = {'watch_progress': 'at', 'watch_library': 'added_at', 'watch_up_next': 'checked_at', 'star': 'at', 'watched': 'at', 'resume': 'at', 'follow': 'at', 'fav_sport': 'at'};

// Device-wide settings that travel: Live TV's look, player, guide and sports.
const _prefsThatTravel = ['accent', 'addons.', 'audio.', 'guide.', 'home.', 'multi.', 'picture.', 'player.', 'sports', 'subs.', 'ui.', 'live.', 'keys.map'];
const _prefsThatStay = {'ui.last_screen', 'ui.scale', 'player.decode', 'player.threads', 'player.spdif_films', 'player.spdif_live', 'guide.anchor', 'addons.has'};

bool _pathLike(String? v) => v != null && (RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(v) || v.startsWith('/') || v.startsWith(r'\\'));

bool _globalTravels(String name, String? value) => !_prefsThatStay.contains(name) && _prefsThatTravel.any(name.startsWith) && !_pathLike(value);

bool _personTravels(String name, String? value) => !name.contains('download.folder') && !_pathLike(value);

/// What the last sync did, for Account.
class SyncState {
  const SyncState({this.at, this.problem, this.busy = false});
  final DateTime? at;
  final String? problem;
  final bool busy;
}

final syncState = ValueNotifier<SyncState>(const SyncState());

// Numbers that are whole are written whole, so 1.0 here and 1 from the
// account's database count as the same.
Object? _plain(Object? v) => switch (v) {
  final double d when d == d.roundToDouble() && d.abs() < 1e15 => d.toInt(),
  final Map m => {for (final e in m.entries) '${e.key}': _plain(e.value)},
  final List l => [for (final x in l) _plain(x)],
  _ => v,
};

String _same(Object? v) => jsonEncode(_plain(v));

/// Three-way merge of keyed values: [base] is what both sides agreed on last.
/// [newer] says which of two changed values wins; the account's otherwise.
@visibleForTesting
Map<String, Object?> mergeThree(Map? base, Map local, Map remote, {bool Function(Object? local, Object? remote)? localNewer}) {
  final out = <String, Object?>{};
  final keys = {...local.keys, ...remote.keys, ...?base?.keys}.cast<String>();
  for (final k in keys) {
    final b = base?[k], l = local[k], r = remote[k];
    final hasB = base?.containsKey(k) ?? false, hasL = local.containsKey(k), hasR = remote.containsKey(k);
    if (hasL && hasR && _same(l) == _same(r)) {
      out[k] = l;
    } else if (!hasB) {
      if (!hasR) {
        out[k] = l;
      } else if (!hasL) {
        out[k] = r;
      } else {
        out[k] = (localNewer?.call(l, r) ?? false) ? l : r;
      }
    } else if (!hasL && !hasR) {
      continue;
    } else if (!hasL) {
      // Gone here: gone everywhere, unless the account changed it since.
      if (_same(r) != _same(b)) out[k] = r;
    } else if (!hasR) {
      // Gone from the account: gone here too, unless changed here since.
      if (_same(l) != _same(b)) out[k] = l;
    } else if (_same(l) == _same(b)) {
      out[k] = r;
    } else if (_same(r) == _same(b)) {
      out[k] = l;
    } else {
      out[k] = (localNewer?.call(l, r) ?? false) ? l : r;
    }
  }
  return out;
}

Map<String, Object?> _map(Object? v) => v is Map ? {for (final e in v.entries) '${e.key}': e.value} : <String, Object?>{};

String _nameKey(String name) => name.trim().toLowerCase();

class VesperSync {
  VesperSync._(this.s);
  final Store s;
  static VesperSync? _one;

  /// Starts keeping [s] in step with its account, when one is signed in.
  static VesperSync start(Store s) {
    final one = _one ??= VesperSync._(s);
    one._begin();
    return one;
  }

  static VesperSync? get running => _one;

  /// One that runs only when asked, for tests.
  @visibleForTesting
  static VesperSync quiet(Store s) => VesperSync._(s);

  Timer? _soon;
  Timer? _every;
  Future<void>? _now;
  bool _applying = false;
  int _profile = -1;

  void _begin() {
    s.addListener(_moved);
    _every = Timer.periodic(const Duration(minutes: 5), (_) => syncNow());
    _soon = Timer(const Duration(seconds: 6), syncNow);
  }

  void stop() {
    s.removeListener(_moved);
    _every?.cancel();
    _soon?.cancel();
    _one = null;
  }

  // Anything changed: a sync a minute after things settle, or at once when
  // the profile changed, so the one opened brings its own things.
  void _moved() {
    if (_applying || s.closed || s.accountNow == null) return;
    final now = activeProfile(s.db);
    _soon?.cancel();
    _soon = Timer(now != _profile && _profile != -1 ? const Duration(seconds: 2) : const Duration(seconds: 60), syncNow);
  }

  File get _baseFile => File(p.join(p.dirname(s.dbPath), 'sync_base.json'));

  Map<String, Object?>? _readBase(String user) {
    try {
      final j = jsonDecode(_baseFile.readAsStringSync());
      return j is Map && j['user'] == user ? _map(j['data']) : null;
    } on Object {
      return null;
    }
  }

  void _writeBase(String user, Map<String, Object?> data) {
    try {
      _baseFile.writeAsStringSync(jsonEncode({'user': user, 'data': data}));
    } on Object {
      // Without it the next sync merges as if for the first time: nothing is lost.
    }
  }

  String get _device {
    final have = s.pref('sync.device');
    if (have != null && have.isNotEmpty) return have;
    final r = Random.secure();
    final id = List.generate(12, (_) => r.nextInt(36).toRadixString(36)).join();
    s.setPref('sync.device', id);
    return id;
  }

  /// One sync: read the account, merge, put the result here and there.
  Future<void> syncNow() => _now ??= _run().whenComplete(() => _now = null);

  Future<void> _run() async {
    if (s.closed) return;
    final session = await s.freshSession();
    if (session == null) return;
    syncState.value = SyncState(at: syncState.value.at, busy: true);
    try {
      final got = await s.fetchSynced(session);
      final remote = got?.data ?? const <String, Object?>{};
      final base = _readBase(session.user);
      final local = await _local();
      final merged = await _merge(base, local, remote);
      final changedHere = _same(merged.result) != _same(remote);
      if (changedHere || got == null) await s.putSynced(session, merged.result, _device);
      _writeBase(session.user, merged.base);
      _profile = activeProfile(s.db);
      syncState.value = SyncState(at: DateTime.now());
      vlog.info('account', 'Synced${changedHere ? ', sent changes' : ''}');
    } on Object catch (e) {
      syncState.value = SyncState(at: syncState.value.at, problem: e is AccountFailure ? e.message : 'Syncing did not finish. It tries again soon.');
      vlog.info('account', 'Sync did not finish (${e.runtimeType})');
    }
  }

  // ── Reading what is here ───────────────────────────────────────────────

  String _sourceKey(Map r) => sha1.convert(utf8.encode('${r['type']}|${r['host'] ?? ''}|${r['username'] ?? ''}|${r['url'] ?? ''}')).toString().substring(0, 16);

  Map<int, String> _sourceKeys() => {for (final r in s.sql('SELECT * FROM source')) r['id'] as int: _sourceKey(r)};

  Future<Map<String, Object?>> _local() async {
    final prefs = <String, Object?>{
      for (final r in s.sql('SELECT name, value FROM pref'))
        if (_globalTravels(r['name'] as String, r['value'] as String?)) r['name'] as String: r['value'],
    };
    final sources = <String, Object?>{};
    for (final r in s.sql("SELECT * FROM source WHERE type <> 'file'")) {
      final id = r['id'] as int;
      String? secret;
      try {
        secret = await s.readSecret('source-$id');
      } on Object {
        secret = null;
      }
      sources[_sourceKey(r)] = {
        'name': r['name'],
        'type': r['type'],
        'host': r['host'],
        'username': r['username'],
        'url': r['url'],
        'secret': ?secret,
        'guides': [
          for (final g in s.sql('SELECT url FROM source_guide WHERE source_id = ? ORDER BY id', [id])) g['url'],
        ],
      };
    }
    final open = s.openProfile;
    final profiles = <String, Object?>{};
    for (final pr in s.profiles()) {
      profiles[_nameKey(pr.name)] = {
        'name': pr.name,
        'kids': pr.kids,
        'avatar': s.profileAvatar(pr.id),
        'locked': s.profileLocked(pr.id),
        if (pr.id == open.id) ...{'tables': _tablesHere(), 'addons': await _addonsHere()},
      };
    }
    final keys = <String, Object?>{};
    for (final e in _keyNames.entries) {
      try {
        final v = (await s.readSecret(e.value))?.trim();
        if (v != null && v.isNotEmpty) keys[e.key] = v;
      } on Object {
        // An unreadable keystore sends nothing.
      }
    }
    return {'v': 1, 'prefs': prefs, 'sources': sources, 'profiles': profiles, 'keys': keys};
  }

  // Keys for other sites that travel, so the web setup page can set them:
  // TMDB and MDBList (2026-11-10). Trakt's sign-in stays on each device.
  static const _keyNames = {'tmdb': tmdbKeyName, 'mdblist': mdbListKeyName};

  Future<void> _putKeys(Map<String, Object?> here, Map<String, Object?> want) async {
    for (final e in _keyNames.entries) {
      final w = want[e.key] as String?;
      if (_same(here[e.key]) == _same(w)) continue;
      try {
        await s.writeSecret(e.value, w == null || w.isEmpty ? null : w);
      } on Object {
        // Left as it is.
      }
    }
  }

  List<String> _keyCols(String table) => [
    for (final c in s.sql('PRAGMA me.table_info($table)')..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int)))
      if ((c['pk'] as int) > 0) c['name'] as String,
  ];

  Map<String, Object?> _tablesHere() {
    final keys = _sourceKeys();
    final out = <String, Object?>{};
    for (final t in _tables) {
      final pk = _keyCols(t);
      if (pk.isEmpty) continue;
      final rows = <String, Object?>{};
      for (final r in s.sql('SELECT * FROM me.$t')) {
        final row = {for (final e in r.entries) e.key: e.value};
        if (t == 'person_pref' && !_personTravels('${row['name']}', row['value'] as String?)) continue;
        if (_itemTables.contains(t)) {
          final shared = _itemOut('${row['item_id']}', keys);
          if (shared == null) continue;
          row['item_id'] = shared;
        }
        rows[[for (final c in pk) '${row[c]}'].join('\u0001')] = row;
      }
      out[t] = rows;
    }
    return out;
  }

  // Live TV ids start with their source's number here, which differs on each
  // device, so they travel with the source's own key instead.
  static final _itemId = RegExp(r'^s(\d+):');
  String? _itemOut(String id, Map<int, String> keys) {
    final m = _itemId.firstMatch(id);
    if (m == null) return id;
    final k = keys[int.parse(m[1]!)];
    return k == null ? null : 's#$k:${id.substring(m.end)}';
  }

  static final _sharedId = RegExp(r'^s#([0-9a-f]+):');
  String? _itemIn(String id, Map<String, int> ids) {
    final m = _sharedId.firstMatch(id);
    if (m == null) return id;
    final local = ids[m[1]!];
    return local == null ? null : 's$local:${id.substring(m.end)}';
  }

  Future<Map<String, Object?>> _addonsHere() async {
    final me = activeProfile(s.db);
    final out = <String, Object?>{};
    for (final r in s.sql('SELECT id, addon_key, pos, enabled, added_at FROM me.addon')) {
      String? link;
      try {
        link = await s.readSecret(addonSecretName(me, r['id'] as int));
      } on Object {
        link = null;
      }
      if (link == null) continue;
      out['${r['addon_key']}'] = {'link': link, 'pos': r['pos'], 'enabled': r['enabled'], 'added_at': r['added_at']};
    }
    return out;
  }

  // ── Merging, and putting the result here ───────────────────────────────

  Future<({Map<String, Object?> result, Map<String, Object?> base})> _merge(Map<String, Object?>? base, Map<String, Object?> local, Map<String, Object?> remote) async {
    _applying = true;
    try {
      final prefs = mergeThree(_map(base?['prefs']), _map(local['prefs']), _map(remote['prefs']));
      _putPrefs(_map(local['prefs']), prefs);

      // Live TV sources are only ever added here, never removed by another
      // device: a source removed here stays removed here.
      final skip = {...(jsonDecode(s.pref('sync.skip_sources') ?? '[]') as List).cast<String>()};
      final hereSources = _map(local['sources']);
      for (final k in _map(base?['sources']).keys) {
        if (!hereSources.containsKey(k)) skip.add(k);
      }
      s.setPref('sync.skip_sources', jsonEncode(skip.toList()));
      final sources = {..._map(remote['sources']), ...hereSources};
      await _addSources(hereSources, sources, skip);

      final open = s.openProfile;
      final openKey = _nameKey(open.name);
      final lp = _map(local['profiles']), rp = _map(remote['profiles']), bp = _map(base?['profiles']);
      final profiles = <String, Object?>{};
      final baseProfiles = <String, Object?>{};
      for (final k in {...lp.keys, ...rp.keys}) {
        final l = _map(lp[k]), r = _map(rp[k]), b = _map(bp[k]);
        final meta = <String, Object?>{};
        for (final f in ['name', 'kids', 'avatar', 'locked']) {
          final changedHere = lp.containsKey(k) && _same(l[f]) != _same(b[f]);
          meta[f] = !rp.containsKey(k) || changedHere ? l[f] : r[f];
        }
        if (k == openKey) {
          final tables = <String, Object?>{};
          for (final t in _tables) {
            final stamp = _stamps[t];
            tables[t] = mergeThree(
              _map(_map(b['tables'])[t]),
              _map(_map(l['tables'])[t]),
              _map(_map(r['tables'])[t]),
              localNewer: stamp == null ? null : (x, y) => ((_map(x)[stamp] as num?) ?? 0) > ((_map(y)[stamp] as num?) ?? 0),
            );
          }
          final addons = mergeThree(_map(b['addons']), _map(l['addons']), _map(r['addons']));
          profiles[k] = {...meta, 'tables': tables, 'addons': addons};
          // What could not be put here (an addon that did not answer, a Live
          // TV title whose source is not here yet) is left out of the agreed
          // copy, so the next sync tries again rather than taking it as removed.
          final missedRows = _putTables(_map(l['tables']), tables);
          final missedAddons = await _putAddons(_map(l['addons']), addons);
          baseProfiles[k] = {
            ...meta,
            'tables': {
              for (final e in tables.entries) e.key: {..._map(e.value)}..removeWhere((key, _) => missedRows[e.key]?.contains(key) ?? false),
            },
            'addons': {...addons}..removeWhere((key, _) => missedAddons.contains(key)),
          };
        } else {
          // Another profile's things wait for it to be opened here, and the
          // agreed copy stays as it was, so nothing here counts as removed.
          profiles[k] = {...meta, 'tables': r['tables'] ?? b['tables'], 'addons': r['addons'] ?? b['addons']};
          baseProfiles[k] = {...meta, 'tables': b['tables'], 'addons': b['addons']};
        }
        _putProfile(meta);
      }
      final keys = mergeThree(_map(base?['keys']), _map(local['keys']), _map(remote['keys']));
      await _putKeys(_map(local['keys']), keys);
      final result = {'v': 1, 'prefs': prefs, 'sources': sources, 'profiles': profiles, 'keys': keys};
      return (result: result, base: {'v': 1, 'prefs': prefs, 'sources': sources, 'profiles': baseProfiles, 'keys': keys});
    } finally {
      // Told while still applying, so this does not start another sync.
      s.changed();
      _applying = false;
    }
  }

  void _putPrefs(Map<String, Object?> here, Map<String, Object?> want) {
    for (final e in want.entries) {
      if (_same(here[e.key]) == _same(e.value) || !_globalTravels(e.key, e.value as String?)) continue;
      s.db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [e.key, e.value]);
    }
    for (final k in here.keys) {
      if (!want.containsKey(k)) s.db.execute('DELETE FROM pref WHERE name = ?', [k]);
    }
  }

  Future<void> _addSources(Map<String, Object?> here, Map<String, Object?> all, Set<String> skip) async {
    for (final e in all.entries) {
      if (here.containsKey(e.key) || skip.contains(e.key)) continue;
      final x = _map(e.value);
      final guides = [for (final g in (x['guides'] as List?) ?? const []) '$g'];
      final secret = x['secret'] as String?;
      // Added the way the person would, and filled in the background.
      unawaited(
        Future(() async {
          try {
            switch (x['type']) {
              case 'xtream' when secret != null:
                await s.addXtream('${x['host']}', '${x['username'] ?? ''}', secret, guides: guides);
              case 'm3u':
                await s.addPlaylist('${x['url']}', guides: guides);
              case 'portal' when secret != null:
                await s.addPortal('${x['host']}', secret, guides: guides);
              case 'tuner':
                await s.addTuner('${x['host']}', '${x['name']}', guides: guides);
            }
            vlog.info('account', 'Added a Live TV source from the account');
          } on Object {
            vlog.info('account', 'A Live TV source from the account could not be added');
          }
        }),
      );
      // Not asked for twice while it is being added.
      skip.add(e.key);
    }
  }

  Map<String, Set<String>> _putTables(Map<String, Object?> here, Map<String, Object?> want) {
    final missed = <String, Set<String>>{};
    final ids = {for (final e in _sourceKeys().entries) e.value: e.key};
    for (final t in _tables) {
      final h = _map(here[t]), w = _map(want[t]);
      final cols = {for (final c in s.sql('PRAGMA me.table_info($t)')) c['name'] as String};
      for (final e in w.entries) {
        if (_same(h[e.key]) == _same(e.value)) continue;
        final row = _map(e.value)..removeWhere((k, _) => !cols.contains(k));
        if (_itemTables.contains(t)) {
          final id = _itemIn('${row['item_id']}', ids);
          if (id == null) {
            (missed[t] ??= {}).add(e.key);
            continue;
          }
          row['item_id'] = id;
        }
        if (row.isEmpty) continue;
        try {
          s.db.execute('INSERT OR REPLACE INTO me.$t (${row.keys.join(', ')}) VALUES (${List.filled(row.length, '?').join(', ')})', row.values.toList());
        } on Object {
          // A row this version cannot hold: left out, the rest still comes.
          (missed[t] ??= {}).add(e.key);
        }
      }
      final pk = _keyCols(t);
      for (final e in h.entries) {
        if (w.containsKey(e.key)) continue;
        final row = _map(e.value);
        if (_itemTables.contains(t)) {
          final id = _itemIn('${row['item_id']}', ids);
          if (id == null) continue;
          row['item_id'] = id;
        }
        try {
          s.db.execute('DELETE FROM me.$t WHERE ${pk.map((c) => '$c = ?').join(' AND ')}', [for (final c in pk) row[c]]);
        } on Object {
          // Left as it is.
        }
      }
    }
    return missed;
  }

  Future<Set<String>> _putAddons(Map<String, Object?> here, Map<String, Object?> want) async {
    final missed = <String>{};
    final idOf = {for (final r in s.sql('SELECT id, addon_key FROM me.addon')) '${r['addon_key']}': r['id'] as int};
    for (final e in want.entries) {
      final x = _map(e.value);
      var id = idOf[e.key];
      if (id == null) {
        try {
          id = await s.addAddon('${x['link']}');
        } on Object {
          vlog.info('account', 'An addon from the account could not be added');
          missed.add(e.key);
          continue;
        }
      }
      if (_same(_map(here[e.key])['enabled']) != _same(x['enabled']) || !here.containsKey(e.key)) {
        s.db.execute('UPDATE me.addon SET enabled = ? WHERE id = ?', [x['enabled'] == 0 ? 0 : 1, id]);
      }
      if (x['pos'] is num) s.db.execute('UPDATE me.addon SET pos = ? WHERE id = ?', [(x['pos'] as num).toDouble(), id]);
    }
    for (final e in here.entries) {
      if (want.containsKey(e.key)) continue;
      final id = idOf[e.key];
      if (id != null) {
        try {
          await s.removeAddon(id);
        } on Object {
          // Left as it is.
        }
      }
    }
    return missed;
  }

  void _putProfile(Map<String, Object?> meta) {
    final name = '${meta['name'] ?? ''}'.trim();
    if (name.isEmpty) return;
    var mine = s.profiles().where((x) => _nameKey(x.name) == _nameKey(name)).firstOrNull;
    if (mine == null) {
      // A Kids profile needs the PIN, which never travels: it comes as an ordinary one.
      final id = s.createProfile(name, kids: meta['kids'] == true && s.hasPin) ?? s.createProfile(name);
      if (id == null) return;
      mine = s.profiles().firstWhere((x) => x.id == id);
    }
    final avatar = meta['avatar'] as String?;
    if (_same(s.profileAvatar(mine.id)) != _same(avatar)) s.setProfileAvatar(mine.id, avatar);
    final locked = meta['locked'] == true && s.hasPin;
    if (s.profileLocked(mine.id) != locked) s.setProfileLocked(mine.id, locked);
  }
}
