import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'addon_data.dart' show AddonData;

import '../log.dart';
import '../sources/stremio.dart';
import '../store.dart';

/// The keystore entry holding the added addons' addresses, as a JSON list.
/// An address often carries a key or a whole configuration, so it is never
/// put in SQLite, logs or backups.
const addonsKeyName = 'stremio-addons';

/// One added addon, with what it said it offers.
class Addon {
  const Addon(this.base, this.manifest);
  final String base;
  final AddonManifest manifest;
  StremioClient get client => StremioClient(base);

  /// Its own id, which is no secret, to keep it turned off by in the database.
  String get key => manifest.id.isEmpty ? manifest.name : manifest.id;
}

/// A stream with the addon it came from, for the stream list.
typedef FoundStream = ({AddonStream stream, String addon});

const _offPref = 'addons.off';

/// Whether any addon is added, so the screen is known before the keystore answers. No secret.
const addonsHavePref = 'addons.has';
const providerTitlesPref = 'addons.provider';

/// Movies or series, for a catalog type. Anime and other kinds go with series,
/// films of any kind with movies; types like channels or TV are left out.
String? kindOf(String type) {
  final t = type.toLowerCase();
  if (t.contains('movie') || t == 'film') return 'movie';
  if (t.contains('series') || t.contains('anime') || t == 'show') return 'series';
  return null;
}

/// Bumped whenever an addon is added or removed, so Movies and Series redraw.
final addonsChanged = ValueNotifier(0);

List<Addon>? _addons;
List<String>? _basesKnown;

// First pages of catalogs, kept for the session so shelves and tiles share them.
final _pages = <String, Future<List<AddonItem>>>{};

// Details already read this session, so a hover card and the page share them.
final _metas = <String, Future<AddonItem?>>{};
Future<List<Addon>>? _reading;

// Keeps an addon's host and its long configuration parts out of the log.
void _hide(String base) {
  final u = Uri.tryParse(base);
  if (u != null) vlog.hide([u.host, ...u.pathSegments.where((x) => x.length > 16)]);
}

extension OurAddons on Store {
  // In this build the addons are Movies & Shows' own (addon_data.dart), so
  // the player asks there rather than keeping a list of its own.
  Future<List<String>?> _tryBases() async {
    try {
      return [for (final (b, _) in await addonLinks()) b];
    } on Object {
      return null;
    }
  }

  /// The added addresses, read from the keystore once and then kept. A read
  /// that fails is tried again and never taken for "no addons": that would
  /// put the provider's films back, and a save after it would lose the list.
  Future<List<String>> _bases() async => (await _basesOrNull()) ?? const [];

  Future<List<String>?> _basesOrNull() async {
    if (_basesKnown != null) return _basesKnown;
    var got = await _tryBases();
    got ??= await _tryBases();
    if (got == null) vlog.info('addons', 'The keystore did not answer for the addons');
    return _basesKnown = got;
  }

  Future<void> _keepBases(List<String> list) async {
    _basesKnown = list;
    await writeSecret(addonsKeyName, list.isEmpty ? null : jsonEncode(list));
  }

  /// The added addons, each manifest read once a session. One that does not
  /// answer is left out until next time, and the log says which by name.
  Future<List<Addon>> addons() {
    if (_addons != null) return Future.value(_addons);
    // Movies & Shows keeps each addon's manifest, so none is asked for again;
    // one it could not read is asked of the addon itself.
    return _reading ??= () async {
      final found = <Addon?>[];
      try {
        for (final (b, j) in await addonLinks()) {
          _hide(b);
          found.add(
            j is Map
                ? Addon(b, AddonManifest.read(j))
                : await StremioClient(b).manifest().then<Addon?>((m) => Addon(b, m)).catchError((Object e) {
                    vlog.info('addons', 'An addon did not answer: $e');
                    return null;
                  }),
          );
        }
      } on Object catch (e) {
        vlog.info('addons', 'The addons could not be read: $e');
      }
      _reading = null;
      return _addons = [for (final a in found) ?a];
    }();
  }

  /// Whether any addon was added, from the keystore alone, so Movies and
  /// Series know which screen to show without waiting for the network.
  Future<bool> hasAddons() async {
    final known = await _basesOrNull();
    if (known == null) return addonsKnown;
    final has = known.isNotEmpty;
    if (addonsKnown != has) setPref(addonsHavePref, has ? '1' : '0');
    return has;
  }

  /// Whether addons were added, as last known, read at once so Movies and
  /// Series never show the provider's titles for a moment first.
  bool get addonsKnown => pref(addonsHavePref) == '1';

  /// The owner's choice, in Vesper Add On, to see the provider's films and
  /// series on Movies and Series even with addons added. Off at first.
  bool get providerTitles => pref(providerTitlesPref) == '1';
  set providerTitles(bool v) => setPref(providerTitlesPref, v ? '1' : '0');

  /// The added addresses, answering or not, so one that stopped can still be removed.
  Future<List<String>> addonAddresses() => _bases();

  /// Asks every addon again, as when one did not answer earlier.
  void forgetAddons() => _addons = null;

  /// Checks [raw] answers as an addon and keeps it. Null when it worked, else what went wrong.
  Future<String?> saveAddon(String raw) async {
    final base = addonBase(raw);
    if (base == null) return 'That is not an addon address. Copy the one that ends in manifest.json.';
    final bases = await _basesOrNull();
    if (bases == null) return 'Windows\' keystore did not answer. Try again in a moment.';
    if (bases.contains(base)) return 'That addon is already added.';
    final AddonManifest m;
    try {
      m = await StremioClient(base).manifest();
    } on AddonFailure catch (e) {
      return '$e Check the address and try again.';
    }
    _hide(base);
    await _keepBases([...bases, base]);
    _addons = [...?_addons, Addon(base, m)];
    setPref(addonsHavePref, '1');
    addonsChanged.value++;
    vlog.info('addons', 'Added ${m.name}');
    return null;
  }

  Future<void> removeAddon(String base) async {
    final now = await _basesOrNull();
    if (now == null) return;
    final rest = now.where((b) => b != base).toList();
    await _keepBases(rest);
    _addons = _addons?.where((a) => a.base != base).toList();
    if (rest.isEmpty) setPref(addonsHavePref, '0');
    addonsChanged.value++;
  }

  /// Puts [base] at [to] in the order, which is the order of shelves and streams.
  Future<void> moveAddon(String base, int to) async {
    final list = [...?await _basesOrNull()];
    if (!list.remove(base)) return;
    list.insert(to.clamp(0, list.length), base);
    await _keepBases(list);
    final now = _addons;
    if (now != null) _addons = [for (final b in list) ...now.where((a) => a.base == b)];
    addonsChanged.value++;
  }

  /// One page of [c] from [a]. First pages are kept for the session; a
  /// failed one is asked again next time.
  Future<List<AddonItem>> addonCatalog(Addon a, AddonCatalog c, {int skip = 0, String? search, String? genre}) {
    final g = genre ?? (c.needsGenre && c.genres.isNotEmpty ? c.genres.first : null);
    Future<List<AddonItem>> ask() => a.client.catalog(c, skip: skip, search: search, genre: g).catchError((Object e) {
      vlog.info('addons', '${a.manifest.name}, ${c.name}: $e');
      return const <AddonItem>[];
    });
    if (skip > 0 || (search ?? '').isNotEmpty) return ask();
    final key = '${a.base}|${c.type}|${c.id}|$g';
    final f = _pages[key] ??= ask().then((l) {
      if (l.isEmpty) _pages.remove(key);
      return l;
    });
    return f;
  }

  /// Every addon's catalogs whose type fits [kind], in the addons' order.
  Future<List<(Addon, AddonCatalog)>> addonCatalogs(String kind) async {
    // An addon added twice, or a list named twice in a manifest, shows once.
    final seen = <String>{};
    return [
      for (final a in await addons())
        if (addonOn(a))
          for (final c in a.manifest.catalogs)
            if (kindOf(c.type) == kind && seen.add('${a.key}|${c.type}|${c.id}')) (a, c),
    ];
  }

  /// An addon turned off in Settings keeps its address but shows nothing.
  bool addonOn(Addon a) => !(pref(_offPref) ?? '').split('\n').contains(a.key);

  void setAddonOn(Addon a, bool on) {
    final off = (pref(_offPref) ?? '').split('\n').where((x) => x.isNotEmpty).toSet();
    final k = a.key;
    if (on) {
      off.remove(k);
    } else {
      off.add(k);
    }
    setPref(_offPref, off.join('\n'));
    addonsChanged.value++;
  }

  /// Reads [a]'s manifest again, as after changing its configuration.
  Future<String?> refreshAddon(Addon a) async {
    try {
      final m = await a.client.manifest();
      _addons = [for (final x in _addons ?? const <Addon>[]) x.base == a.base ? Addon(a.base, m) : x];
      _pages.removeWhere((k, _) => k.startsWith('${a.base}|'));
      addonsChanged.value++;
      return null;
    } on AddonFailure catch (e) {
      return '$e';
    }
  }

  /// A title's details and episodes: from the first addon that offers them
  /// for its id, else from Cinemeta for an IMDb id, else what the catalog gave.
  Future<AddonItem?> addonMeta(String type, String id) {
    final key = '$type|$id';
    return _metas[key] ??= _askMeta(type, id).then((m) {
      if (m == null) _metas.remove(key);
      return m;
    });
  }

  Future<AddonItem?> _askMeta(String type, String id) async {
    final asks = [for (final a in await addons()) if (addonOn(a) && a.manifest.gives('meta', type, id)) a.client, if (id.startsWith('tt')) StremioClient(cinemeta)];
    for (final c in asks) {
      try {
        final m = await c.meta(type, id);
        if (m != null && m.name.isNotEmpty) return m;
      } on AddonFailure catch (e) {
        vlog.info('addons', 'No details for a title: $e');
      }
    }
    return null;
  }

  /// Every stream the addons have for [id], asked all at once; each addon's
  /// streams arrive on [onSome] as they come, in the addons' order.
  Future<void> addonStreams(String type, String id, void Function(List<List<FoundStream>> byAddon) onSome) async {
    final list = [for (final a in await addons()) if (addonOn(a) && a.manifest.gives('stream', type, id)) a];
    final got = List<List<FoundStream>>.filled(list.length, const []);
    await Future.wait([
      for (final (i, a) in list.indexed)
        a.client.streams(type, id, a.manifest.name).then((s) {
          got[i] = [for (final x in s) (stream: x, addon: a.manifest.name)];
          onSome(got);
        }).catchError((Object e) {
          vlog.info('addons', '${a.manifest.name} gave no streams: $e');
        }),
    ]);
  }
}
