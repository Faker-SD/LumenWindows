import '../sources/normalize.dart';

class Team {
  Team(this.league, this.name, this.abbr, this.nick, this.aliases);
  final String league;
  final String name;
  final String abbr;
  final String nick;
  final List<String> aliases;
  String get key => '$league:$abbr';
}

// One team per line: full name | abbreviations | two-word nickname or blank | extra names.
const _data = {
  'NBA': '''
Atlanta Hawks|ATL
Boston Celtics|BOS
Brooklyn Nets|BKN
Charlotte Hornets|CHA
Chicago Bulls|CHI
Cleveland Cavaliers|CLE||cavs
Dallas Mavericks|DAL||mavs
Denver Nuggets|DEN
Detroit Pistons|DET
Golden State Warriors|GS GSW||dubs,golden st
Houston Rockets|HOU
Indiana Pacers|IND
LA Clippers|LAC||clips,los angeles clippers
Los Angeles Lakers|LAL||la lakers
Memphis Grizzlies|MEM||grizz
Miami Heat|MIA
Milwaukee Bucks|MIL
Minnesota Timberwolves|MIN||wolves,twolves
New Orleans Pelicans|NO NOP||pels
New York Knicks|NY NYK
Oklahoma City Thunder|OKC
Orlando Magic|ORL
Philadelphia 76ers|PHI||sixers
Phoenix Suns|PHX
Portland Trail Blazers|POR|Trail Blazers|blazers
Sacramento Kings|SAC
San Antonio Spurs|SA SAS
Toronto Raptors|TOR
Utah Jazz|UTA UTAH
Washington Wizards|WAS WSH||wiz
''',
  'NFL': '''
Arizona Cardinals|ARI
Atlanta Falcons|ATL
Baltimore Ravens|BAL
Buffalo Bills|BUF
Carolina Panthers|CAR
Chicago Bears|CHI
Cincinnati Bengals|CIN
Cleveland Browns|CLE
Dallas Cowboys|DAL
Denver Broncos|DEN
Detroit Lions|DET
Green Bay Packers|GB
Houston Texans|HOU
Indianapolis Colts|IND
Jacksonville Jaguars|JAX||jags
Kansas City Chiefs|KC
Las Vegas Raiders|LV
Los Angeles Chargers|LAC
Los Angeles Rams|LAR
Miami Dolphins|MIA
Minnesota Vikings|MIN
New England Patriots|NE||pats
New Orleans Saints|NO
New York Giants|NYG
New York Jets|NYJ
Philadelphia Eagles|PHI
Pittsburgh Steelers|PIT
San Francisco 49ers|SF||niners
Seattle Seahawks|SEA
Tampa Bay Buccaneers|TB||bucs
Tennessee Titans|TEN
Washington Commanders|WSH
''',
  'MLB': '''
Arizona Diamondbacks|ARI||dbacks
Athletics|ATH OAK
Atlanta Braves|ATL
Baltimore Orioles|BAL
Boston Red Sox|BOS|Red Sox
Chicago Cubs|CHC
Chicago White Sox|CHW CWS|White Sox
Cincinnati Reds|CIN
Cleveland Guardians|CLE
Colorado Rockies|COL
Detroit Tigers|DET
Houston Astros|HOU
Kansas City Royals|KC
Los Angeles Angels|LAA
Los Angeles Dodgers|LAD
Miami Marlins|MIA
Milwaukee Brewers|MIL
Minnesota Twins|MIN
New York Mets|NYM
New York Yankees|NYY||yanks
Philadelphia Phillies|PHI
Pittsburgh Pirates|PIT
San Diego Padres|SD
San Francisco Giants|SF
Seattle Mariners|SEA
St. Louis Cardinals|STL
Tampa Bay Rays|TB
Texas Rangers|TEX
Toronto Blue Jays|TOR|Blue Jays
Washington Nationals|WSH||nats
''',
  'NHL': '''
Anaheim Ducks|ANA
Boston Bruins|BOS
Buffalo Sabres|BUF
Calgary Flames|CGY
Carolina Hurricanes|CAR||canes
Chicago Blackhawks|CHI
Colorado Avalanche|COL||avs
Columbus Blue Jackets|CBJ|Blue Jackets
Dallas Stars|DAL
Detroit Red Wings|DET|Red Wings
Edmonton Oilers|EDM
Florida Panthers|FLA
Los Angeles Kings|LA LAK
Minnesota Wild|MIN
Montreal Canadiens|MTL||habs
Nashville Predators|NSH||preds
New Jersey Devils|NJ NJD
New York Islanders|NYI||isles
New York Rangers|NYR
Ottawa Senators|OTT||sens
Philadelphia Flyers|PHI
Pittsburgh Penguins|PIT||pens
San Jose Sharks|SJ SJS
Seattle Kraken|SEA
St. Louis Blues|STL
Tampa Bay Lightning|TB TBL||bolts
Toronto Maple Leafs|TOR|Maple Leafs|leafs
Utah Mammoth|UTA
Vancouver Canucks|VAN
Vegas Golden Knights|VGK|Golden Knights
Washington Capitals|WSH||caps
Winnipeg Jets|WPG
''',
};

/// One competition in the public score feed. [path] is its address there.
class League {
  const League(this.path, this.name, this.sport);
  final String path;
  final String name;
  final String sport;
}

/// Sports in the order the Sports page lists them. Basketball leads, with the
/// NBA (the owner's call, 2026-11-06).
const sports = ['Basketball', 'Football', 'Baseball', 'Hockey', 'Soccer', 'Tennis', 'Golf', 'Racing', 'Fighting', 'Rugby', 'Cricket', 'Volleyball', 'Lacrosse', 'Aussie rules', 'Field hockey'];

/// The big leagues, biggest first. Every list of games on the Sports page and
/// Home puts these first, in this order, and keeps each league's games in time
/// order; any other league follows (the owner's call, 2026-11-06).
const majorLeagues = [
  'NBA',
  'NFL',
  'MLB',
  'NHL',
  'NCAAF',
  'NCAAM',
  'World Cup',
  'Champions League',
  'Premier League',
  'UFC',
  'Formula 1',
  'La Liga',
  'MLS',
  'WNBA',
  'Bundesliga',
  'Serie A',
  'Ligue 1',
  'NASCAR Cup',
  'PGA Tour',
  'ATP',
  'WTA',
];

/// Where [league] stands among the big leagues: its place in [majorLeagues],
/// or after all of them.
int leagueRank(String? league) {
  final i = majorLeagues.indexOf(league ?? '');
  return i < 0 ? majorLeagues.length : i;
}

/// [games] with the big leagues' first, biggest first, each keeping the order
/// it came in.
List<T> bigLeaguesFirst<T>(List<T> games, String? Function(T) league) {
  final at = {for (final (i, g) in games.indexed) g: i};
  return List.of(games)..sort(
    (a, b) => switch (leagueRank(league(a)).compareTo(leagueRank(league(b)))) {
      0 => at[a]!.compareTo(at[b]!),
      final c => c,
    },
  );
}

/// Sports the score feed has no schedule for. The guide and channel names still find them.
const unscheduledSports = ['Boxing', 'Darts', 'Snooker', 'Cycling', 'Motorcycling', 'Wrestling', 'Athletics', 'Swimming', 'Skiing', 'Horse racing'];

// Where a league's mark comes from: its country's flag, or for a competition
// across countries its own logo. Both are on the score feed's image host,
// which SECURITY.md already lists for team logos and flags.
const _leagueFlags = {
  'Premier League': 'eng',
  'Championship': 'eng',
  'FA Cup': 'eng',
  'Carabao Cup': 'eng',
  'La Liga': 'esp',
  'Copa del Rey': 'esp',
  'Bundesliga': 'ger',
  'Serie A': 'ita',
  'Ligue 1': 'fra',
  'MLS': 'usa',
  'NWSL': 'usa',
  'Liga MX': 'mex',
  'Eredivisie': 'ned',
  'Primeira Liga': 'por',
  'Scottish Premiership': 'sco',
  'Super Lig': 'tur',
  'Saudi Pro League': 'ksa', 'Saudi Super Cup': 'ksa',
  'Copa Argentina': 'arg',
  'Copa de la Liga': 'arg',
  'Argentine Primera': 'arg',
  'Brasileirao': 'bra',
};
const _leagueLogos = {'Champions League': 2, 'Europa League': 2310, 'Conference League': 20296, 'Nations League': 2395};

// Shorter names for the row of leagues, so more of them fit across.
const _leagueShort = {
  'Champions League': 'Champions',
  'Europa League': 'Europa',
  'Conference League': 'Conference',
  'Premier League': 'Premier',
  'Saudi Pro League': 'Saudi',
  'Argentine Primera': 'Primera',
  'Scottish Premiership': 'Scotland',
  'Primeira Liga': 'Primeira',
  'Carabao Cup': 'Carabao',
  'CONCACAF Nations League': 'CONCACAF NL',
  'Africa Cup of Nations': 'AFCON',
  'WC Qualifying UEFA': 'WCQ UEFA',
  'WC Qualifying CONMEBOL': 'WCQ CONMEBOL',
  'WC Qualifying CONCACAF': 'WCQ CONCACAF',
  'WC Qualifying CAF': 'WCQ CAF',
  'WC Qualifying AFC': 'WCQ AFC',
};

/// A league's name as the row of leagues shows it: Champions for Champions
/// League. Titles on the page keep the full name.
String leagueShort(String league) => _leagueShort[league] ?? league;

// The competition's own logo, where the score feed's image host has one.
// Soccer by its id there, the big American leagues by their short name.
const _soccerLogos = {
  'Premier League': 23,
  'Championship': 24,
  'FA Cup': 40,
  'Carabao Cup': 41,
  'La Liga': 15,
  'Copa del Rey': 80,
  'Bundesliga': 10,
  'Serie A': 12,
  'Ligue 1': 9,
  'MLS': 19,
  'Liga MX': 22,
  'Eredivisie': 11,
  'Primeira Liga': 14,
  'Argentine Primera': 1,
  'Brasileirao': 85,
  'Libertadores': 58,
  'World Cup': 4,
  ..._leagueLogos,
};
const _usLogos = {'NFL': 'nfl', 'NBA': 'nba', 'WNBA': 'wnba', 'MLB': 'mlb', 'NHL': 'nhl'};

/// Logos the score feed gave with a league's scoreboard, by league name, for
/// competitions Vesper has no logo of its own for. Filled by the Store.
final feedLeagueLogos = <String, String>{};

/// A competition's own logo, or null when none is known. A failed one shows the sport's icon.
String? leagueLogo(String league) {
  if (_soccerLogos[league] case final id?) return 'https://a.espncdn.com/i/leaguelogos/soccer/500/$id.png';
  if (feedLeagueLogos[league] case final url?) return url;
  if (_usLogos[league] case final k?) return 'https://a.espncdn.com/i/teamlogos/leagues/500/$k.png';
  return null;
}

/// The flag of the country a league is played in, or null for one across countries.
String? leagueFlag(String league) => switch (_leagueFlags[league]) {
  final f? => 'https://a.espncdn.com/i/teamlogos/countries/500/$f.png',
  _ when league == 'CFL' => 'https://a.espncdn.com/i/teamlogos/countries/500/can.png',
  _ => const {'NFL', 'NBA', 'WNBA', 'MLB', 'NHL', 'UFL', 'NWSL'}.contains(league) || league.startsWith('NCAA') ? 'https://a.espncdn.com/i/teamlogos/countries/500/usa.png' : null,
};

/// The picture shown beside a league's name, or null for one with none.
String? leagueMark(String league) {
  final logo = _leagueLogos[league];
  if (logo != null) return 'https://a.espncdn.com/i/leaguelogos/soccer/500/$logo.png';
  if (feedLeagueLogos[league] ?? leagueLogo(league) case final url?) return url; // NBA, NFL… too (owner, 2026-12-08)
  // a competition with no flag listed takes its country's from its path (soccer/sco.2: Scotland), as the score
  // feed names them (the owner, 2026-12-22: Scottish Championship had none)
  final flag = _leagueFlags[league] ?? _countryOf(league);
  return flag == null ? null : 'https://a.espncdn.com/i/teamlogos/countries/500/$flag.png';
}

const _countries = {'eng', 'esp', 'ger', 'ita', 'fra', 'ned', 'por', 'sco', 'tur', 'ksa', 'arg', 'bra', 'mex', 'usa', 'rsa', 'ven', 'bol', 'col', 'chi', 'per', 'uru', 'ecu', 'par', 'crc', 'hon', 'gua', 'slv', 'bel', 'gre', 'aut', 'sui', 'den', 'nor', 'swe', 'jpn', 'aus', 'kor', 'chn', 'ind', 'rus'};

String? _countryOf(String league) {
  final path = leagueList.where((l) => l.name == league).firstOrNull?.path;
  if (path == null || !path.startsWith('soccer/')) return null;
  final c = path.substring(7).split('.').first;
  return _countries.contains(c) ? c : null;
}

const _mainLeagues = [
  League('football/nfl', 'NFL', 'Football'),
  League('football/college-football', 'NCAAF', 'Football'),
  League('football/ufl', 'UFL', 'Football'),
  League('football/cfl', 'CFL', 'Football'),
  League('basketball/nba', 'NBA', 'Basketball'),
  League('basketball/mens-college-basketball', 'NCAAM', 'Basketball'),
  League('basketball/wnba', 'WNBA', 'Basketball'),
  League('basketball/womens-college-basketball', 'NCAAW', 'Basketball'),
  League('basketball/nba-development', 'G League', 'Basketball'),
  League('basketball/fiba', 'FIBA', 'Basketball'),
  League('baseball/mlb', 'MLB', 'Baseball'),
  League('baseball/college-baseball', 'College Baseball', 'Baseball'),
  League('baseball/world-baseball-classic', 'World Baseball Classic', 'Baseball'),
  League('hockey/nhl', 'NHL', 'Hockey'),
  League('hockey/mens-college-hockey', 'NCAA Hockey', 'Hockey'),
  League('hockey/womens-college-hockey', 'NCAA Women\'s Hockey', 'Hockey'),
  // The big competitions first, then the other top leagues, then cups and the rest.
  League('soccer/uefa.champions', 'Champions League', 'Soccer'),
  League('soccer/eng.1', 'Premier League', 'Soccer'),
  League('soccer/esp.1', 'La Liga', 'Soccer'),
  League('soccer/ger.1', 'Bundesliga', 'Soccer'),
  League('soccer/ita.1', 'Serie A', 'Soccer'),
  League('soccer/fra.1', 'Ligue 1', 'Soccer'),
  League('soccer/usa.1', 'MLS', 'Soccer'),
  League('soccer/uefa.europa', 'Europa League', 'Soccer'),
  League('soccer/mex.1', 'Liga MX', 'Soccer'),
  League('soccer/uefa.europa.conf', 'Conference League', 'Soccer'),
  League('soccer/conmebol.libertadores', 'Libertadores', 'Soccer'),
  League('soccer/eng.fa', 'FA Cup', 'Soccer'),
  League('soccer/esp.copa_del_rey', 'Copa del Rey', 'Soccer'),
  League('soccer/eng.league_cup', 'Carabao Cup', 'Soccer'),
  League('soccer/eng.2', 'Championship', 'Soccer'),
  League('soccer/usa.nwsl', 'NWSL', 'Soccer'),
  League('soccer/ned.1', 'Eredivisie', 'Soccer'),
  League('soccer/por.1', 'Primeira Liga', 'Soccer'),
  League('soccer/sco.1', 'Scottish Premiership', 'Soccer'),
  League('soccer/tur.1', 'Super Lig', 'Soccer'),
  League('soccer/ksa.1', 'Saudi Pro League', 'Soccer'),
  League('soccer/arg.1', 'Argentine Primera', 'Soccer'),
  // Argentina's cups, on from the start (the owner, 2026-12-02: the Copa Argentina final wasn't there)
  League('soccer/arg.copa', 'Copa Argentina', 'Soccer'),
  League('soccer/arg.copa_lpf', 'Copa de la Liga', 'Soccer'),
  League('soccer/bra.1', 'Brasileirao', 'Soccer'),
  // National teams: their own competitions and qualifiers, which the score
  // feed keeps apart from friendlies (the owner's ask, 2026-11-10).
  League('soccer/uefa.nations', 'Nations League', 'Soccer'),
  League('soccer/concacaf.nations.league', 'CONCACAF Nations League', 'Soccer'),
  League('soccer/caf.nations', 'Africa Cup of Nations', 'Soccer'),
  League('soccer/fifa.worldq.uefa', 'WC Qualifying UEFA', 'Soccer'),
  League('soccer/fifa.worldq.conmebol', 'WC Qualifying CONMEBOL', 'Soccer'),
  League('soccer/fifa.worldq.concacaf', 'WC Qualifying CONCACAF', 'Soccer'),
  League('soccer/fifa.worldq.caf', 'WC Qualifying CAF', 'Soccer'),
  League('soccer/fifa.worldq.afc', 'WC Qualifying AFC', 'Soccer'),
  League('soccer/uefa.euro', 'Euro', 'Soccer'),
  League('soccer/uefa.euroq', 'Euro Qualifying', 'Soccer'),
  League('soccer/conmebol.america', 'Copa America', 'Soccer'),
  League('soccer/concacaf.gold', 'Gold Cup', 'Soccer'),
  League('soccer/afc.asian.cup', 'Asian Cup', 'Soccer'),
  League('soccer/fifa.friendly', 'Internationals', 'Soccer'),
  League('tennis/atp', 'ATP', 'Tennis'),
  League('tennis/wta', 'WTA', 'Tennis'),
  League('golf/pga', 'PGA Tour', 'Golf'),
  League('golf/lpga', 'LPGA', 'Golf'),
  League('golf/eur', 'DP World Tour', 'Golf'),
  League('golf/liv', 'LIV Golf', 'Golf'),
  League('golf/champions-tour', 'PGA Tour Champions', 'Golf'),
  League('racing/f1', 'Formula 1', 'Racing'),
  League('racing/nascar-premier', 'NASCAR Cup', 'Racing'),
  League('racing/irl', 'IndyCar', 'Racing'),
  League('racing/nascar-secondary', 'NASCAR Xfinity', 'Racing'),
  League('racing/nascar-truck', 'NASCAR Trucks', 'Racing'),
  League('mma/ufc', 'UFC', 'Fighting'),
  League('mma/pfl', 'PFL', 'Fighting'),
  League('mma/bellator', 'Bellator', 'Fighting'),
  League('rugby/289234', 'Rugby Internationals', 'Rugby'),
  League('rugby/267979', 'Premiership Rugby', 'Rugby'),
  League('rugby/180659', 'Six Nations', 'Rugby'),
  League('rugby/164205', 'Rugby World Cup', 'Rugby'),
  League('rugby-league/3', 'Rugby League', 'Rugby'),
  League('cricket/8048', 'IPL', 'Cricket'),
  League('volleyball/womens-college-volleyball', 'NCAA Women\'s Volleyball', 'Volleyball'),
  League('volleyball/mens-college-volleyball', 'NCAA Men\'s Volleyball', 'Volleyball'),
  League('lacrosse/pll', 'PLL', 'Lacrosse'),
  League('lacrosse/nll', 'NLL', 'Lacrosse'),
  League('australian-football/afl', 'AFL', 'Aussie rules'),
  League('field-hockey/womens-college-field-hockey', 'NCAA Field Hockey', 'Field hockey'),
];

/// More competitions, as Lumen's phone has them: off until chosen in Sports, Customize,
/// Choose competitions, so the score feed is not asked about them for nothing (the owner's ask, 2026-12-02).
const extraLeagues = [
  League('soccer/fifa.cwc', 'Club World Cup', 'Soccer'),
  League('soccer/esp.2', 'LaLiga 2', 'Soccer'),
  League('soccer/ita.2', 'Serie B', 'Soccer'),
  League('soccer/ger.2', '2. Bundesliga', 'Soccer'),
  League('soccer/fra.2', 'Ligue 2', 'Soccer'),
  League('soccer/eng.3', 'League One', 'Soccer'),
  League('soccer/mex.2', 'Liga de Expansión MX', 'Soccer'),
  League('soccer/mex.copa_mx', 'Copa MX', 'Soccer'),
  League('soccer/usa.usl.1', 'USL Championship', 'Soccer'),
  League('soccer/usa.open', 'U.S. Open Cup', 'Soccer'),
  League('soccer/ger.dfb_pokal', 'DFB-Pokal', 'Soccer'),
  League('soccer/ita.coppa_italia', 'Coppa Italia', 'Soccer'),
  // the super cups and more (the owner, 2026-12-22: the Supercoppa Italiana final wasn't there)
  League('soccer/ita.super_cup', 'Supercoppa Italiana', 'Soccer'),
  League('soccer/esp.super_cup', 'Supercopa de España', 'Soccer'),
  League('soccer/uefa.super_cup', 'UEFA Super Cup', 'Soccer'),
  League('soccer/fra.super_cup', 'Trophée des Champions', 'Soccer'),
  League('soccer/ger.super_cup', 'DFL-Supercup', 'Soccer'),
  League('soccer/eng.charity', 'Community Shield', 'Soccer'),
  // the rest of ESPN's football competitions (the owner, 2026-12-22: more were missing)
  League('soccer/campeones.cup', 'Campeones Cup', 'Soccer'),
  League('soccer/usa.nwsl.cup', 'NWSL Challenge Cup', 'Soccer'),
  League('soccer/uefa.wchampions', 'Women\'s Champions League', 'Soccer'),
  League('soccer/ger.playoff.relegation', 'Bundesliga Playoff', 'Soccer'),
  League('soccer/eng.w.1', 'Women\'s Super League', 'Soccer'),
  League('soccer/fifa.wcq.ply', 'World Cup Qualifying Playoffs', 'Soccer'),
  League('soccer/uefa.champions_qual', 'Champions League Qualifying', 'Soccer'),
  League('soccer/eng.w.fa', 'Women\'s FA Cup', 'Soccer'),
  League('soccer/esp.w.1', 'Liga F', 'Soccer'),
  League('soccer/fra.w.1', 'Première Ligue', 'Soccer'),
  League('soccer/ned.cup', 'KNVB Beker', 'Soccer'),
  League('soccer/sco.tennents', 'Scottish Cup', 'Soccer'),
  League('soccer/sco.cis', 'Scottish League Cup', 'Soccer'),
  League('soccer/ksa.kings.cup', 'King\'s Cup', 'Soccer'), League('tsdb/5650', 'Saudi Super Cup', 'Soccer'), // not on ESPN: TheSportsDB's (2026-12-23)
  League('soccer/por.taca.portugal', 'Taça de Portugal', 'Soccer'),
  League('soccer/caf.nations_qual', 'AFCON Qualifying', 'Soccer'),
  League('soccer/concacaf.w.gold', 'W Gold Cup', 'Soccer'),
  League('soccer/uefa.weuro', 'Women\'s Euro', 'Soccer'),
  League('soccer/uefa.euro_u21', 'Euro U21', 'Soccer'),
  League('soccer/usa.usl.l1', 'USL League One', 'Soccer'),
  League('soccer/global.finalissima', 'Finalissima', 'Soccer'),
  League('soccer/fifa.world.u20', 'U-20 World Cup', 'Soccer'), League('soccer/fifa.wwc', 'Women\'s World Cup', 'Soccer'),
  League('soccer/caf.championship', 'African Nations Championship', 'Soccer'),
  League('soccer/uefa.europa_qual', 'Europa League Qualifying', 'Soccer'),
  League('soccer/uefa.europa.conf_qual', 'Conference League Qualifying', 'Soccer'),
  League('soccer/fifa.intercontinental_cup', 'Intercontinental Cup', 'Soccer'),
  League('soccer/ned.supercup', 'Johan Cruyff Shield', 'Soccer'),
  League('soccer/eng.trophy', 'EFL Trophy', 'Soccer'),
  League('soccer/sco.2', 'Scottish Championship', 'Soccer'),
  League('soccer/ned.2', 'Eerste Divisie', 'Soccer'),
  League('soccer/conmebol.recopa', 'Recopa Sudamericana', 'Soccer'),
  League('soccer/arg.supercopa', 'Supercopa Argentina', 'Soccer'),
  League('soccer/bra.2', 'Série B', 'Soccer'),
  League('soccer/bra.supercopa_do_brazil', 'Supercopa do Brasil', 'Soccer'),
  League('soccer/bra.camp.carioca', 'Campeonato Carioca', 'Soccer'),
  League('soccer/bra.camp.paulista', 'Campeonato Paulista', 'Soccer'),
  League('soccer/ven.1', 'Venezuelan Primera División', 'Soccer'),
  League('soccer/bol.1', 'Bolivian Liga Profesional', 'Soccer'),
  League('soccer/mex.campeon', 'Campeón de Campeones', 'Soccer'),
  League('soccer/concacaf.central.american.cup', 'Central American Cup', 'Soccer'),
  League('soccer/global.gulf_cup', 'Arabian Gulf Cup', 'Soccer'),
  League('soccer/caf.champions', 'CAF Champions League', 'Soccer'),
  League('soccer/caf.confed', 'CAF Confederation Cup', 'Soccer'),
  League('soccer/rsa.1', 'South African Premiership', 'Soccer'),
  League('soccer/afc.champions', 'AFC Champions League Elite', 'Soccer'),
  League('soccer/afc.cup', 'AFC Champions League Two', 'Soccer'),
  League('soccer/eng.4', 'League Two', 'Soccer'),
  League('soccer/eng.5', 'National League', 'Soccer'),
  League('soccer/arg.2', 'Primera Nacional', 'Soccer'),
  League('soccer/chn.1', 'Chinese Super League', 'Soccer'),
  League('soccer/ind.1', 'Indian Super League', 'Soccer'),
  League('soccer/rus.1', 'Russian Premier League', 'Soccer'),
  League('soccer/fra.coupe_de_france', 'Coupe de France', 'Soccer'),
  League('soccer/conmebol.sudamericana', 'Sudamericana', 'Soccer'),
  League('soccer/concacaf.champions', 'Concacaf Champions Cup', 'Soccer'),
  League('soccer/concacaf.leagues.cup', 'Leagues Cup', 'Soccer'),
  League('soccer/bra.copa_do_brazil', 'Copa do Brasil', 'Soccer'),
  League('soccer/col.1', 'Liga BetPlay', 'Soccer'),
  League('soccer/chi.1', 'Primera División de Chile', 'Soccer'),
  League('soccer/per.1', 'Liga 1 Perú', 'Soccer'),
  League('soccer/uru.1', 'Primera División de Uruguay', 'Soccer'),
  League('soccer/ecu.1', 'LigaPro Ecuador', 'Soccer'),
  League('soccer/par.1', 'Primera División de Paraguay', 'Soccer'),
  League('soccer/crc.1', 'Primera División de Costa Rica', 'Soccer'),
  League('soccer/hon.1', 'Liga Nacional de Honduras', 'Soccer'),
  League('soccer/gua.1', 'Liga Nacional de Guatemala', 'Soccer'),
  League('soccer/slv.1', 'Primera División de El Salvador', 'Soccer'),
  League('soccer/bel.1', 'Belgian Pro League', 'Soccer'),
  League('soccer/gre.1', 'Greek Super League', 'Soccer'),
  League('soccer/aut.1', 'Austrian Bundesliga', 'Soccer'),
  League('soccer/sui.1', 'Swiss Super League', 'Soccer'),
  League('soccer/den.1', 'Danish Superliga', 'Soccer'),
  League('soccer/nor.1', 'Eliteserien', 'Soccer'),
  League('soccer/swe.1', 'Allsvenskan', 'Soccer'),
  League('soccer/jpn.1', 'J1 League', 'Soccer'),
  League('soccer/aus.1', 'A-League', 'Soccer'),
  League('tsdb/4689', 'K League 1', 'Soccer'), // not on ESPN: TheSportsDB's (2026-12-25)
  League('soccer/club.friendly', 'Club Friendlies', 'Soccer'),
];

/// Every competition this app knows, the usual ones first.
const leagueList = [..._mainLeagues, ...extraLeagues];

/// Words a person types for a sport, and that channels and listings use for it.
/// Leagues with their own name, like UFC, are found through their league.
const sportWords = <String, List<String>>{
  'Tennis': ['tennis', 'atp', 'wta', 'grand slam'],
  'Golf': ['golf', 'pga', 'lpga'],
  'Racing': ['racing', 'motorsport', 'f1', 'formula 1', 'formula one', 'nascar', 'indycar', 'grand prix'],
  'Fighting': ['fighting', 'fight', 'ufc', 'mma', 'bellator', 'pfl'],
  'Rugby': ['rugby'],
  'Cricket': ['cricket', 'ipl', 'ashes'],
  'Volleyball': ['volleyball'],
  'Lacrosse': ['lacrosse', 'pll', 'nll'],
  'Aussie rules': ['afl', 'aussie rules', 'australian football'],
  'Field hockey': ['field hockey'],
  'Soccer': ['soccer', 'football league', 'liga'],
  'Football': ['nfl', 'ncaaf', 'college football'],
  'Basketball': ['basketball', 'nba', 'wnba', 'ncaam'],
  'Baseball': ['baseball', 'mlb'],
  'Hockey': ['hockey', 'nhl'],
  'Boxing': ['boxing', 'fight night'],
  'Darts': ['darts', 'pdc'],
  'Snooker': ['snooker'],
  'Cycling': ['cycling', 'tour de france', 'giro', 'vuelta'],
  'Motorcycling': ['motogp', 'superbike'],
  'Wrestling': ['wwe', 'wrestling', 'aew'],
  'Athletics': ['athletics', 'diamond league', 'marathon'],
  'Swimming': ['swimming'],
  'Skiing': ['skiing', 'alpine ski', 'biathlon'],
  'Horse racing': ['horse racing', 'racecourse', 'derby day'],
};

/// Other names for big events, as they appear on schedules.
const eventAliases = <String, String>{'french open': 'roland garros', 'aussie open': 'australian open', 'aus open': 'australian open', 'indian wells': 'bnp paribas open', 'f1': 'formula 1', 'formula one': 'formula 1'};

List<Team> _build() {
  final out = <Team>[];
  _data.forEach((league, block) {
    for (final line in block.trim().split('\n')) {
      final p = line.trim().split('|');
      final name = p[0];
      final abbrs = p[1].split(' ');
      final nick = p.length > 2 && p[2].isNotEmpty ? p[2] : name.split(' ').last;
      final city = name.substring(0, name.length - nick.length).trim();
      out.add(
        Team(
          league,
          name,
          abbrs.first,
          nick,
          {
            norm(name),
            norm(nick),
            if (city.isNotEmpty) norm(city),
            for (final a in abbrs) a.toLowerCase(),
            if (p.length > 3)
              for (final a in p[3].split(',')) norm(a),
          }.toList(),
        ),
      );
    }
  });
  return out;
}

final teams = _build();
