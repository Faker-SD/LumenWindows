import '../sources/normalize.dart';

// Lumen's own (the owner's ask, 2026-12-02): for each competition, the channels
// that usually show it, country by country, as Lumen on the TV and the phone
// keep them. A channel that is one of them ranks among a game's feeds, Mexico,
// the US and Spain first, then the competition's home country and Italy.
//
// Each list: [Mexico, Spain, US, home country, Italy].

final Map<String, List<List<String>>> _byCountry = {};
final Map<String, String> _homeOf = {};
final Map<String, List<List<String>>> _elsewhere = {};

/// Lumen's competition names, as this app's schedule writes them.
const _named = {'LaLiga': 'La Liga', 'Brasileirão': 'Brasileirao', 'Liga Profesional Argentina': 'Argentine Primera'};

String _n(String l) => _named[l] ?? l;
void _put(String l, List<String> mx, List<String> es, List<String> us) => _byCountry[_n(l)] = [mx, es, us, [], []];
void _home(String l, String code, List<String> n) {
  final b = _byCountry[_n(l)];
  if (b == null) return;
  b[3] = n;
  _homeOf[_n(l)] = code;
}

void _italy(String l, List<String> n) => _byCountry[_n(l)]?[4] = n;
void _else(String l, String code, List<String> n) => (_elsewhere[_n(l)] ??= []).add([code, ...n]);

bool _made = false;
void _usual() {
  if (_made) return;
  _made = true;
  _put('Liga MX', ['tudn', 'canal 5', 'las estrellas', 'azteca 7', 'azteca deportes', 'fox sports', 'fox', 'vix', 'caliente'], [],
      ['tudn', 'univision', 'unimas', 'telemundo', 'universo', 'fox deportes', 'estrella tv', 'cbs sports golazo', 'cbssn']);
  _put('Liga de Expansión MX', ['tudn', 'fox sports', 'claro sports', 'vix'], [], ['tudn', 'fox deportes']);
  _put('Copa MX', ['tudn', 'fox sports', 'vix'], [], ['tudn', 'fox deportes']);
  _put('MLS', ['apple'], ['apple'], ['fox', 'fs1', 'fox sports', 'fox deportes', 'tudn', 'unimas', 'univision', 'apple']);
  _put('Premier League', ['fox', 'fox sports', 'tnt sports', 'hbo max', 'max', 'caliente'], ['dazn'], ['nbc', 'usa network', 'peacock', 'telemundo', 'universo']);
  _put('LaLiga', ['sky sports', 'canal 5', 'izzi'], ['movistar laliga', 'm laliga', 'laliga tv', 'dazn laliga', 'dazn'], ['espn', 'espn 2', 'espn deportes', 'abc']);
  _put('LaLiga 2', ['sky sports'], ['laliga hypermotion', 'movistar'], ['espn', 'espn deportes']);
  _put('Copa del Rey', ['sky sports'], ['movistar', 'la 1', 'tve'], ['espn', 'espn deportes']);
  _put('Champions League', ['fox', 'fox sports', 'tnt sports', 'hbo max', 'max', 'caliente'], ['m liga de campeones', 'liga de campeones', 'movistar'],
      ['paramount', 'cbs', 'cbssn', 'tudn', 'unimas', 'vix', 'dazn']);
  _put('Europa League', ['fox sports', 'fox', 'espn', 'disney', 'claro sports'], ['m liga de campeones', 'liga de campeones', 'movistar'], ['paramount', 'cbssn', 'dazn', 'tudn']);
  _put('Conference League', ['espn', 'fox sports', 'claro sports'], ['m liga de campeones', 'movistar'], ['paramount', 'cbssn']);
  _put('Serie A', ['espn', 'disney'], ['dazn'], ['cbs', 'cbssn', 'paramount', 'fox deportes', 'dazn', 'telemundo']);
  _put('Bundesliga', ['sky sports', 'fox'], ['dazn'], ['usa network', 'telemundo', 'universo', 'peacock', 'espn']);
  _put('Ligue 1', ['fox', 'fox one', 'caliente'], ['movistar', 'tv5'], ['bein', 'bein sports']);
  _put('Liga Profesional Argentina', ['espn', 'espn 2', 'espn 3', 'espn 4', 'disney'], ['liga de campeones', 'm liga de campeones', 'movistar liga de campeones', 'fanatiz'],
      ['fanatiz', 'tyc sports', 'tyc', 'fubo sports']);
  _put('Libertadores', ['espn', 'fox sports'], [], ['bein', 'fox deportes']);
  _put('Concacaf Champions Cup', ['tudn', 'fox sports', 'vix'], [], ['fox', 'fs1', 'fox deportes', 'tudn']);
  _put('NFL', ['espn', 'fox', 'fox sports', 'canal 5', 'azteca 7'], ['dazn', 'movistar'], ['nfl network', 'redzone', 'cbs', 'fox', 'nbc', 'espn', 'abc', 'prime']);
  _put('NBA', ['espn', 'fox sports'], ['movistar', 'dazn'], ['espn', 'abc', 'nba tv', 'nbc', 'peacock', 'prime']);
  _put('MLB', ['espn', 'fox sports', 'sky sports'], ['dazn'], ['mlb network', 'fox', 'fs1', 'espn', 'tbs', 'apple']);
  _put('NHL', ['espn', 'sky sports'], ['movistar'], ['espn', 'abc', 'tnt', 'tbs', 'nhl network', 'trutv']);
  _home('Liga Profesional Argentina', 'AR', ['espn premium', 'tnt sports premium', 'tnt sports', 'espn', 'tyc sports', 'tv publica']);
  _home('Libertadores', 'AR', ['espn', 'fox sports', 'telefe']);
  _home('Serie A', 'IT', ['dazn', 'sky sport', 'sky sport calcio', 'sky sport uno']);
  _home('Premier League', 'GB', ['sky sports', 'sky sports premier league', 'sky sports main event', 'tnt sports']);
  _home('Bundesliga', 'DE', ['sky', 'sky sport', 'sky bundesliga', 'dazn']);
  _home('Ligue 1', 'FR', ['ligue 1', 'ligue 1+', 'bein sports', 'bein']);
  _home('LaLiga', 'ES', ['movistar laliga', 'dazn laliga', 'laliga tv']);
  _home('Liga MX', 'MX', ['tudn', 'canal 5', 'azteca 7', 'fox']);
  _home('MLS', 'US', ['fox', 'fs1', 'apple']);
  _italy('Premier League', ['sky sport', 'sky sport calcio', 'sky sport uno', 'sky sport 24', 'now']);
  _italy('Bundesliga', ['sky sport', 'sky sport calcio', 'sky sport uno']);
  _italy('LaLiga', ['dazn', 'dazn 1', 'dazn 2']);
  _italy('Champions League', ['sky sport', 'sky sport calcio', 'sky sport uno', 'prime video', 'amazon prime']);
  _italy('Europa League', ['sky sport', 'sky sport calcio', 'sky sport uno']);
  _italy('Conference League', ['sky sport', 'sky sport calcio', 'sky sport uno']);
  _italy('NBA', ['sky sport nba', 'sky sport']);
  _italy('NFL', ['dazn']);
  _italy('Liga Profesional Argentina', ['sportitalia']);
  _else('Liga Profesional Argentina', 'US', ['vix']);
  _else('Liga Profesional Argentina', 'DE', ['sportdigital', 'sportdigital fussball', 'sport1']);
  _else('Liga Profesional Argentina', 'AT', ['sportdigital', 'sportdigital fussball', 'sport1']);
  _else('Liga Profesional Argentina', 'CH', ['sportdigital', 'sportdigital fussball']);
  _else('Liga Profesional Argentina', 'PT', ['sport tv', 'sport tv 1', 'sport tv 2', 'sport tv 3']);
  _else('Liga Profesional Argentina', 'FR', ['bein sports', 'bein']);
  for (final k in ['UY', 'CL', 'CO', 'PE', 'EC', 'PY', 'BO', 'VE']) {
    _else('Liga Profesional Argentina', k, ['espn', 'espn 2', 'espn 3', 'espn 4', 'espn 5', 'disney']);
  }
  _else('Liga Profesional Argentina', '*', ['tyc sports internacional', 'tyc sports int', 'afa play']);
  _put('Brasileirão', ['azteca deportes', 'azteca 7', 'fanatiz'], [], ['fanatiz']);
  _home('Brasileirão', 'BR', ['premiere', 'sportv', 'globo', 'tv globo', 'record', 'record tv', 'cazetv', 'caze tv', 'ge tv', 'prime video', 'amazon prime']);
  _else('Brasileirão', 'GB', ['premier sports', 'premier sports 1', 'premier sports 2']);
  _else('Brasileirão', 'PT', ['canal 11']);
  _else('Brasileirão', 'PL', ['polsat sport']);
  _else('Brasileirão', '*', ['globo internacional', 'tv globo internacional', 'globo int']);
  _put('Copa do Brasil', ['fanatiz'], [], ['fanatiz']);
  _home('Copa do Brasil', 'BR', ['premiere', 'sportv', 'globo', 'tv globo', 'prime video', 'amazon prime']);
  _else('Copa do Brasil', '*', ['globo internacional', 'tv globo internacional']);
  _put('Copa Argentina', ['espn', 'fox sports'], [], ['tyc sports', 'tyc sports internacional', 'fanatiz']);
  _home('Copa Argentina', 'AR', ['tyc sports', 'tv publica', 'espn premium', 'tnt sports']);
  _else('Copa Argentina', '*', ['tyc sports internacional', 'tyc sports int']);
  _put('Copa de la Liga', ['espn', 'espn 2', 'disney'], [], ['fanatiz', 'tyc sports']);
  _home('Copa de la Liga', 'AR', ['espn premium', 'tnt sports premium', 'tnt sports', 'espn']);
}

/// Every usual channel name of a competition, for finding them in the list; empty when Lumen has none for it.
List<String> usualNames(String league) {
  _usual();
  final by = _byCountry[league];
  if (by == null) return const [];
  return {for (final l in by) ...l, for (final e in _elsewhere[league] ?? const <List<String>>[]) ...e.skip(1)}.toList();
}

final _prefix = RegExp(r'^(USA|US|MEX|MX|ESP|ES|ARG|AR|ITA|IT|UK|GB|GER|DE|FRA|FR|POR|PT|BRA|BR)\b');
const _prefixCode = {'USA': 'US', 'MEX': 'MX', 'ESP': 'ES', 'ARG': 'AR', 'ITA': 'IT', 'UK': 'GB', 'GER': 'DE', 'FRA': 'FR', 'POR': 'PT', 'BRA': 'BR'};
final _groupTag = RegExp(r'^\s*(LATAM|[A-Za-z]{2,4})\s*[|:\-–]');

String? _country(String name, String group) {
  final m = _prefix.firstMatch(name.trim().toUpperCase());
  if (m != null) return _prefixCode[m.group(1)] ?? m.group(1);
  final g = _groupTag.firstMatch(group);
  if (g == null) return null;
  final k = g.group(1)!.toUpperCase();
  return _prefixCode[k] ?? (k == 'UK' ? 'GB' : k);
}

/// A channel name as guides write it: no country tag, quality, accents or signs.
String guideKey(String name) {
  var n = norm(name);
  n = n.replaceFirst(RegExp(r'^\s*(us|usa|mx|mex|es|esp|ar|arg|it|ita|uk|gb|de|ger|fr|fra|pt|por|br|bra|latam|lat)\b[\s:|\-]*'), '');
  n = n.replaceAll(RegExp(r'\b(8k|4k|uhd|fhd|hd|sd|raw|hevc|h265|1080p|720p|50fps|60fps|backup|vip)\b'), ' ');
  return n.replaceAll(RegExp(r'[^a-z0-9+]+'), ' ').trim().replaceAll(RegExp(r'\s+'), ' ');
}

const _tail = {
  'mx', 'us', 'usa', 'es', 'esp', 'mexico', 'espana', 'spain', 'east', 'west', 'este', 'oeste', 'plus', 'premium', 'sports', 'sport', 'deportes',
  'network', 'channel', 'tv', 'en', 'vivo', 'live', '1', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'hd', 'fhd', 'uhd', '4k',
};

/// The network's own channel ("ViX 2"), not one of its event feeds ("VIX: Costa Rica vs Brasil").
bool _own(String channelName, String network) {
  final k = guideKey(channelName);
  if (network.isEmpty || !(k == network || k.startsWith('$network '))) return false;
  return k.substring(network.length).trim().split(' ').every((w) => w.isEmpty || _tail.contains(w));
}

/// Where a channel stands among a competition's usual ones: 0 the first tier, -1 not one of them.
int usualRank(String name, String group, String league, String sport) {
  _usual();
  final by = _byCountry[league];
  if (by == null) return -1;
  final home = _homeOf[league];
  final tiers = <(String, int)>[
    if (sport == 'Soccer') ...[if (home != null) (home, 3), ('MX', 0), ('US', 2), ('ES', 1), if (home != 'IT') ('IT', 4)]
    else ...[('US', 2), ('MX', 0), ('ES', 1), if (home != 'IT') ('IT', 4), if (home != null) (home, 3)],
  ];
  final extra = _elsewhere[league] ?? const <List<String>>[];
  final full = guideKey(name);
  String? where;
  var looked = false;
  for (var t = 0; t < tiers.length + extra.length; t++) {
    final String want;
    final List<String> names;
    var from = 0;
    if (t < tiers.length) {
      want = tiers[t].$1;
      names = by[tiers[t].$2];
    } else {
      names = extra[t - tiers.length];
      want = names[0];
      from = 1;
    }
    for (var i = from; i < names.length; i++) {
      final u = names[i];
      if (!full.contains(u) || !_own(name, u)) continue;
      if (want == '*') return t;
      if (!looked) {
        where = _country(name, group);
        looked = true;
      }
      if (want == where) return t;
    }
  }
  return -1;
}

/// The US leagues whose teams have their own channels ("NBA Team: Miami Heat"), first for their games.
const teamChannelLeagues = {'NBA': 'nba', 'NFL': 'nfl', 'MLB': 'mlb', 'NHL': 'nhl', 'WNBA': 'wnba', 'MLS': 'mls'};
