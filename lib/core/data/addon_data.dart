import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../addons/addon_client.dart';
import '../addons/stremio.dart';
import '../db.dart';
import '../log.dart';
import '../sources/failure.dart';
import '../store.dart';
import 'catalog_data.dart';
import 'profile_data.dart';

/// Tests hand in a fake web client here. Null means the real one.
http.Client? addonHttp;

// One client for every addon, so Home's rows reuse connections instead of
// opening a fresh secure one each.
final _shared = http.Client();
http.Client get _http => addonHttp ?? _shared;

/// The addons every profile starts with, as Nuvio does (the owner's call,
/// 2026-11-05): Stremio's own free list of titles, and subtitles. Neither gives
/// streams. Each is added once, so one that is removed stays removed. With a
/// TMDB key, Vesper Catalog comes first and takes Cinemeta's place in new
/// profiles; a profile that has Cinemeta keeps it. ADR 0016.
const watchStarterAddons = {
  'cinemeta': 'https://v3-cinemeta.strem.io/manifest.json',
  'opensubtitles': 'https://opensubtitles-v3.strem.io/manifest.json',
};

/// Off in tests, so a test adds only the addons it means to.
bool watchStartersOn = true;

/// Where a profile's addon link waits in the OS keystore.
String addonSecretName(int profile, int addon) => 'addon-$profile-$addon';

/// One addon a person added.
class WatchAddon {
  const WatchAddon({required this.id, required this.manifest, required this.enabled, required this.pos});
  final int id;
  final AddonManifest manifest;
  final bool enabled;
  final double pos;
}

String _keyOf(String base) => sha256.convert(utf8.encode(base)).toString();

void _noteBase(String base) {
  if (base == vesperCatalogLink) return;
  vlog.hide([Uri.tryParse(base)?.host]);
  _bases.add(base);
}

// Every addon address read this run, so a link that carries one is never saved.
final _bases = <String>{};

// The same links, by the hash an addon's row keeps. In memory only.
final _links = <String, String>{};

/// True when [url] carries an addon's own address, which can hold a debrid key.
bool holdsAddonLink(String? url) => url != null && _bases.any(url.contains);

/// Addons and their kept replies, per profile. See ADR 0016.
extension AddonData on Store {
  int get _me => activeProfile(db);

  /// Adds the addon at [pasted] and returns its id. The same addon pasted again
  /// returns the first one's id. Throws [AddonFailure] with plain words.
  Future<int> addAddon(String pasted) async {
    if (kidsLocked) throw const AddonFailure(AddonProblem.refused);
    final base = addonBase(pasted);
    if (base == null) throw const AddonFailure(AddonProblem.notAddon);
    _noteBase(base);
    final key = _keyOf(base);
    final have = sql('SELECT id FROM addon WHERE addon_key = ?', [key]).firstOrNull?['id'] as int?;
    if (have != null) return have;
    final me = _me;
    final manifest = await (await _clientFor(base) ?? (throw const AddonFailure(AddonProblem.noCatalogKey))).manifest();
    // The person may have switched profile while the addon answered.
    if (closed || _me != me || kidsLocked) throw const AddonFailure(AddonProblem.refused);
    final raw = jsonEncode(_manifestJson(manifest));
    final pos = (sql('SELECT COALESCE(MAX(pos), 0) + 1 AS p FROM addon').first['p'] as num).toDouble();
    db.execute('INSERT INTO addon (addon_key, manifest, pos, enabled, added_at) VALUES (?, ?, ?, 1, ?)', [key, raw, pos, nowS()]);
    final id = db.lastInsertRowId;
    await writeSecret(addonSecretName(_me, id), base);
    _links[key] = base;
    changed();
    return id;
  }

  /// In the order the person set. Empty for a Kids profile.
  List<WatchAddon> watchAddons({bool enabledOnly = false}) {
    if (kidsMode) return const [];
    return [
      for (final r in sql('SELECT id, manifest, pos, enabled FROM addon ${enabledOnly ? 'WHERE enabled = 1 ' : ''}ORDER BY pos, id'))
        if (AddonManifest.parse(_decode(r['manifest'] as String)) case final m?) WatchAddon(id: r['id'] as int, manifest: m, enabled: r['enabled'] == 1, pos: (r['pos'] as num).toDouble()),
    ];
  }

  void setAddonOn(int id, bool on) {
    db.execute('UPDATE addon SET enabled = ? WHERE id = ?', [on ? 1 : 0, id]);
    changed();
  }

  /// Puts addon [id] at [toIndex] in the list, renumbering every row.
  void moveAddon(int id, int toIndex) {
    final ids = [for (final r in sql('SELECT id FROM addon ORDER BY pos, id')) r['id'] as int]..remove(id);
    ids.insert(toIndex.clamp(0, ids.length), id);
    db.execute('BEGIN');
    try {
      for (final (i, a) in ids.indexed) {
        db.execute('UPDATE addon SET pos = ? WHERE id = ?', [i + 1.0, a]);
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    changed();
  }

  Future<void> removeAddon(int id) async {
    db.execute('DELETE FROM addon_cache WHERE addon_id = ?', [id]);
    db.execute('DELETE FROM addon WHERE id = ?', [id]);
    await writeSecret(addonSecretName(_me, id), null);
    changed();
  }

  /// Asks the addon what it offers now and saves that, so new lists show. Its
  /// kept replies go with the old lists. A failure throws and keeps what was there.
  Future<void> refreshAddon(int id) async {
    final me = _me;
    final c = await addonClient(id);
    if (c == null) throw const AddonFailure(AddonProblem.notAddon);
    final m = await c.manifest();
    if (closed || _me != me) return;
    db.execute('UPDATE addon SET manifest = ? WHERE id = ?', [jsonEncode(_manifestJson(m)), id]);
    db.execute('DELETE FROM addon_cache WHERE addon_id = ?', [id]);
    changed();
  }

  /// Addon [id] with the new link its Configure page handed out (Configure in
  /// Vesper, 2026-11-10): same place in the list, new settings. Its kept
  /// replies go, since they were the old settings' answers.
  Future<void> replaceAddonLink(int id, String pasted) async {
    final base = addonBase(pasted);
    if (base == null) throw const AddonFailure(AddonProblem.notAddon);
    final me = _me;
    final manifest = await (await _clientFor(base) ?? (throw const AddonFailure(AddonProblem.notAddon))).manifest();
    if (closed || _me != me) return;
    final key = _keyOf(base);
    db.execute('UPDATE addon SET addon_key = ?, manifest = ? WHERE id = ?', [key, jsonEncode(_manifestJson(manifest)), id]);
    db.execute('DELETE FROM addon_cache WHERE addon_id = ?', [id]);
    await writeSecret(addonSecretName(_me, id), base);
    _links.removeWhere((_, v) => v == base);
    _links[key] = base;
    changed();
  }

  /// Adds the starter addons this profile has not had yet. Offline, it tries
  /// again next time. Kids profiles get none.
  Future<void> addStarterAddons() async {
    if (!watchStartersOn || kidsMode) return;
    final catalog = await watchCatalogKey() != null;
    final starters = {
      if (catalog) 'vesper-catalog': vesperCatalogLink else 'cinemeta': watchStarterAddons['cinemeta']!,
      for (final e in watchStarterAddons.entries)
        if (e.key != 'cinemeta') e.key: e.value,
    };
    for (final e in starters.entries) {
      final done = 'watch.starter.${e.key}';
      if (watchPref(done) != null) continue;
      final me = _me;
      try {
        final id = await addAddon(e.value);
        // First, so its rows and richer details lead.
        if (e.value == vesperCatalogLink && !closed && _me == me) moveAddon(id, 0);
      } on AddonFailure {
        continue;
      }
      if (!closed && _me == me) setWatchPref(done, '1');
    }
  }

  /// The add-ons whose plays stay out of Continue watching (live sports, channels), by number.
  Set<int> noResumeIds() => {for (final x in (watchPref(noResumePref) ?? '').split(',')) ?int.tryParse(x)};

  void putNoResumeIds(Set<int> ids) => setWatchPref(noResumePref, ids.join(','));

  /// Set by hand here: sent to the phone and the TV at the next sync.
  void setNoResume(int id, bool out) {
    final ids = noResumeIds();
    out ? ids.add(id) : ids.remove(id);
    putNoResumeIds(ids);
    setWatchPref(noResumeChangedPref, '1');
  }

  /// A small setting of this profile's own, such as its recent searches.
  String? watchPref(String name) => sql('SELECT value FROM me.person_pref WHERE name = ?', [name]).firstOrNull?['value'] as String?;

  void setWatchPref(String name, String value) {
    if (watchPref(name) == value) return;
    db.execute('INSERT OR REPLACE INTO me.person_pref (name, value) VALUES (?, ?)', [name, value]);
    changed();
  }

  /// A client for addon [id], or null when its link is gone, as after a backup
  /// is restored on another device.
  Future<AddonClient?> addonClient(int id) async {
    final base = await _linkOf(id);
    if (base == null) return null;
    _noteBase(base);
    return _clientFor(base);
  }

  /// Reads every turned-on addon's link now, one after another, as Movies &
  /// Shows opens, so the first hover's ask for streams doesn't queue at the
  /// keystore. A link read already this run costs nothing; a failure is quiet.
  Future<void> warmAddonLinks() async {
    for (final r in sql('SELECT id FROM addon WHERE enabled = 1 ORDER BY pos, id')) {
      if (closed) return;
      try {
        await _linkOf(r['id'] as int);
      } catch (_) {}
    }
  }

  /// The turned-on addons' web links, in order, each with its kept manifest,
  /// for our movies player's Sources list and subtitles: nothing is asked of
  /// the network, and a link read already this run costs nothing. Vesper
  /// Catalog is left out: it serves no streams.
  Future<List<(String, Object?)>> addonLinks() async => [
    for (final r in sql('SELECT id, manifest FROM addon WHERE enabled = 1 ORDER BY pos, id'))
      if (await _linkOf(r['id'] as int) case final b? when b != vesperCatalogLink) (b, _decode(r['manifest'] as String)),
  ];

  // Addon [id]'s link. The keystore answers one read at a time, each opening
  // and decrypting its whole file, so a page that asks every addon at once
  // would queue on it; a link read once this run is known by the hash the
  // addon's row keeps, which only that link matches.
  Future<String?> _linkOf(int id) async {
    final key = sql('SELECT addon_key FROM addon WHERE id = ?', [id]).firstOrNull?['addon_key'] as String?;
    if (_links[key] case final known?) return known;
    final base = await readSecret(addonSecretName(_me, id));
    if (base != null && key != null && _keyOf(base) == key) _links[key] = base;
    return base;
  }

  // Vesper Catalog is served here, and needs a key; anything else is a web addon.
  Future<AddonClient?> _clientFor(String base) async => base == vesperCatalogLink ? await vesperCatalog(_http) : AddonClient(base, client: _http);

  /// The reply at [path] from addon [id], read by [read]. A kept reply comes back
  /// at once. When it is older than [fresh] the network is asked too, and
  /// [onFresh] hears the newer one. With nothing kept it waits for the network
  /// and throws [AddonFailure] when that fails. [soon] puts the wait ahead of
  /// rows filling in the background, for what a person is looking at.
  /// [newest] is how long to wait for the newer one when the kept is old, before giving the kept: for lists of
  /// live games, where yesterday's say nothing (the owner, 2026-12-26).
  Future<T?> watchFetch<T>(int id, String path, T? Function(Object? json) read, {Duration fresh = const Duration(hours: 6), void Function(T value)? onFresh, bool soon = false, Duration? newest}) async {
    final kept = sql('SELECT body, fetched_at FROM addon_cache WHERE addon_id = ? AND path = ?', [id, path]).firstOrNull;
    if (kept != null) {
      final base = await _linkOf(id);
      if (base != null) _noteBase(base);
      final value = read(await _unpack(kept['body'] as String, base));
      final age = nowS() - (kept['fetched_at'] as int);
      if (age >= fresh.inSeconds) {
        final asked = _refresh(id, path);
        if (newest != null) {
          try {
            final v = read(await asked.timeout(newest));
            if (v != null) return v;
          } catch (_) {}
          return value;
        }
        unawaited(asked.then((json) {
          if (json == null || closed) return;
          final v = read(json);
          if (v != null) onFresh?.call(v);
        }).catchError((_) {}));
      }
      // A kept empty list is asked again: an addon that could not answer
      // (behind a VPN it could not reach, say) must not stay empty for the
      // next half hour (the owner's report, 2026-11-10).
      if (value != null && !(value is List && value.isEmpty)) return value;
    }
    final json = await _refresh(id, path, soon: soon);
    if (json == null) throw const AddonFailure(AddonProblem.notAddon);
    return read(json);
  }

  // Asks the addon and keeps what it says. Null when its link is gone. Nothing
  // is kept when the profile changed or the addon went while it answered.
  Future<Object?> _refresh(int id, String path, {bool soon = false}) async {
    final me = _me;
    final c = await addonClient(id);
    if (c == null) {
      if (await readSecret(addonSecretName(me, id)) == vesperCatalogLink) throw const AddonFailure(AddonProblem.noCatalogKey);
      return null;
    }
    final (json, text) = await c.fetchText(path, soon: soon);
    if (closed || _me != me || sql('SELECT 1 FROM addon WHERE id = ?', [id]).isEmpty) return json;
    // An empty list is not kept, so the next look asks again.
    if (json is Map && json['metas'] is List && (json['metas'] as List).isEmpty) {
      db.execute('DELETE FROM addon_cache WHERE addon_id = ? AND path = ?', [id, path]);
      return json;
    }
    db.execute('INSERT OR REPLACE INTO addon_cache (addon_id, path, body, fetched_at) VALUES (?, ?, ?, ?)', [id, path, _pack(text, c.base), nowS()]);
    return json;
  }

  /// Clears out old replies: searches after a day, everything after 30 days.
  void pruneAddonCache() {
    final now = nowS();
    db.execute("DELETE FROM addon_cache WHERE (path LIKE '%search=%' AND fetched_at < ?) OR fetched_at < ?", [now - 86400, now - 30 * 86400]);
    _dropOldShowPages();
    pruneCatalogMemory();
  }

  // When the way Vesper Catalog builds a show's page changes, the pages kept
  // the old way go once, rather than for up to six hours (2026-11-11: Friends
  // kept 23 episodes after IMDb's 24th was added).
  static const _showPagesVersion = '3';
  void _dropOldShowPages() {
    if (pref('cache.show_pages') == _showPagesVersion) return;
    db.execute("DELETE FROM addon_cache WHERE path LIKE 'meta/series/%'");
    setPref('cache.show_pages', _showPagesVersion);
  }
}

// An addon may put its own address, key and all, into poster links. It is kept
// as this mark and put back from the keystore when read.
const _mark = '{vesper-addon}';

// Some servers write slashes in JSON as "\/", so that spelling goes too.
String _pack(String text, String base) => text.replaceAll(base, _mark).replaceAll(base.replaceAll('/', r'\/'), _mark);

/// Forgets every addon link of profile [profile], for when it is deleted.
Future<void> forgetProfileAddons(int profile) async {
  const vault = FlutterSecureStorage();
  final prefix = 'addon-$profile-';
  for (final k in [...(await vault.readAll()).keys.where((k) => k.startsWith(prefix))]) {
    await vault.delete(key: k);
  }
}

Future<Object?> _unpack(String body, String? base) async {
  if (body.contains(_mark)) {
    if (base == null) return null;
    body = body.replaceAll(_mark, base);
  }
  return body.length > 200 * 1024 ? Isolate.run(() => _decode(body)) : _decode(body);
}

Object? _decode(String s) {
  try {
    return jsonDecode(s);
  } catch (_) {
    return null;
  }
}

// What is kept of a manifest: what it offers, never where it lives.
Map<String, Object?> _manifestJson(AddonManifest m) => {
  'id': m.id,
  'version': m.version,
  'name': m.name,
  'description': m.description,
  'logo': ?m.logo,
  'types': m.types,
  'idPrefixes': ?m.idPrefixes,
  'catalogs': [
    for (final c in m.catalogs)
      {
        'type': c.type,
        'id': c.id,
        'name': c.name,
        'extra': [
          for (final e in c.extra) {'name': e.name, 'isRequired': e.isRequired, 'options': e.options},
        ],
      },
  ],
  'resources': [
    for (final r in m.resources) {'name': r.name, 'types': ?r.types, 'idPrefixes': ?r.idPrefixes},
  ],
  'behaviorHints': {'configurable': m.configurable, 'configurationRequired': m.configurationRequired},
};

/// The add-ons kept out of Continue watching, and whether that changed here since the last sync.
const noResumePref = 'watch.no_resume', noResumeChangedPref = 'watch.no_resume_changed';
