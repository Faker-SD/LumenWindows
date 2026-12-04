import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../addons/addon_client.dart' show addonBase, vesperCatalogLink;
import '../addons/watch_collections.dart' show CollectionSource, WatchCollection, WatchCollections, watchCollectionList, watchCollectionsPref;
import '../addons/watch_rows.dart' show watchRowsPref, watchRowNamesPref;
import '../brain/lumen_picks.dart' show byCard, byName, channelCountry, lumenLeague, lumenSportsPref;
import '../data/addon_data.dart';
import '../data/catalog_data.dart' show CatalogData;
import '../data/profile_data.dart';
import '../data/profile_look_data.dart';
import '../data/title_data.dart' show tmdbKeyName;
import '../data/tracking_data.dart' show mdbListKeyName;
import '../data/watch_look_data.dart';
import '../db.dart' show activeProfile;
import '../log.dart';
import '../store.dart';
import 'vesper_account.dart';
import 'vesper_sync.dart' show SyncState, syncState;

part 'lumen_movies.dart';
part 'lumen_pins.dart';
part 'lumen_profiles.dart';
part 'lumen_take.dart';

// The Lumen account on the PC (the owner's ask, 2026-12-01): the same Live TV
// lists, addons, Library and Continue watching as Lumen on the TV, the phone
// and the iPad, both ways, as they keep them. The account is Lumen's own
// Supabase project and its table lumen_state, a row per part. The lists hold
// the provider logins, so they travel locked with the owner's sync code
// (AES-GCM, the key from PBKDF2), exactly as the TV and the phone lock them;
// the server never reads them.
//
// How a part is merged: this PC's change since the last sync (added, taken
// off, changed) goes onto the account's copy; everything else is the
// account's. So what the PC can't show (a TV's "Up next" with no length) is
// never taken away from the others.

/// The sync code, kept in the keystore only.
const lumenCodeSecret = 'lumen-sync-code';
const _listsBaseSecret = 'lumen-base-lists';
const _listsPlainSecret = 'lumen-lists-plain';

class LumenSync {
  LumenSync._(this.s);
  final Store s;
  static LumenSync? _one;

  static LumenSync start(Store s) {
    final one = _one ??= LumenSync._(s);
    one._begin();
    return one;
  }

  static LumenSync? get running => _one;

  Timer? _soon;
  // every two minutes, as the phone (kept so it lives as long as this does)
  // ignore: unused_field
  Timer? _every;
  Future<void>? _now;
  bool _applying = false;

  void _begin() {
    s.addListener(_moved);
    _every = Timer.periodic(const Duration(minutes: 2), (_) => syncNow());
    _soon = Timer(const Duration(seconds: 6), syncNow);
  }

  void _moved() {
    if (_applying || s.closed || s.accountNow == null) return;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 45), syncNow);
  }

  Future<void> syncNow() => _now ??= _run().whenComplete(() => _now = null);

  File get _baseFile => File(p.join(p.dirname(s.dbPath), 'lumen_base.json'));

  Map<String, Object?> _readBase(String user) {
    try {
      final j = jsonDecode(_baseFile.readAsStringSync());
      if (j is Map && j['user'] == user && j['parts'] is Map) return {for (final e in (j['parts'] as Map).entries) '${e.key}': e.value};
    } on Object {
      // none yet
    }
    return {};
  }

  void _writeBase(String user, Map<String, Object?> parts) {
    try {
      _baseFile.writeAsStringSync(jsonEncode({'user': user, 'parts': parts}));
    } on Object {
      // Without it the next sync puts both together again: nothing is lost.
    }
  }

  String get _device {
    final have = s.pref('lumen.device');
    if (have != null && have.isNotEmpty) return have;
    final r = Random.secure();
    final id = 'pc${DateTime.now().microsecondsSinceEpoch}${r.nextInt(1 << 30)}';
    s.setPref('lumen.device', id);
    return id;
  }

  Map<String, String> _head(AccountSession a) => {'apikey': s.syncKey, 'Authorization': 'Bearer ${a.access}', 'Content-Type': 'application/json'};

  Future<void> _run() async {
    if (s.closed) return;
    final a = await s.freshSession();
    if (a == null) return;
    syncState.value = SyncState(at: syncState.value.at, busy: true);
    String? said;
    try {
      final res = await http
          .get(Uri.parse('${s.syncUrl}/rest/v1/lumen_state?select=key,value&key=not.like.snap:*'), headers: _head(a))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode >= 300) throw 'The Lumen server answered ${res.statusCode}.';
      final remote = <String, Object?>{for (final x in jsonDecode(utf8.decode(res.bodyBytes)) as List) '${x['key']}': x['value']};
      final base = _readBase(a.user);
      final up = <Map<String, Object?>>[
        {'key': 'device:$_device', 'value': {'name': 'Windows PC', 'kind': 'pc', 'at': DateTime.now().millisecondsSinceEpoch}},
      ];
      final newBase = <String, Object?>{};
      _applying = true;
      try {
        if (!kidsModeOf(s)) {
          await _part('addons', remote, base, newBase, up, _addonsHere, _addonKey, _putAddons, strings: true);
          // Library's titles as objects, as the TV keeps them (the TV and the phone read either)
          await _part('library', remote, base, newBase, up, _libraryHere, (x) => '${_obj(x)['id']}', _putLibrary);
          await _part('progress', remote, base, newBase, up, _progressHere, (x) => '${_obj(x)['meta']}', _putProgress, strings: true, newer: _newer);
        }
        said = await _lists(remote, up);
        await _keys(remote['prefs']);
        // pins made here go to the phone and the TV, then the account's (with them) are read as always
        if (_pinsUp(remote['sports']) case final sports?) {
          up.add({'key': 'sports', 'value': sports});
          remote['sports'] = sports;
        }
        _sports(remote['sports']);
        _profiles(remote['profiles'], up);
        // Movies' Home as arranged here, on the account when it changed here (the owner, 2026-12-02)
        final theirPrefs = remote['prefs'] is Map ? remote['prefs'] as Map : const {};
        // "The same on all my devices": the others' order and looks here first, then this PC's changes up
        await _takeLooks(theirPrefs);
        final looks = _looksUp();
        final moved = _mirror ? await _moviesUp(theirPrefs) : null;
        if (moved != null || looks != null) up.add({'key': 'prefs', 'value': {...(moved ?? {for (final e in theirPrefs.entries) '${e.key}': e.value}), ...?looks}});
        // and this PC's things as they are now, for "Sync from…" on the phone and the TV
        final now = {...remote, for (final x in up) '${x['key']}': x['value']};
        up.add({
          'key': 'snap:$_device',
          'value': {
            'name': 'Windows PC',
            'kind': 'pc',
            'at': DateTime.now().millisecondsSinceEpoch,
            'parts': {
              for (final k in const ['addons', 'library', 'progress', 'sports'])
                if (now[k] != null) k: now[k],
              'prefs': await _moviesUp(theirPrefs, always: true) ?? theirPrefs,
            },
            if (now['lists'] is Map) 'lists': now['lists'],
          },
        });
      } finally {
        s.changed();
        _applying = false;
      }
      final w = await http
          .post(Uri.parse('${s.syncUrl}/rest/v1/lumen_state?on_conflict=user_id,key'),
              headers: {..._head(a), 'Prefer': 'resolution=merge-duplicates,return=minimal'},
              body: jsonEncode([for (final x in up) {...x, 'updated_at': DateTime.now().toUtc().toIso8601String()}]))
          .timeout(const Duration(seconds: 30));
      if (w.statusCode >= 300) throw 'The Lumen server didn\'t keep the changes (${w.statusCode}).';
      // only once the account has them
      _writeBase(a.user, newBase);
      syncState.value = SyncState(at: DateTime.now(), problem: said);
      vlog.info('account', 'Synced with Lumen');
    } on Object catch (e) {
      syncState.value = SyncState(at: syncState.value.at, problem: e is String ? e : 'Syncing with Lumen didn\'t finish. It tries again soon.');
      vlog.info('account', 'Lumen sync did not finish (${e.runtimeType})');
    }
  }

  // ── One part, both ways ────────────────────────────────────────────────

  static Map<String, Object?> _obj(Object? x) {
    if (x is Map) return {for (final e in x.entries) '${e.key}': e.value};
    if (x is String) {
      try {
        final j = jsonDecode(x);
        if (j is Map) return {for (final e in j.entries) '${e.key}': e.value};
      } on Object {
        // not JSON
      }
    }
    return {};
  }

  static String _same(Object? v) => jsonEncode(v);

  static bool _newer(Object? mine, Object? theirs) => ((_obj(mine)['at'] as num?) ?? 0) > ((_obj(theirs)['at'] as num?) ?? 0);

  /// This PC's change since the last sync onto the account's copy, then the
  /// result put here. [here] is what the PC has now, by key, in Lumen's form.
  // The phone's and the TV's sports part, taken as it is (this PC does not change it yet): each
  // competition's own order of channels ("Your pick"), pinned channels and channels taken off,
  // for the games' feeds (brain/lumen_picks.dart).
  void _sports(Object? v) {
    Object? m = v;
    if (m is String) {
      try {
        m = jsonDecode(m);
      } catch (_) {
        return;
      }
    }
    if (m is! Map) return;
    final keep = {
      for (final e in m.entries)
        if ('${e.key}'.startsWith('sports_order:') || e.key == 'sports_pins' || e.key == 'sports_blocked') '${e.key}': e.value,
    };
    final text = jsonEncode(keep);
    if (s.pref(lumenSportsPref) != text) s.setPref(lumenSportsPref, text);
  }

  Future<void> _part(
    String name,
    Map<String, Object?> remote,
    Map<String, Object?> base,
    Map<String, Object?> newBase,
    List<Map<String, Object?>> up,
    Future<Map<String, Object?>> Function() here,
    String Function(Object?) keyOf,
    Future<void> Function(Map<String, Object?> want, Map<String, Object?> have) put, {
    bool strings = false,
    bool Function(Object?, Object?)? newer,
  }) async {
    final theirsList = remote[name] is List ? remote[name] as List : null;
    final theirs = <String, Object?>{for (final x in theirsList ?? const []) keyOf(x): x};
    final mine = await here();
    final last = base[name] is Map ? {for (final e in (base[name] as Map).entries) '${e.key}': e.value} : null;
    final result = <String, Object?>{...theirs};
    if (theirsList == null) {
      result.addAll(mine);
    } else if (last == null) {
      // the first sync here: both put together, nothing taken away
      for (final e in mine.entries) {
        if (!result.containsKey(e.key) || (newer?.call(e.value, result[e.key]) ?? false)) result[e.key] = e.value;
      }
    } else {
      for (final k in last.keys) {
        if (!mine.containsKey(k)) result.remove(k); // taken off here
      }
      for (final e in mine.entries) {
        final changedHere = !last.containsKey(e.key) || _same(_obj(last[e.key])) != _same(_obj(e.value));
        if (!changedHere) continue;
        if (!result.containsKey(e.key) || newer == null || newer(e.value, result[e.key])) result[e.key] = e.value;
      }
    }
    await put(result, mine);
    final after = await here();
    newBase[name] = after;
    Object? out(Object? x) => strings ? (x is String ? x : jsonEncode(_obj(x))) : (x is String ? _obj(x) : x);
    final value = [for (final v in result.values) out(v)];
    if (theirsList == null || _same(value) != _same(theirsList)) up.add({'key': name, 'value': value});
  }

  // ── Addons: the manifest's address, as Lumen keeps them ─────────────────

  static String _addonKey(Object? x) => addonBase('$x') ?? '$x';

  Future<Map<String, Object?>> _addonsHere() async {
    final me = activeProfile(s.db);
    final out = <String, Object?>{};
    for (final r in s.sql('SELECT id FROM me.addon ORDER BY pos, id')) {
      String? link;
      try {
        link = await s.readSecret(addonSecretName(me, r['id'] as int));
      } on Object {
        link = null;
      }
      if (link == null || link == vesperCatalogLink) continue;
      out[link] = '$link/manifest.json';
    }
    return out;
  }

  Future<void> _putAddons(Map<String, Object?> want, Map<String, Object?> have) async {
    final me = activeProfile(s.db);
    final ids = <String, int>{};
    for (final r in s.sql('SELECT id FROM me.addon')) {
      final link = await s.readSecret(addonSecretName(me, r['id'] as int));
      if (link != null) ids[link] = r['id'] as int;
    }
    for (final e in want.entries) {
      if (have.containsKey(e.key)) continue;
      try {
        await s.addAddon('${e.value}');
      } on Object {
        vlog.info('account', 'An addon from Lumen could not be added');
      }
    }
    for (final k in have.keys) {
      if (want.containsKey(k) || ids[k] == null) continue;
      await s.removeAddon(ids[k]!);
    }
  }

  // ── Library ─────────────────────────────────────────────────────────────

  Future<Map<String, Object?>> _libraryHere() async => {
    for (final r in s.sql('SELECT * FROM me.watch_library ORDER BY added_at DESC'))
      '${r['id']}': {
        'id': r['id'],
        'type': r['type'],
        'name': r['name'],
        if (r['poster'] != null) 'poster': r['poster'],
        if (r['background'] != null) 'background': r['background'],
        if (r['release_info'] != null) 'releaseInfo': r['release_info'],
      },
  };

  Future<void> _putLibrary(Map<String, Object?> want, Map<String, Object?> have) async {
    var at = DateTime.now().millisecondsSinceEpoch;
    for (final e in want.entries) {
      if (have.containsKey(e.key)) continue;
      final x = _obj(e.value);
      if ('${x['id'] ?? ''}'.isEmpty) continue;
      s.db.execute('INSERT OR REPLACE INTO me.watch_library (type, id, name, poster, background, release_info, added_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
          ['${x['type'] ?? 'movie'}', '${x['id']}', '${x['name'] ?? ''}', x['poster'], x['background'], x['releaseInfo'], at--]);
    }
    for (final k in have.keys) {
      if (!want.containsKey(k)) s.db.execute('DELETE FROM me.watch_library WHERE id = ?', [k]);
    }
  }

  // ── Continue watching: one place per title, as Lumen keeps it ──────────

  Future<Map<String, Object?>> _progressHere() async {
    final out = <String, Object?>{};
    for (final r in s.sql('SELECT * FROM me.watch_progress ORDER BY at DESC')) {
      final id = '${r['id']}';
      if (out.containsKey(id)) continue;
      final pos = (r['pos_ms'] as num).toInt(), len = (r['len_ms'] as num).toInt();
      // finished (or marked watched): not in Continue watching
      if (len > 0 && pos >= len * 0.92) {
        out[id] = null;
        continue;
      }
      out[id] = jsonEncode({
        'type': r['type'],
        'meta': id,
        'video': r['video_id'],
        'name': r['name'],
        'what': r['label'] ?? '',
        'poster': r['poster'] ?? '',
        'pos': pos,
        'dur': len,
        'at': r['at'],
      });
    }
    out.removeWhere((_, v) => v == null);
    return out;
  }

  Future<void> _putProgress(Map<String, Object?> want, Map<String, Object?> have) async {
    for (final e in want.entries) {
      if (_same(_obj(have[e.key])) == _same(_obj(e.value))) continue;
      final x = _obj(e.value);
      final dur = (x['dur'] as num?)?.toInt() ?? 0, pos = (x['pos'] as num?)?.toInt() ?? 0;
      // "Up next" from the TV (no length yet): left on the account, not shown here
      if (dur <= 0 || '${x['video'] ?? ''}'.isEmpty) continue;
      s.db.execute(
        'INSERT OR REPLACE INTO me.watch_progress (type, id, video_id, pos_ms, len_ms, name, poster, background, label, pick, at) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?, NULL, ?)',
        ['${x['type'] ?? 'movie'}', e.key, '${x['video']}', pos, dur, '${x['name'] ?? ''}', x['poster'], x['what'], (x['at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch],
      );
    }
    for (final k in have.keys) {
      // taken off Continue watching elsewhere: its unfinished places go, its watched marks stay
      if (!want.containsKey(k)) s.db.execute('DELETE FROM me.watch_progress WHERE id = ? AND pos_ms < len_ms * 0.92', [k]);
    }
  }

  // ── The Live TV lists, locked with the sync code ────────────────────────

  static final _gcm = AesGcm.with256bits();

  static Future<SecretKey> _keyFor(String code, List<int> salt) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 120000, bits: 256).deriveKeyFromPassword(password: code, nonce: salt);

  static Future<Map<String, String>> _lock(String plain, String code) async {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final box = await _gcm.encrypt(utf8.encode(plain), secretKey: await _keyFor(code, salt));
    // the tag after the text, as Java's AES/GCM keeps it
    return {'v': '1', 'salt': base64.encode(salt), 'iv': base64.encode(box.nonce), 'data': base64.encode([...box.cipherText, ...box.mac.bytes])};
  }

  static Future<String?> _unlock(Map j, String code) async {
    try {
      final all = base64.decode('${j['data']}');
      final box = SecretBox(all.sublist(0, all.length - 16), nonce: base64.decode('${j['iv']}'), mac: Mac(all.sublist(all.length - 16)));
      return utf8.decode(await _gcm.decrypt(box, secretKey: await _keyFor(code, base64.decode('${j['salt']}'))));
    } on Object {
      return null;
    }
  }

  static String _trim(String u) => u.trim().replaceAll(RegExp(r'/+$'), '');
  static String _listKey(Map l) => '${_trim('${l['url'] ?? ''}')}|${l['user'] ?? ''}';

  Future<Map<String, Map<String, Object?>>> _listsHere() async {
    final out = <String, Map<String, Object?>>{};
    for (final r in s.sql("SELECT * FROM source WHERE type IN ('xtream', 'm3u')")) {
      final xt = r['type'] == 'xtream';
      String pass = '';
      if (xt) {
        try {
          pass = await s.readSecret('source-${r['id']}') ?? '';
        } on Object {
          pass = '';
        }
      }
      final guide = s.sql('SELECT url FROM source_guide WHERE source_id = ? ORDER BY id LIMIT 1', [r['id']]).firstOrNull?['url'];
      final l = <String, Object?>{
        'name': '${r['name'] ?? ''}',
        'kind': xt ? 'xtream' : 'm3u',
        'url': _trim('${xt ? r['host'] : r['url']}'),
        'user': xt ? '${r['username'] ?? ''}' : '',
        'pass': pass,
        'epg': '${guide ?? ''}',
      };
      out[_listKey(l)] = l;
    }
    return out;
  }

  /// Null when done, else what to tell the person.
  Future<String?> _lists(Map<String, Object?> remote, List<Map<String, Object?>> up) async {
    final code = (await s.readSecret(lumenCodeSecret))?.trim() ?? '';
    final locked = remote['lists'];
    if (code.length < 6) return locked is Map ? 'Your Live TV lists are on your Lumen account, locked: type your sync code in Account.' : null;
    List? theirs;
    if (locked is Map) {
      final seen = '${locked['iv']}${locked['data']}';
      var plain = s.pref('lumen.lists_seen') == seen ? await s.readSecret(_listsPlainSecret) : null;
      plain ??= await _unlock(locked, code);
      if (plain == null) return 'Your lists on the Lumen account are locked with another sync code. Type the same code as on your TV or phone.';
      s.setPref('lumen.lists_seen', seen);
      await s.writeSecret(_listsPlainSecret, plain);
      theirs = jsonDecode(plain) as List;
    }
    final mine = await _listsHere();
    Map<String, Object?>? last;
    try {
      final b = await s.readSecret(_listsBaseSecret);
      if (b != null) last = {for (final e in (jsonDecode(b) as Map).entries) '${e.key}': e.value};
    } on Object {
      last = null;
    }
    final result = <String, Object?>{for (final x in theirs ?? const []) if (x is Map) _listKey(x): x};
    if (theirs == null || last == null) {
      for (final e in mine.entries) {
        result.putIfAbsent(e.key, () => e.value);
      }
    } else {
      for (final k in last.keys) {
        if (!mine.containsKey(k)) result.remove(k);
      }
      for (final e in mine.entries) {
        if (!last.containsKey(e.key) || _same(last[e.key]) != _same(e.value)) result[e.key] = e.value;
      }
    }
    // here: the lists added elsewhere are added (and read in the background), those taken off go
    for (final e in result.entries) {
      if (mine.containsKey(e.key)) continue;
      final l = _obj(e.value);
      final guides = ['${l['epg'] ?? ''}'].where((g) => g.startsWith('http')).toList();
      unawaited(Future(() async {
        try {
          if (l['kind'] == 'xtream') {
            await s.addXtream('${l['url']}', '${l['user'] ?? ''}', '${l['pass'] ?? ''}', guides: guides);
          } else {
            await s.addPlaylist('${l['url']}', guides: guides);
          }
          vlog.info('account', 'Added a Live TV list from Lumen');
        } on Object {
          vlog.info('account', 'A Live TV list from Lumen could not be added');
        }
      }));
    }
    for (final k in mine.keys) {
      if (result.containsKey(k)) continue;
      for (final r in s.sql("SELECT id, type, host, url, username FROM source WHERE type IN ('xtream', 'm3u')")) {
        final key = '${_trim('${r['type'] == 'xtream' ? r['host'] : r['url']}')}|${r['type'] == 'xtream' ? r['username'] ?? '' : ''}';
        if (key == k) await s.removeSource(r['id'] as int);
      }
    }
    final value = result.values.toList();
    if (theirs == null || _same(value) != _same(theirs)) {
      final plain = jsonEncode(value);
      final box = await _lock(plain, code);
      up.add({'key': 'lists', 'value': box});
      s.setPref('lumen.lists_seen', '${box['iv']}${box['data']}');
      await s.writeSecret(_listsPlainSecret, plain);
    }
    await s.writeSecret(_listsBaseSecret, jsonEncode(result));
    return null;
  }

  // ── Keys the TV and the phone set: TMDB and MDBList, taken when this PC has none ──

  Future<void> _keys(Object? prefs) async {
    if (prefs is! Map) return;
    // Home's order and the collections: this PC's own with "The same on all my devices" off
    if (_mirror || _takingAll) _homeParts(prefs);
    for (final (from, to) in [('tmdb_key', tmdbKeyName), ('mdblist_key', mdbListKeyName)]) {
      final v = '${prefs[from] ?? ''}'.trim();
      if (v.isEmpty) continue;
      try {
        final have = (await s.readSecret(to))?.trim() ?? '';
        if (have.isEmpty) await s.writeSecret(to, v);
      } on Object {
        // left as it is
      }
    }
    await _catalogHere();
  }
}

extension on LumenSync {
  // The TMDB lists the collections read come through Vesper Catalog, which needs a TMDB key: once the
  // account brought one, it's put in, first (the owner's collections didn't show, 2026-12-02). The
  // account's addons never list it, so syncing leaves it be.
  Future<void> _catalogHere() async {
    if (s.kidsMode || await s.watchCatalogKey() == null) return;
    final me = activeProfile(s.db);
    for (final r in s.sql('SELECT id FROM me.addon')) {
      if (await s.readSecret(addonSecretName(me, r['id'] as int)) == vesperCatalogLink) return;
    }
    try {
      final id = await s.addAddon(vesperCatalogLink);
      s.moveAddon(id, 0);
      vlog.info('account', 'Vesper Catalog added, for the collections\' TMDB lists');
    } on Object {
      vlog.info('account', 'Vesper Catalog could not be added');
    }
  }

  // The phone's and the TV's Home (the owner's ask, 2026-12-02): its rows' order, the ones off, their names,
  // and Movies' collections, which Home's rows can be. Taken as they are; the collections replace this PC's
  // only when the phone's or the TV's changed, so one made here stays until then.
  void _homeParts(Map prefs) {
    if (s.kidsMode) return;
    List<String> list(Object? v) {
      if (v is String) {
        try {
          v = jsonDecode(v);
        } on Object {
          return const [];
        }
      }
      return v is List ? [for (final x in v) '$x'] : const [];
    }

    Object? names = prefs['home_row_names'];
    if (names is String) {
      try {
        names = jsonDecode(names);
      } on Object {
        names = null;
      }
    }
    final home = jsonEncode({'order': list(prefs['home_order']), 'off': list(prefs['home_off']), 'names': names is Map ? names : const {}});
    if (s.pref(lumenHomePref) != home) s.setPref(lumenHomePref, home);
    final cols = prefs['collections'];
    final raw = cols is String ? cols : (cols is List ? jsonEncode(cols) : null);
    if (raw == null || raw.trim().isEmpty || raw.trim() == '[]') return;
    if (s.pref('lumen.collections_seen') == raw) return;
    try {
      if (watchCollectionList(jsonDecode(raw)) == null) return;
    } on Object {
      return;
    }
    s.setWatchPref(watchCollectionsPref, raw);
    s.setPref('lumen.collections_seen', raw);
  }
}

/// Where the phone's and the TV's Home layout is kept on this PC, as JSON: order, off, names.
const lumenHomePref = 'lumen.home';

/// Kids profiles keep their own things (as Vesper's own sync did).
@visibleForTesting
bool kidsModeOf(Store s) => s.kidsMode;
