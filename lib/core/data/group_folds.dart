import 'dart:convert';

import '../db.dart' show Row0;
import '../store.dart';

// Live's side list gathers channel groups into folds: a country, 24/7, Relax,
// or a tag two or more groups share. Rules for any provider, read from group
// names alone: a tag at the front (`FR|`, `[DE]`, `UK:`), a bare country code
// as the first word (`UK SPORTS`), or a country's name (`FRANCE VIP`).

/// A country a group can fold under. [flag] is the code ESPN's flag pictures
/// use, null where there is none.
class Country {
  const Country(this.key, this.name, this.flag, {this.tags = const [], this.words = const []});
  final String key;
  final String name;
  final String? flag;

  /// Codes a provider puts at the front, lower case.
  final List<String> tags;

  /// Names and other words that say the country, upper case.
  final List<String> words;
}

/// The flag picture for a country, or null.
String? flagUrl(String? flag) => flag == null ? null : 'https://a.espncdn.com/i/teamlogos/countries/500/$flag.png';

// Words that could mean something else (GEORGIA, JORDAN, CHAD) stay out of
// [Country.words]; their tags still work.
const countries = <Country>[
  Country('us', 'United States', 'usa', tags: ['us', 'usa'], words: ['USA', 'UNITED STATES', 'AMERICA', 'AMERICAN']),
  Country('ca', 'Canada', 'can', tags: ['ca', 'can'], words: ['CANADA', 'CANADIAN']),
  Country('mx', 'Mexico', 'mex', tags: ['mx', 'mex'], words: ['MEXICO', 'MEXICAN', 'MEXICANA', 'VIX', 'TELEVISA', 'AZTECA']),
  Country('uk', 'United Kingdom', 'gbr', tags: ['uk', 'gb', 'gbr', 'eng'], words: ['UNITED KINGDOM', 'BRITISH', 'ENGLAND', 'ENGLISH']),
  Country('ie', 'Ireland', 'irl', tags: ['ie', 'irl'], words: ['IRELAND', 'IRISH']),
  Country('sco', 'Scotland', 'sco', tags: ['sco'], words: ['SCOTLAND', 'SCOTTISH']),
  Country('de', 'Germany', 'ger', tags: ['de', 'ger', 'deu'], words: ['GERMANY', 'GERMAN', 'DEUTSCHLAND', 'DEUTSCH']),
  Country('at', 'Austria', 'aut', tags: ['at', 'aut'], words: ['AUSTRIA', 'OSTERREICH']),
  Country('ch', 'Switzerland', 'sui', tags: ['ch', 'sui', 'swi'], words: ['SWITZERLAND', 'SWISS', 'SCHWEIZ', 'SUISSE']),
  Country('fr', 'France', 'fra', tags: ['fr', 'fra'], words: ['FRANCE', 'FRENCH', 'FRANCAIS']),
  Country('be', 'Belgium', 'bel', tags: ['be', 'bel'], words: ['BELGIUM', 'BELGIQUE', 'BELGIE']),
  Country('nl', 'Netherlands', 'ned', tags: ['nl', 'ned', 'nld'], words: ['NETHERLANDS', 'HOLLAND', 'DUTCH', 'NEDERLAND']),
  Country('lu', 'Luxembourg', 'lux', tags: ['lu', 'lux'], words: ['LUXEMBOURG']),
  Country('es', 'Spain', 'esp', tags: ['es', 'esp', 'spa'], words: ['SPAIN', 'SPANISH', 'ESPANA', 'MOVISTAR']),
  Country('pt', 'Portugal', 'por', tags: ['pt', 'por', 'prt'], words: ['PORTUGAL', 'PORTUGUESE']),
  Country('it', 'Italy', 'ita', tags: ['it', 'ita'], words: ['ITALY', 'ITALIAN', 'ITALIA']),
  Country('gr', 'Greece', 'gre', tags: ['gr', 'gre', 'grc'], words: ['GREECE', 'GREEK', 'HELLAS']),
  Country('cy', 'Cyprus', 'cyp', tags: ['cy', 'cyp'], words: ['CYPRUS']),
  Country('tr', 'Turkey', 'tur', tags: ['tr', 'tur'], words: ['TURKEY', 'TURKISH', 'TURKIYE']),
  Country('pl', 'Poland', 'pol', tags: ['pl', 'pol'], words: ['POLAND', 'POLISH', 'POLSKA']),
  Country('ro', 'Romania', 'rou', tags: ['ro', 'rou', 'rom'], words: ['ROMANIA', 'ROMANIAN']),
  Country('bg', 'Bulgaria', 'bul', tags: ['bg', 'bul'], words: ['BULGARIA', 'BULGARIAN']),
  Country('hr', 'Croatia', 'cro', tags: ['hr', 'cro', 'hrv'], words: ['CROATIA', 'HRVATSKA']),
  Country('rs', 'Serbia', 'srb', tags: ['rs', 'srb', 'sr'], words: ['SERBIA', 'SRBIJA']),
  Country('ba', 'Bosnia', 'bih', tags: ['ba', 'bih', 'bh'], words: ['BOSNIA']),
  Country('al', 'Albania', 'alb', tags: ['al', 'alb'], words: ['ALBANIA', 'ALBANIAN', 'SHQIP']),
  Country('mk', 'North Macedonia', 'mkd', tags: ['mk', 'mkd'], words: ['MACEDONIA']),
  Country('si', 'Slovenia', 'svn', tags: ['si', 'svn', 'slo'], words: ['SLOVENIA']),
  Country('me', 'Montenegro', 'mne', tags: ['mne', 'cg'], words: ['MONTENEGRO', 'CRNA GORA']),
  Country('cz', 'Czechia', 'cze', tags: ['cz', 'cze'], words: ['CZECH', 'CZECHIA']),
  Country('sk', 'Slovakia', 'svk', tags: ['sk', 'svk'], words: ['SLOVAKIA']),
  Country('hu', 'Hungary', 'hun', tags: ['hu', 'hun'], words: ['HUNGARY', 'MAGYAR']),
  Country('ru', 'Russia', 'rus', tags: ['ru', 'rus'], words: ['RUSSIA', 'RUSSIAN']),
  Country('ua', 'Ukraine', 'ukr', tags: ['ua', 'ukr'], words: ['UKRAINE', 'UKRAINIAN']),
  Country('se', 'Sweden', 'swe', tags: ['se', 'swe'], words: ['SWEDEN', 'SWEDISH', 'SVERIGE']),
  Country('no', 'Norway', 'nor', tags: ['no', 'nor'], words: ['NORWAY', 'NORGE']),
  Country('dk', 'Denmark', 'den', tags: ['dk', 'den'], words: ['DENMARK', 'DANMARK']),
  Country('fi', 'Finland', 'fin', tags: ['fi', 'fin'], words: ['FINLAND', 'SUOMI']),
  Country('is', 'Iceland', 'isl', tags: ['isl'], words: ['ICELAND']),
  Country('lt', 'Lithuania', 'ltu', tags: ['lt', 'ltu'], words: ['LITHUANIA']),
  Country('lv', 'Latvia', 'lva', tags: ['lv', 'lva'], words: ['LATVIA']),
  Country('ee', 'Estonia', 'est', tags: ['ee', 'est'], words: ['ESTONIA']),
  Country('br', 'Brazil', 'bra', tags: ['br', 'bra'], words: ['BRAZIL', 'BRASIL']),
  Country('arg', 'Argentina', 'arg', tags: ['arg'], words: ['ARGENTINA']),
  Country('cl', 'Chile', 'chi', tags: ['cl', 'chi'], words: ['CHILE']),
  Country('co', 'Colombia', 'col', tags: ['co', 'col'], words: ['COLOMBIA']),
  Country('pe', 'Peru', 'per', tags: ['pe', 'per'], words: ['PERU']),
  Country('ve', 'Venezuela', 'ven', tags: ['ve', 'ven'], words: ['VENEZUELA']),
  Country('uy', 'Uruguay', 'uru', tags: ['uy', 'uru'], words: ['URUGUAY']),
  Country('py', 'Paraguay', 'par', tags: ['py', 'par'], words: ['PARAGUAY']),
  Country('ec', 'Ecuador', 'ecu', tags: ['ec', 'ecu'], words: ['ECUADOR']),
  Country('bo', 'Bolivia', 'bol', tags: ['bo', 'bol'], words: ['BOLIVIA']),
  Country('cr', 'Costa Rica', 'crc', tags: ['cr', 'crc'], words: ['COSTA RICA']),
  Country('pa', 'Panama', 'pan', tags: ['pa', 'pan'], words: ['PANAMA']),
  Country('do', 'Dominican Republic', 'dom', tags: ['do', 'dom'], words: ['DOMINICAN', 'DOMINICANA']),
  Country('pr', 'Puerto Rico', 'pur', tags: ['pr', 'pur'], words: ['PUERTO RICO']),
  Country('gt', 'Guatemala', 'gua', tags: ['gt', 'gua'], words: ['GUATEMALA']),
  Country('hn', 'Honduras', 'hon', tags: ['hn', 'hon'], words: ['HONDURAS']),
  Country('sv', 'El Salvador', 'slv', tags: ['sv', 'slv'], words: ['EL SALVADOR']),
  Country('jm', 'Jamaica', 'jam', tags: ['jm', 'jam'], words: ['JAMAICA']),
  Country('ht', 'Haiti', 'hai', tags: ['ht', 'hai'], words: ['HAITI', 'HAITIAN']),
  Country('au', 'Australia', 'aus', tags: ['au', 'aus'], words: ['AUSTRALIA', 'AUSTRALIAN']),
  Country('nz', 'New Zealand', 'nzl', tags: ['nz', 'nzl'], words: ['NEW ZEALAND']),
  Country('in', 'India', 'ind', tags: ['in', 'ind', 'hindi'], words: ['INDIA', 'INDIAN', 'HINDI', 'TAMIL', 'TELUGU', 'PUNJABI', 'MALAYALAM']),
  Country('pk', 'Pakistan', 'pak', tags: ['pk', 'pak'], words: ['PAKISTAN', 'URDU']),
  Country('bd', 'Bangladesh', 'ban', tags: ['bd', 'ban'], words: ['BANGLADESH', 'BANGLA']),
  Country('lk', 'Sri Lanka', 'sri', tags: ['lk'], words: ['SRI LANKA']),
  Country('np', 'Nepal', 'nep', tags: ['np', 'nep'], words: ['NEPAL']),
  Country('ph', 'Philippines', 'phi', tags: ['ph', 'phi'], words: ['PHILIPPINES', 'PINOY', 'FILIPINO']),
  Country('th', 'Thailand', 'tha', tags: ['th', 'tha'], words: ['THAILAND', 'THAI']),
  Country('vn', 'Vietnam', 'vie', tags: ['vn', 'vie'], words: ['VIETNAM']),
  Country('id', 'Indonesia', 'idn', tags: ['idn'], words: ['INDONESIA']),
  Country('my', 'Malaysia', 'mas', tags: ['my', 'mys', 'mas'], words: ['MALAYSIA']),
  Country('jp', 'Japan', 'jpn', tags: ['jp', 'jpn'], words: ['JAPAN', 'JAPANESE']),
  Country('kr', 'South Korea', 'kor', tags: ['kr', 'kor'], words: ['KOREA', 'KOREAN']),
  Country('cn', 'China', 'chn', tags: ['cn', 'chn'], words: ['CHINA', 'CHINESE']),
  Country('il', 'Israel', 'isr', tags: ['il', 'isr'], words: ['ISRAEL']),
  Country('ir', 'Iran', 'irn', tags: ['ir', 'irn'], words: ['IRAN', 'PERSIAN', 'FARSI']),
  Country('iq', 'Iraq', 'irq', tags: ['iq', 'irq'], words: ['IRAQ']),
  Country('sa', 'Saudi Arabia', 'ksa', tags: ['sa', 'ksa'], words: ['SAUDI']),
  Country('ae', 'United Arab Emirates', 'uae', tags: ['ae', 'uae'], words: ['EMIRATES']),
  Country('qa', 'Qatar', 'qat', tags: ['qa', 'qat'], words: ['QATAR']),
  Country('kw', 'Kuwait', 'kuw', tags: ['kw', 'kuw'], words: ['KUWAIT']),
  Country('eg', 'Egypt', 'egy', tags: ['eg', 'egy'], words: ['EGYPT', 'EGYPTIAN']),
  Country('ma', 'Morocco', 'mar', tags: ['ma', 'mar'], words: ['MOROCCO', 'MAROC']),
  Country('dz', 'Algeria', 'alg', tags: ['dz', 'alg'], words: ['ALGERIA', 'ALGERIE']),
  Country('tn', 'Tunisia', 'tun', tags: ['tn', 'tun'], words: ['TUNISIA', 'TUNISIE']),
  Country('lb', 'Lebanon', 'lbn', tags: ['lb', 'lbn'], words: ['LEBANON']),
  Country('sy', 'Syria', 'syr', tags: ['sy', 'syr'], words: ['SYRIA']),
  Country('ng', 'Nigeria', 'nga', tags: ['ng', 'nga'], words: ['NIGERIA', 'NIGERIAN', 'NOLLYWOOD']),
  Country('gh', 'Ghana', 'gha', tags: ['gh', 'gha'], words: ['GHANA']),
  Country('za', 'South Africa', 'rsa', tags: ['za', 'rsa'], words: ['SOUTH AFRICA']),
  Country('ke', 'Kenya', 'ken', tags: ['ke', 'ken'], words: ['KENYA']),
  Country('so', 'Somalia', 'som', tags: ['so', 'som'], words: ['SOMALIA', 'SOMALI']),
  Country('et', 'Ethiopia', 'eth', tags: ['et', 'eth'], words: ['ETHIOPIA']),
  Country('af', 'Afghanistan', 'afg', tags: ['afg'], words: ['AFGHANISTAN', 'AFGHAN']),
  Country('am', 'Armenia', 'arm', tags: ['am', 'arm'], words: ['ARMENIA', 'ARMENIAN']),
  Country('ge', 'Georgia', 'geo', tags: ['ge', 'geo']),
  Country('az', 'Azerbaijan', 'aze', tags: ['az', 'aze'], words: ['AZERBAIJAN']),
  Country('jo', 'Jordan', 'jor', tags: ['jo', 'jor']),
  Country('ku', 'Kurdistan', null, tags: ['ku', 'kur'], words: ['KURDISH', 'KURDISTAN']),
  Country('ar', 'Arabic', null, tags: ['ar', 'arab', 'arabic'], words: ['ARABIC', 'ARAB']),
];

final _byKey = {for (final c in countries) c.key: c};
final _byTag = {for (final c in countries) for (final t in c.tags) t: c};

// Longest first, so SOUTH AFRICA beats AFRICA and NIGERIA beats NIGER.
final _words = [
  for (final c in countries) for (final w in c.words) (w, c),
]..sort((a, b) => b.$1.length.compareTo(a.$1.length));

Country? countryNamed(String? key) => key == null ? null : _byKey[key];

// A tag at the front, as providers write them: "FR|", "FR | ", "FR: ", "[FR] ",
// "(UK) ", "USA - ", "UK ▎ ".
final _leadTag = RegExp(r'^[^\p{L}\p{N}]*([A-Za-z0-9]{2,8})(?:[\]\)]|\s*(?:[:|▎»•/]|-\s|\s-))', unicode: true);

/// The tag at the front of a group's name, lower case, or null.
String? leadTag(String name) => _leadTag.firstMatch(name.trim())?[1]?.toLowerCase();

final _cache = <String, Country?>{};

/// The country a group's name says, or null. [picked] holds countries chosen by
/// hand, by group name, and wins over everything.
Country? countryOf(String name, {Map<String, String>? picked}) {
  final mine = picked?[name];
  if (mine != null) return mine.isEmpty ? null : _byKey[mine];
  if (_cache.length > 4000) _cache.clear();
  return _cache.putIfAbsent(name, () => _read(name));
}

Country? _read(String name) {
  final tag = leadTag(name);
  final tagged = tag == null ? null : _byTag[tag];
  if (tagged != null) return tagged;
  // A bare code as the first word: UK SPORTS, but only an upper-case one.
  final first = RegExp(r'^[^\p{L}]*([A-Z]{2,3})\s', unicode: true).firstMatch(name)?[1];
  final bare = first == null ? null : _byTag[first.toLowerCase()];
  if (bare != null) return bare;
  final up = ' ${name.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]+'), ' ')} ';
  for (final (w, c) in _words) {
    if (up.contains(' $w ')) return c;
  }
  return null;
}

/// What a fold gathers.
enum FoldKind { country, allDay, relax, tag }

class Fold {
  Fold(this.key, this.label, this.kind, {this.country});
  final String key;
  final String label;
  final FoldKind kind;
  final Country? country;
  final groups = <Row0>[];
  Set<int> get ids => {for (final g in groups) g['id'] as int};
  int get channels => groups.fold(0, (n, g) => n + (g['n'] as int));
}

/// One row of the side list's groups: a fold, or a group on its own.
class SideEntry {
  const SideEntry.fold(Fold this.fold) : group = null;
  const SideEntry.group(Row0 this.group) : fold = null;
  final Fold? fold;
  final Row0? group;
}

final _allDay = RegExp(r'24\s*/\s*7|\b24-7\b|\b247\b');

/// The fold a group belongs to, or null. [shared] holds the tags two or more
/// groups use, so a provider's own tag (`BEE|`) folds them together.
Fold? foldOf(String name, Set<String> shared, {Map<String, String>? picked}) {
  final up = name.toUpperCase();
  final country = countryOf(name, picked: picked);
  // A country picked by hand wins over 24/7 and Relax.
  if (picked?[name]?.isNotEmpty ?? false) return Fold('c:${country!.key}', country.name, FoldKind.country, country: country);
  if (_allDay.hasMatch(up)) return Fold('247', '24/7', FoldKind.allDay);
  if (RegExp(r'\bRELAX').hasMatch(up)) return Fold('relax', 'Relax', FoldKind.relax);
  if (country != null) return Fold('c:${country.key}', country.name, FoldKind.country, country: country);
  final tag = leadTag(name);
  if (tag != null && shared.contains(tag)) return Fold('t:$tag', tag.toUpperCase(), FoldKind.tag);
  return null;
}

/// The groups as the side list shows them: each fold where its first group
/// stood, holding its groups in order, and the rest on their own. A fold of
/// one group shows that group on its own.
List<SideEntry> foldGroups(List<Row0> groups, {Map<String, String>? picked}) {
  final tagCount = <String, int>{};
  for (final g in groups) {
    final t = leadTag('${g['name']}');
    if (t != null && !_byTag.containsKey(t)) tagCount[t] = (tagCount[t] ?? 0) + 1;
  }
  final shared = {for (final e in tagCount.entries) if (e.value > 1) e.key};
  final folds = <String, Fold>{};
  final out = <SideEntry>[];
  for (final g in groups) {
    final f = foldOf('${g['name']}', shared, picked: picked);
    if (f == null) {
      out.add(SideEntry.group(g));
      continue;
    }
    final have = folds[f.key];
    if (have == null) {
      folds[f.key] = f;
      out.add(SideEntry.fold(f));
    }
    folds[f.key]!.groups.add(g);
  }
  return [
    for (final e in out)
      if (e.fold != null && e.fold!.groups.length == 1) SideEntry.group(e.fold!.groups.first) else e,
  ];
}

/// A group's name inside its fold, with the fold's own tag taken off the front:
/// `FR| SPORTS` reads `SPORTS` under France. A group that names only its
/// country reads `Channels`.
String foldLabel(String name, Fold fold) {
  var rest = name.trim();
  final hit = _leadTag.firstMatch(rest);
  if (hit != null && (fold.kind == FoldKind.tag || (fold.country != null && fold.country!.tags.contains(hit[1]!.toLowerCase())))) {
    rest = rest.substring(hit.end).trim();
  }
  if (fold.country != null && fold.country!.words.contains(rest.toUpperCase())) return 'Channels';
  return rest.isEmpty ? 'Channels' : rest;
}

/// The SQL condition for every channel of a fold's groups. Its key rides in a
/// comment, so a list can tell which fold it shows.
String foldWhere(Fold fold) => 'i.category_id IN (${fold.ids.join(',')}) /*fold:${fold.key}*/';

/// The fold key a list's condition carries, or null.
String? foldKeyOf(String? where) => where == null ? null : RegExp(r'/\*fold:([^*]+)\*/').firstMatch(where)?[1];

/// The pref holding countries picked by hand, by group name.
const groupCountryPref = 'live.group_country';

extension GroupFoldData on Store {
  /// Countries picked by hand for groups, by group name. An empty value means
  /// the group belongs to no country.
  Map<String, String> get pickedCountries {
    final raw = pref(groupCountryPref);
    if (raw == null || raw.isEmpty) return const {};
    try {
      return {for (final e in (jsonDecode(raw) as Map<String, Object?>).entries) e.key: '${e.value ?? ''}'};
    } on FormatException {
      return const {};
    }
  }

  /// Picks a group's country by hand. Null goes back to reading its name.
  void pickCountry(String group, String? key) {
    final m = {...pickedCountries};
    key == null ? m.remove(group) : m[group] = key;
    setPref(groupCountryPref, m.isEmpty ? '' : jsonEncode(m));
  }
}

/// The id a side-list row drags by: `f:KEY` for a fold, the group's id otherwise.
String entryId(SideEntry e) => e.fold != null ? 'f:${e.fold!.key}' : '${e.group!['id']}';

/// Every group's id in order after [from] is dropped on [to], or null when that
/// move can't be made. A fold, or a group on its own, moves as one block onto
/// the block it lands on. A group inside a fold moves only among its fold's
/// groups: its country comes from its name, so Country… is how it leaves.
List<int>? moveInFolds(List<SideEntry> entries, String from, String to) {
  final blocks = [
    for (final e in entries) (entryId(e), e.fold != null ? [...e.fold!.ids] : [e.group!['id'] as int]),
  ];
  int? blockOf(String id) {
    for (var i = 0; i < blocks.length; i++) {
      if (blocks[i].$1 == id || blocks[i].$2.map((g) => '$g').contains(id)) return i;
    }
    return null;
  }

  final a = blockOf(from);
  final b = blockOf(to);
  if (a == null || b == null) return null;
  final whole = blocks[a].$1 == from;
  if (whole) {
    if (a == b) return null;
    final order = [for (final x in blocks) x.$1];
    final moved = order..removeAt(a);
    moved.insert(b, from);
    final byId = {for (final x in blocks) x.$1: x.$2};
    return [for (final id in moved) ...byId[id]!];
  }
  // A group inside a fold: only within it, and dropped on one of its groups.
  if (a != b || blocks[b].$1 == to) return null;
  final inner = [for (final g in blocks[a].$2) '$g'];
  final i = inner.indexOf(from);
  final j = inner.indexOf(to);
  inner
    ..removeAt(i)
    ..insert(j, from);
  return [
    for (var k = 0; k < blocks.length; k++)
      if (k == a) ...inner.map(int.parse) else ...blocks[k].$2,
  ];
}

/// A channel's country: a tag at the front of its own name first
/// (`UK: Sky Sports`), then its group's. Null when neither says.
Country? channelCountryOf(String? name, Country? group) {
  final tag = name == null ? null : leadTag(name);
  return (tag == null ? null : _byTag[tag]) ?? group;
}
