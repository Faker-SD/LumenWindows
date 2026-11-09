import 'dart:convert';

import '../db.dart';
import '../store.dart';
import 'channel_data.dart';
import 'countries_data.dart';
import 'my_group_data.dart';

/// A country a provider's groups are named for: its name and ESPN's flag code.
class Country {
  const Country(this.code, this.name, [this.flag]);
  final String code;
  final String name;

  /// ESPN's three letters for its flag picture, or none, as for Arabic.
  final String? flag;
  String? get flagUrl => flag == null ? null : 'https://a.espncdn.com/i/teamlogos/countries/500/$flag.png';
}

// The tags providers put before a group's name, as in FR| FRANCE HD, and the
// words that name a country in it.
const _first = <Country>[
  Country('US', 'United States', 'usa'),
  Country('UK', 'United Kingdom', 'eng'),
  Country('CA', 'Canada', 'can'),
  Country('MX', 'Mexico', 'mex'),
  Country('LAT', 'Latin America'),
  Country('CO', 'Colombia', 'col'),
  Country('CL', 'Chile', 'chi'),
  Country('PE', 'Peru', 'per'),
  Country('VE', 'Venezuela', 'ven'),
  Country('EC', 'Ecuador', 'ecu'),
  Country('UY', 'Uruguay', 'uru'),
  Country('PY', 'Paraguay', 'par'),
  Country('BO', 'Bolivia', 'bol'),
  Country('CR', 'Costa Rica', 'crc'),
  Country('PA', 'Panama', 'pan'),
  Country('HN', 'Honduras', 'hon'),
  Country('GT', 'Guatemala', 'gua'),
  Country('SV', 'El Salvador', 'slv'),
  Country('NI', 'Nicaragua', 'nca'),
  Country('DO', 'Dominican Republic', 'dom'),
  Country('PR', 'Puerto Rico', 'pur'),
  Country('CU', 'Cuba', 'cub'),
  Country('ES', 'Spain', 'esp'),
  Country('FR', 'France', 'fra'),
  Country('DE', 'Germany', 'ger'),
  Country('IT', 'Italy', 'ita'),
  Country('PT', 'Portugal', 'por'),
  Country('BR', 'Brazil', 'bra'),
  Country('ARG', 'Argentina', 'arg'),
  Country('NL', 'Netherlands', 'ned'),
  Country('BE', 'Belgium', 'bel'),
  Country('CH', 'Switzerland', 'sui'),
  Country('AT', 'Austria', 'aut'),
  Country('PL', 'Poland', 'pol'),
  Country('TR', 'Turkey', 'tur'),
  Country('GR', 'Greece', 'gre'),
  Country('RO', 'Romania', 'rou'),
  Country('AL', 'Albania', 'alb'),
  Country('EXYU', 'Ex-Yugoslavia'),
  Country('RU', 'Russia', 'rus'),
  Country('SE', 'Sweden', 'swe'),
  Country('NO', 'Norway', 'nor'),
  Country('DK', 'Denmark', 'den'),
  Country('FI', 'Finland', 'fin'),
  Country('IE', 'Ireland', 'irl'),
  Country('AR', 'Arabic'),
  Country('IN', 'India', 'ind'),
  Country('PK', 'Pakistan', 'pak'),
  Country('AF', 'Africa'),
  Country('AU', 'Australia', 'aus'),
  Country('ASIA', 'Asia'),
  Country('INT', 'International'),
];

const _countryWords = {
  'USA': 'US', 'UNITED STATES': 'US', 'ENGLAND': 'UK', 'BRITISH': 'UK', 'CANADA': 'CA', 'MEXICO': 'MX', 'LATINO': 'LAT', 'LATIN': 'LAT',
  'SPAIN': 'ES', 'ESPAÑA': 'ES', 'ESPANA': 'ES', 'FRANCE': 'FR', 'GERMANY': 'DE', 'DEUTSCH': 'DE', 'ITALY': 'IT', 'ITALIA': 'IT',
  'PORTUGAL': 'PT', 'BRASIL': 'BR', 'BRAZIL': 'BR', 'ARGENTINA': 'ARG', 'NETHERLANDS': 'NL', 'NETHERLAND': 'NL', 'HOLLAND': 'NL', 'DUTCH': 'NL', 'BELGIUM': 'BE',
  'SWISS': 'CH', 'AUSTRIA': 'AT', 'POLAND': 'PL', 'POLSKA': 'PL', 'TURKEY': 'TR', 'TURK': 'TR', 'GREECE': 'GR', 'ROMANIA': 'RO',
  'ALBANIA': 'AL', 'RUSSIA': 'RU', 'SWEDEN': 'SE', 'NORWAY': 'NO', 'DENMARK': 'DK', 'FINLAND': 'FI', 'IRELAND': 'IE',
  'COLOMBIA': 'CO', 'CHILE': 'CL', 'PERU': 'PE', 'PERÚ': 'PE', 'VENEZUELA': 'VE', 'ECUADOR': 'EC', 'URUGUAY': 'UY', 'PARAGUAY': 'PY',
  'BOLIVIA': 'BO', 'COSTA RICA': 'CR', 'PANAMA': 'PA', 'PANAMÁ': 'PA', 'HONDURAS': 'HN', 'GUATEMALA': 'GT', 'EL SALVADOR': 'SV',
  'NICARAGUA': 'NI', 'DOMINICANA': 'DO', 'DOMINICAN': 'DO', 'PUERTO RICO': 'PR', 'CUBA': 'CU', 'MÉXICO': 'MX', 'UNITED KINGDOM': 'UK',
  'ARABIC': 'AR', 'ARAB': 'AR', 'INDIA': 'IN', 'HINDI': 'IN', 'PAKISTAN': 'PK', 'AFRICA': 'AF', 'AUSTRALIA': 'AU', 'ASIA': 'ASIA',
};

// Other tags that mean the same country.
const _tagAlias = {'GB': 'UK', 'EN': 'UK', 'USA': 'US', 'SP': 'ES', 'GER': 'DE', 'ITA': 'IT', 'POR': 'PT', 'BRA': 'BR', 'NED': 'NL', 'TUR': 'TR', 'ARA': 'AR', 'KSA': 'SA', 'CARIB': 'CRB', 'CAR': 'CRB', 'MENA': 'AR', 'AFR': 'AF', 'YU': 'EXYU', 'LA': 'LAT', 'LATAM': 'LAT', 'LATINO': 'LAT', 'COL': 'CO', 'CHI': 'CL', 'PER': 'PE', 'VEN': 'VE', 'ECU': 'EC', 'URU': 'UY', 'PAR': 'PY', 'BOL': 'BO', 'CRC': 'CR', 'DOM': 'DO', 'MEX': 'MX'};

final _tag = RegExp(r'^\s*[\[(|]?\s*([A-Za-z]{2,6})\s*[\])|:\-–]');

// The first list, then the rest of the world.
final _countries = <Country>[
  ..._first,
  for (final (code, name, flag, _) in worldCountries)
    if (!_first.any((c) => c.code == code || c.name == name)) Country(code, name, flag.isEmpty ? null : flag),
];
final _codes = {for (final c in _countries) c.code: c};

// Every word that names a country, longest first, so NIGERIA beats NIGER.
final _words = () {
  final out = <(String, String)>[
    for (final e in _countryWords.entries) (e.key, e.value),
    for (final e in moreCountryWords.entries) for (final w in e.value) (w, e.key),
    for (final c in _countries) (c.name.toUpperCase(), c.code),
    for (final (code, _, _, more) in worldCountries) for (final w in more) (w, code),
  ];
  final seen = <String>{};
  out.retainWhere((w) => seen.add(w.$1));
  out.sort((a, b) => b.$1.length.compareTo(a.$1.length));
  return [for (final (w, code) in out) (RegExp('(?<![\\p{L}])${RegExp.escape(w)}(?![\\p{L}])', unicode: true), code)];
}();

// Tags: Vesper's own aliases, then each country's three-letter flag code, as NEP| or HAI|.
final _aliases = {
  for (final c in _countries)
    if (c.flag != null && !_codes.containsKey(c.flag!.toUpperCase())) c.flag!.toUpperCase(): c.code,
  ..._tagAlias,
};

Country? _byCode(String code) => _codes[code];


/// The country a group's name says it is from, by its tag or a word in it.
/// A Latin America group naming one country, as LAT| MEXICO, is that country.
Country? countryOf(String group) {
  if (_picked[group] case final code?) return _byCode(code);
  return _seen.length > 4000 ? _countryOf(group) : _seen.putIfAbsent(group, () => _countryOf(group));
}

final _seen = <String, Country?>{};

/// Every country Vesper knows, for picking one by hand.
List<Country> get allCountries => [..._countries]..sort((a, b) => a.name.compareTo(b.name));

// Countries picked by hand for a group's name, from the pref [groupCountryPref].
var _picked = <String, String>{};
String? _pickedRaw;
const groupCountryPref = 'live.group_country';

/// Takes in the hand-picked countries; cheap when nothing changed.
void readGroupCountries(String? raw) {
  if (raw == _pickedRaw) return;
  _pickedRaw = raw;
  try {
    _picked = raw == null ? {} : {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': '${e.value}'};
  } catch (_) {
    _picked = {};
  }
}

/// Whether [group]'s country was picked by hand.
bool countryPicked(String group) => _picked.containsKey(group);

Country? _countryOf(String group) {
  final m = _tag.firstMatch(group);
  Country? found;
  if (m != null) {
    final t = m[1]!.toUpperCase();
    found = _byCode(_aliases[t] ?? t);
    if (found != null && !_broad.contains(found.code)) return found;
  }
  final up = group.toUpperCase();
  // A bare code as the first word, as UK SPORTS. Codes that are also words stay
  // out, but after a region's tag any longer code counts, as LAT| ARG FANATIZ.
  final first = RegExp(r'^\s*([A-Z]{2,4})\b').firstMatch(m == null ? up : up.substring(m.end))?[1];
  if (first != null && (found == null || _broad.contains(found.code)) && (_bareCodes.contains(first) || (found != null && first.length >= 3))) {
    found = _byCode(_aliases[first] ?? first) ?? found;
  }
  if (found != null && !_broad.contains(found.code)) return found;
  for (final (word, code) in _words) {
    if (!word.hasMatch(up)) continue;
    final c = _byCode(code);
    if (c != null && !_broad.contains(c.code)) return c;
    found ??= c;
  }
  return found;
}

// Regions that give way to a country named after them.
const _broad = {'LAT', 'INT', 'ASIA', 'AF', 'CRB'};
const _bareCodes = {'US', 'USA', 'UK', 'CA', 'MX', 'ES', 'FR', 'DE', 'PT', 'BR', 'NL', 'CH', 'PL', 'TR', 'GR', 'RO', 'EXYU', 'RU', 'SE', 'DK', 'FI', 'IE', 'AU', 'LAT', 'LATAM'};

/// A group's name without its country tag, as FR| FRANCE HD reads FRANCE HD.
/// A group named only for its country, as FR| FRANCE, reads Channels.
String groupLabel(String group) {
  final m = _tag.firstMatch(group);
  var rest = group;
  if (m != null) {
    final t = m[1]!.toUpperCase();
    if (_byCode(_aliases[t] ?? t) != null) rest = group.substring(m.end).trim();
  }
  final c = countryOf(group);
  if (c != null) {
    // A bare code before the name, as NP Nepal or CRB Haiti, goes too.
    final lead = RegExp(r'^\s*([A-Za-z]{2,4})\s+').firstMatch(rest);
    if (lead != null) {
      final t = lead[1]!.toUpperCase();
      final by = _byCode(_aliases[t] ?? t);
      if (by != null && (by == c || _broad.contains(by.code))) rest = rest.substring(lead.end).trim();
    }
    final bare = rest.toUpperCase().replaceAll(RegExp(r'[^\p{L} ]', unicode: true), ' ').trim().replaceAll(RegExp(r'\s+'), ' ');
    final names = {c.name.toUpperCase(), c.code, for (final e in _countryWords.entries) if (e.value == c.code) e.key, ...?moreCountryWords[c.code], for (final w in worldCountries) if (w.$1 == c.code) ...w.$4};
    if (bare.isEmpty || names.contains(bare)) return 'Channels';
  }
  return rest.isEmpty ? group : rest;
}

/// Where a group folds in Live's list: under 24/7, or under its country.
class Fold {
  const Fold(this.key, this.name, {this.country});
  final String key;
  final String name;
  final Country? country;
  String? get flagUrl => country?.flagUrl;
}

const _roundClock = Fold('24/7', '24/7');
const _relax = Fold('RELAX', 'RELAX');

Fold? foldOf(String group) {
  if (!countryPicked(group)) {
    if (kindsOf(group).contains('24/7')) return _roundClock;
    if (RegExp(r'\bRELAX\b', caseSensitive: false).hasMatch(group)) return _relax;
  }
  final c = countryOf(group);
  return c == null ? null : Fold(c.code, c.name.toUpperCase(), country: c);
}

/// The list of every channel in a fold's groups, as a press on the fold shows
/// it. The fold's key rides along in a comment, so the list can tell which it is.
String foldWhere(Fold f, List<Row0> groups) => '/*fold:${f.key}*/ i.category_id IN (${groups.map((g) => g['id'] as int).join(',')})';

/// The fold a list made by [foldWhere] is for.
String? foldKeyOf(String? where) => where == null ? null : RegExp(r'^/\*fold:(.+?)\*/').firstMatch(where)?[1];

/// Groups in their order, each fold gathered where its first group stood. A tag
/// Vesper does not know, as BEE|, folds the groups that share it.
List<(Fold?, List<Row0>)> foldGroups(List<Row0> groups) {
  final out = <(Fold?, List<Row0>)>[];
  final at = <String, int>{};
  final tags = <String, int>{};
  for (final g in groups) {
    if (_unknownTag('${g['name']}') case final t?) tags[t] = (tags[t] ?? 0) + 1;
  }
  for (final g in groups) {
    final name = '${g['name']}';
    final t = _unknownTag(name);
    final f = foldOf(name) ?? (t != null && tags[t]! > 1 ? Fold('tag:$t', t) : null);
    if (f == null) {
      out.add((null, [g]));
    } else if (at[f.key] case final i?) {
      out[i].$2.add(g);
    } else {
      at[f.key] = out.length;
      out.add((f, [g]));
    }
  }
  return out;
}

// A tag before a name that names no country, as BEE| GOBOX.
String? _unknownTag(String group) {
  if (countryOf(group) != null) return null;
  final m = _tag.firstMatch(group);
  if (m == null || !group.substring(m.start, m.end).contains(RegExp(r'[|\]:]'))) return null;
  return m[1]!.toUpperCase();
}

/// A group's label inside [f]: its tag goes, as BEE| GOBOX reads GOBOX.
String foldLabel(Fold? f, String group) {
  if (f == null || !f.key.startsWith('tag:')) return groupLabel(group);
  final m = _tag.firstMatch(group);
  return m == null ? group : group.substring(m.end).trim();
}

// A tag anywhere in a channel's name, as in EXCLUSIVE ES: MLS PPV 17. Capitals
// only, so words such as "in:" are left alone.
final _innerTag = RegExp(r'(?:^|[\s\-|\[(])([A-Z]{2,4})\s*[:|\])]');

/// The country a channel is from: a tag in its own name first, then its group's.
Country? channelCountry(String name, String? group) {
  for (final m in _innerTag.allMatches(name)) {
    final t = m[1]!;
    // Words such as IN: or TO: are not tags in the middle of a name.
    if (m.start > 0 && _notInner.contains(t)) continue;
    if (_byCode(_aliases[t] ?? t) case final c?) return c;
  }
  return group == null ? null : countryOf(group);
}

const _notInner = {'IN', 'ON', 'TO', 'AT', 'NO', 'IT', 'BE', 'IS', 'OR', 'DO', 'AM', 'PM', 'ME', 'MY', 'SO', 'AS', 'BY', 'NA', 'LA', 'TV', 'HD', 'GO'};

final _ranked = Expando<String>();

final _groupNames = Expando<Map<int, String>>();

/// What a group holds, read from its name. One group can be several: a
/// SOCCER PPV group is Soccer, Sports and PPV.
const channelKinds = ['Sports', 'Soccer', 'Racing', 'Fighting', 'News', 'Movies', 'Kids', 'Music', 'Documentary', 'PPV', '24/7', 'General'];

const _kindWords = {
  'Soccer': ['soccer', 'futbol', 'fútbol', 'football', 'foot', 'calcio', 'liga', 'ligue', 'premier', 'bundesliga', 'eredivisie', 'uefa', 'champions', 'serie a', 'mls'],
  'Racing': ['f1', 'formula', 'motor', 'racing', 'nascar', 'moto', 'rally', 'indycar'],
  'Fighting': ['ufc', 'boxing', 'boxe', 'wwe', 'fight', 'mma', 'wrestling', 'combat'],
  'Sports': ['sport', 'deport', 'espn', 'bein', 'dazn', 'eurosport', 'tsn', 'sky sport', 'nba', 'nfl', 'nhl', 'mlb', 'golf', 'tennis', 'cricket', 'rugby'],
  'News': ['news', 'info', 'noticias', 'nachrichten', 'actualit'],
  'Movies': ['cinema', 'cine', 'movie', 'film', 'kino', 'hbo', 'premiere'],
  'Kids': ['kids', 'enfant', 'infantil', 'cartoon', 'junior', 'disney', 'nick', 'kinder', 'bambini'],
  'Music': ['music', 'musique', 'musica', 'música', 'mtv', 'radio'],
  'Documentary': ['docu', 'nature', 'history', 'discovery', 'national geo', 'nat geo'],
  'PPV': ['ppv', 'pay per view', 'event'],
  '24/7': ['24/7', '24-7', '24x7'],
};

/// The kinds [group] is, General when nothing else fits.
Set<String> kindsOf(String group) {
  final low = group.toLowerCase();
  bool has(String w) => w.length <= 3 ? RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(low) : low.contains(w);
  final out = {for (final e in _kindWords.entries) if (e.value.any(has)) e.key};
  if (out.contains('Soccer') || out.contains('Racing') || out.contains('Fighting')) out.add('Sports');
  if (out.isEmpty) out.add('General');
  return out;
}

/// One channel group, read for the explorer.
class ExploreGroup {
  ExploreGroup(this.id, this.name, this.count, this.country, this.kinds);
  final int id;
  final String name;
  final int count;
  final Country? country;
  final Set<String> kinds;
}

/// A choice of countries and kinds. [except] turns the countries into the
/// ones to leave out, as in every country's sports but Arabic.
class ExploreChoice {
  const ExploreChoice({this.countries = const {}, this.kinds = const {}, this.except = false});
  final Set<String> countries;
  final Set<String> kinds;
  final bool except;

  bool takes(ExploreGroup g) {
    final code = g.country?.code ?? '';
    final inCountry = countries.isEmpty || (except ? !countries.contains(code) : countries.contains(code));
    return inCountry && (kinds.isEmpty || g.kinds.any(kinds.contains));
  }

  Map<String, Object> toJson() => {'c': countries.toList(), 'k': kinds.toList(), 'x': except};
  static ExploreChoice? read(String? json) {
    if (json == null) return null;
    try {
      final j = jsonDecode(json) as Map;
      return ExploreChoice(countries: {for (final c in j['c'] as List) '$c'}, kinds: {for (final k in j['k'] as List) '$k'}, except: j['x'] == true);
    } on Object {
      return null;
    }
  }

  /// A name for a group saved from it, such as Sports · All but Arabic.
  String title() {
    final k = kinds.isEmpty ? 'All channels' : kinds.join(', ');
    final c = countries.isEmpty ? '' : ' · ${except ? 'All but ' : ''}${[for (final x in countries) _byCode(x)?.name ?? (x.isEmpty ? 'No country' : x)].join(', ')}';
    return '$k$c';
  }
}

const _smartPref = 'live.smart.';

extension ExploreData on Store {
  /// Every live channel group, with its country and kinds.
  List<ExploreGroup> exploreGroups() => [
    for (final g in categories('live'))
      if ((g['n'] as int? ?? 0) > 0) ExploreGroup(g['id'] as int, '${g['name']}', g['n'] as int, countryOf('${g['name']}'), kindsOf('${g['name']}')),
  ];

  /// The country of a channel row, from its name or its group's name.
  Country? countryOfChannel(Row0 c) {
    final id = c['category_id'] as int?;
    var names = _groupNames[this];
    if (names == null || (id != null && !names.containsKey(id))) {
      names = _groupNames[this] = {for (final r in sql('SELECT id, name FROM category')) r['id'] as int: '${r['name']}'};
    }
    return channelCountry('${c['label'] ?? c['title'] ?? ''}', id == null ? null : names[id]);
  }

  /// Keeps the sidebar's order of groups, folds and all, for the whole list to
  /// follow: Spain's groups first when Spain is first, and so on.
  void rankGroups(List<Row0> groups) {
    final ids = [for (final (_, list) in foldGroups(groups)) for (final g in list) g['id'] as int];
    final key = ids.join(',');
    if (key != _ranked[this]) {
      _ranked[this] = key;
      db.execute('SAVEPOINT rank');
      try {
        db.execute('DELETE FROM group_rank');
        final put = db.prepare('INSERT INTO group_rank (id, at) VALUES (?, ?)');
        for (final (at, id) in ids.indexed) {
          put.execute([id, at]);
        }
        put.close();
        db.execute('RELEASE rank');
      } catch (_) {
        db.execute('ROLLBACK TO rank');
        db.execute('RELEASE rank');
        rethrow;
      }
    }
    wholeByGroups = ids.isNotEmpty;
  }

  /// The order [rankGroups] last kept, so a list can tell it moved.
  String? get rankedOrder => _ranked[this];

  /// The country of the channel with [id], as a game's feeds list it.
  Country? countryOfItem(String id) {
    final r = sql('SELECT title, category_id FROM item WHERE id = ?', [id]).firstOrNull;
    return r == null ? null : countryOfChannel(r);
  }

  /// The condition on `item i` for the channels of [choice], each channel once on its best copy.
  String exploreWhere(ExploreChoice choice) {
    final ids = [for (final g in exploreGroups()) if (choice.takes(g)) g.id];
    return ids.isEmpty ? '0' : '(i.category_id IN (${ids.join(',')}) AND $bestCopy)';
  }

  /// A group of your own that keeps [choice]: filled now, and again each time it opens.
  int saveExplore(ExploreChoice choice) {
    final id = newMyGroup(choice.title())!;
    setPref('$_smartPref$id', jsonEncode(choice.toJson()));
    refillExplore(id);
    return id;
  }

  ExploreChoice? exploreOf(int group) => ExploreChoice.read(pref('$_smartPref$group'));

  /// Fills a saved explorer group again from the groups as they are now.
  void refillExplore(int id) {
    final c = exploreOf(id);
    if (c == null) return;
    final ids = [for (final r in sql('SELECT i.id FROM item i WHERE $liveVisible AND ${exploreWhere(c)} ORDER BY $chanOrder')) r['id'] as String];
    refillMyGroup(id, ids);
  }
}
