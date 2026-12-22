import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'teams.dart' show leagueList;

// Lumen's own (the owner's ask, 2026-12-02): the channels the owner put first for a
// competition on the phone or the TV ("Your pick"), the ones pinned to a competition
// or a sport, and the ones taken off. They come with the account's "sports" part
// (lumen_sync.dart keeps it in the pref below), and a channel is known by the same
// keys the phone gives it: "n:<its name>" and "k:<its card>|<country>".

/// Where the account's sports part is kept on this PC, as JSON.
const lumenSportsPref = 'lumen.sports';

/// The phone's and the TV's name for a competition, where it differs from this app's.
const _theirs = {'La Liga': 'LaLiga', 'Brasileirao': 'Brasileirão', 'Argentine Primera': 'Liga Profesional Argentina'};
String lumenLeague(String league) => _theirs[league] ?? league;

class LumenPicks {
  LumenPicks(this.order, this.off, this.pins, [this.leagues = const [], this.teamSports = const []]);
  final Map<String, List<String>> order;
  final Set<String> off;
  final Map<String, Set<String>> pins;

  /// The competitions in the order the phone or the TV put them, by this app's names.
  final List<String> leagues;

  /// The sports of the teams followed on the phone or the TV, first followed first.
  final List<String> teamSports;
  static final none = LumenPicks(const {}, const {}, const {});

  /// The sports in the order the account has them (the owner, 2026-12-22: after signing in
  /// again, Soccer first as on his phone, not Basketball): as the competitions were put,
  /// else the followed teams' sports first. Empty when the account says nothing.
  List<String> get sportOrder {
    final out = <String>[];
    for (final n in leagues) {
      for (final l in leagueList) {
        if (l.name == n && !out.contains(l.sport)) out.add(l.sport);
      }
    }
    return out.isNotEmpty ? out : teamSports;
  }

  static String? _seen;
  static LumenPicks _last = none;

  static LumenPicks read(Database db) {
    final rows = db.select('SELECT value FROM pref WHERE name = ?', [lumenSportsPref]);
    final text = rows.isEmpty ? null : rows.first['value'] as String?;
    if (text == null) return none;
    if (text == _seen) return _last;
    _seen = text;
    try {
      final m = jsonDecode(text) as Map;
      List<String> list(Object? v) => v is List ? [for (final x in v) '$x'] : const [];
      final order = <String, List<String>>{
        for (final e in m.entries)
          if ('${e.key}'.startsWith('sports_order:')) '${e.key}'.substring('sports_order:'.length): list(e.value),
      };
      final pins = <String, Set<String>>{};
      for (final e in list(m['sports_pins'])) {
        final t = e.indexOf('\t');
        if (t > 0) (pins[e.substring(0, t)] ??= {}).add(e.substring(t + 1));
      }
      final ours = {for (final e in _theirs.entries) e.value: e.key};
      final teamSports = <String>[];
      Object? paths = m['team_paths'];
      if (paths is String) paths = jsonDecode(paths);
      if (paths is Map) {
        for (final ps in paths.values) {
          for (final path in ps is List ? ps : const []) {
            for (final l in leagueList) {
              if (l.path == '$path' && !teamSports.contains(l.sport)) teamSports.add(l.sport);
            }
          }
        }
      }
      final leagues = [for (final n in list(m['league_order'])) ours[n] ?? n];
      return _last = LumenPicks(order, list(m['sports_blocked']).toSet(), pins, leagues, teamSports);
    } catch (_) {
      return _last = none;
    }
  }

  bool get isEmpty => order.isEmpty && off.isEmpty && pins.isEmpty; // the order of sports and competitions aside
}

// ---- a channel's keys, as the phone makes them (sports_brain.dart) ----

const _accented = 'àáâãäåāăąçćčďèéêëēęěìíîïīñńňòóôõöøōŕřśšťùúûüūůýÿźżž';
const _plain = 'aaaaaaaaacccdeeeeeeeiiiiinnnooooooorrsstuuuuuuyyzzz';

/// The phone's norm(): lower case, accents off, anything else a single space.
String phoneNorm(String s) {
  if (s.isEmpty) return '';
  final b = StringBuffer();
  var space = true;
  for (var i = 0; i < s.length; i++) {
    var c = s.codeUnitAt(i);
    if (c >= 65 && c <= 90) {
      c += 32;
    } else if (c >= 0xC0) {
      final l = String.fromCharCode(c).toLowerCase();
      final k = _accented.indexOf(l);
      final lc = l.isEmpty ? 32 : l.codeUnitAt(0);
      c = k >= 0 ? _plain.codeUnitAt(k) : (l == 'ß' ? 115 : (lc >= 97 && lc <= 122 ? lc : 32));
    }
    if ((c >= 97 && c <= 122) || (c >= 48 && c <= 57)) {
      b.writeCharCode(c);
      space = false;
    } else if (!space) {
      b.write(' ');
      space = true;
    }
  }
  final out = b.toString();
  return out.endsWith(' ') ? out.substring(0, out.length - 1) : out;
}

const _latin = {
  'MEXICO': 'MX', 'MÉXICO': 'MX', 'COLOMBIA': 'CO', 'ARGENTINA': 'AR', 'CHILE': 'CL', 'PERU': 'PE', 'PERÚ': 'PE', 'VENEZUELA': 'VE',
  'ECUADOR': 'EC', 'DOMINICAN': 'DO', 'DOMINICANA': 'DO', 'PUERTO RICO': 'PR', 'COSTA RICA': 'CR', 'HONDURAS': 'HN', 'GUATEMALA': 'GT',
  'EL SALVADOR': 'SV', 'SALVADOR': 'SV', 'NICARAGUA': 'NI', 'PANAMA': 'PA', 'PANAMÁ': 'PA', 'BOLIVIA': 'BO', 'PARAGUAY': 'PY', 'URUGUAY': 'UY',
  'CUBA': 'CU', 'BRASIL': 'BR', 'BRAZIL': 'BR',
};
const _words = {
  'USA': 'US', 'UNITED STATES': 'US', 'MEXICO': 'MX', 'MÉXICO': 'MX', 'SPAIN': 'ES', 'ESPAÑA': 'ES', 'UNITED KINGDOM': 'UK', 'ENGLAND': 'UK',
  'CANADA': 'CA', 'FRANCE': 'FR', 'GERMANY': 'DE', 'ITALY': 'IT', 'PORTUGAL': 'PT', 'BRAZIL': 'BR', 'BRASIL': 'BR', 'ARGENTINA': 'AR',
  'NETHERLANDS': 'NL', 'BELGIUM': 'BE', 'SWITZERLAND': 'CH', 'AUSTRIA': 'AT', 'POLAND': 'PL', 'GREECE': 'GR', 'TURKEY': 'TR', 'ARABIC': 'ARAB',
};
final _tag = RegExp(r'^\s*(LATAM|[A-Za-z]{2,4})\s*[|:\-–]', caseSensitive: false);

/// The phone's countryOf(), for a name or a group.
String countryOf(String text) {
  final m = _tag.firstMatch(text);
  if (m != null) {
    final code = m.group(1)!.toUpperCase();
    if (const {'LAT', 'LATAM', 'LATI', 'LATIN', 'LA'}.contains(code)) {
      final rest = text.substring(m.end).trim().toUpperCase();
      for (final e in _latin.entries) {
        if (rest.contains(e.key)) return e.value;
      }
      final c = RegExp(r'^([A-Z]{2})\b').firstMatch(rest);
      if (c != null && _latin.containsValue(c.group(1))) return c.group(1)!;
    }
    return code;
  }
  final up = text.toUpperCase();
  for (final e in _words.entries) {
    if (up.contains(e.key)) return e.value;
  }
  return '';
}

const _regions = {'us', 'usa', 'mx', 'es', 'latam', 'lat', 'ca', 'uk', 'ar', 'co', 'cl'};
const _quality = ['8k', '4k', 'uhd', 'fhd', 'hd', 'sd', 'raw', 'hevc', 'h265', '1080p', '720p', '60fps', '50fps', 'backup', 'vip'];

/// "n:espn hd": a channel by its exact name.
String byName(String name) => 'n:${name.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ')}';

/// "k:espn|US": the card a channel lands on, whatever its quality.
String? byCard(String name, String country) {
  final w = phoneNorm(name).split(' ');
  final base = <String>[];
  for (var i = 0; i < w.length; i++) {
    if (_quality.contains(w[i])) continue;
    if (i == 0 && w.length > 1 && _regions.contains(w[i])) continue;
    base.add(RegExp(r'^0+\d+$').hasMatch(w[i]) ? w[i].replaceFirst(RegExp(r'^0+'), '') : w[i]);
  }
  final b = base.join(' ');
  return b.isEmpty ? null : 'k:$b|$country';
}

/// A channel's country as the phone tells it: from its name, or else its group.
String channelCountry(String name, String group) {
  final k = countryOf(name);
  return k.isNotEmpty ? k : countryOf(group);
}

/// The longest word of a key, to find its channels with LIKE.
String? hintOf(String key) {
  if (key.startsWith('n:')) {
    final w = key.substring(2).split(' ');
    w.sort((a, b) => b.length - a.length);
    return w.firstOrNull;
  }
  if (!key.startsWith('k:')) return null;
  final bar = key.lastIndexOf('|');
  var best = '';
  for (final w in key.substring(2, bar > 2 ? bar : key.length).split(' ')) {
    if (w.length > best.length) best = w;
  }
  return best.isEmpty ? null : best;
}
