import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../db.dart';
import '../log.dart';
import '../sources/api_football.dart';
import '../store.dart';

const apiFootballKeyName = 'apifootball-key';

// A squad changes little in a week; a team not found is asked again after one too.
const _squadKeepS = 7 * 86400;

// Kept under the free plan's 100 a day, so the key is never cut off mid-match.
const _perDay = 90;

// Teams and their squads, read once from disk and kept there.
Map<String, ({int at, List<SquadPlayer> players})>? _squads;
final _going = <String, Future<List<SquadPlayer>>>{};
var _asked = (day: '', count: 0);

String _plain(String s) {
  const folds = {'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'å': 'a', 'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e', 'í': 'i', 'ï': 'i', 'î': 'i', 'ó': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o', 'ø': 'o', 'ú': 'u', 'ü': 'u', 'û': 'u', 'ñ': 'n', 'ç': 'c', 'ş': 's', 'ğ': 'g', 'ı': 'i', 'ć': 'c', 'č': 'c', 'š': 's', 'ž': 'z', 'ł': 'l'};
  return s.toLowerCase().split('').map((c) => folds[c] ?? c).join();
}

// The family name, as squads write it: "J. Bellingham" and "Jude Bellingham" both give bellingham.
String _family(String name) => _plain(name).split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).lastOrNull ?? '';

/// The photo in [squad] of the player called [name] with shirt [jersey]: the
/// shirt and family name together, else the shirt alone, else a family name
/// only one player in the squad has.
String? photoIn(List<SquadPlayer> squad, String name, String? jersey) {
  final n = int.tryParse(jersey ?? '');
  final family = _family(name);
  final byShirt = n == null ? const <SquadPlayer>[] : squad.where((x) => x.number == n).toList();
  final both = byShirt.where((x) => _family(x.name) == family).firstOrNull;
  if (both != null) return both.photo;
  if (byShirt.length == 1) return byShirt.single.photo;
  final byName = squad.where((x) => family.isNotEmpty && _family(x.name) == family).toList();
  return byName.length == 1 ? byName.single.photo : null;
}

extension PhotosData on Store {
  File get _file => File(p.join(supportDir, 'squads.json'));

  /// The saved key, or null. A keystore that cannot be read counts as no key.
  Future<String?> apiFootballKey() async {
    try {
      final k = (await readSecret(apiFootballKeyName))?.trim();
      return k == null || k.isEmpty ? null : k;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, ({int at, List<SquadPlayer> players})>> _load() async {
    final have = _squads;
    if (have != null) return have;
    final out = <String, ({int at, List<SquadPlayer> players})>{};
    try {
      final j = jsonDecode(await _file.readAsString());
      if (j is Map) {
        for (final MapEntry(:key, :value) in j.entries) {
          if (value is! Map) continue;
          out['$key'] = (at: value['at'] as int? ?? 0, players: [for (final x in value['players'] as List? ?? const []) ?SquadPlayer.fromJson(x)]);
        }
      }
    } catch (_) {
      // None kept yet, or a file that could not be read: start afresh.
    }
    return _squads = out;
  }

  Future<void> _save() async {
    final all = _squads;
    if (all == null) return;
    try {
      await _file.writeAsString(jsonEncode({for (final MapEntry(:key, :value) in all.entries) key: {'at': value.at, 'players': [for (final x in value.players) x.toJson()]}}));
    } on FileSystemException {
      // Keeping them is only to ask less.
    }
  }

  bool _canAsk(int n) {
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    if (_asked.day != today) _asked = (day: today, count: 0);
    if (_asked.count + n > _perDay) return false;
    _asked = (day: today, count: _asked.count + n);
    return true;
  }

  /// The squad of the team called [team], with photos, from what is kept or
  /// else from API-Football. Empty with no key, when the team is not found,
  /// or when today's requests are used up. Only the team's name and the key
  /// are sent.
  Future<List<SquadPlayer>> squadPhotos(String team) async {
    final all = await _load();
    final kept = all[team];
    if (kept != null && nowS() - kept.at < _squadKeepS) return kept.players;
    return _going[team] ??= _fetch(team, all, kept?.players ?? const []).whenComplete(() => _going.remove(team));
  }

  Future<List<SquadPlayer>> _fetch(String team, Map<String, ({int at, List<SquadPlayer> players})> all, List<SquadPlayer> old) async {
    final k = await apiFootballKey();
    if (k == null || !_canAsk(2)) return old;
    final api = ApiFootballClient(k);
    try {
      final id = await api.teamId(team);
      final players = id == null ? const <SquadPlayer>[] : await api.squad(id);
      if (id == null) vlog.info('photos', 'API-Football has no team by the name $team');
      all[team] = (at: nowS(), players: players);
      unawaited(_save());
      return players;
    } on ApiFootballFailure catch (e) {
      vlog.info('photos', e.message);
      return old;
    } finally {
      api.close();
    }
  }

  /// A photo for a player ESPN has none of, or null.
  Future<String?> extraPhoto(String team, String name, String? jersey) async => photoIn(await squadPhotos(team), name, jersey);

  /// Checks a key with API-Football, then keeps it in the keystore. The error
  /// text, if any, is safe to show.
  Future<String?> saveApiFootballKey(String key) async {
    final k = key.trim();
    if (k.isEmpty) return 'Paste your key first.';
    final api = ApiFootballClient(k);
    try {
      if (!await api.checkKey()) return 'API-Football did not accept this key.';
    } on ApiFootballFailure catch (e) {
      return e.message;
    } finally {
      api.close();
    }
    await writeSecret(apiFootballKeyName, k);
    changed();
    return null;
  }

  Future<void> removeApiFootballKey() async {
    await writeSecret(apiFootballKeyName, null);
    changed();
  }
}
