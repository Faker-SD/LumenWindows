import '../sources/normalize.dart';

// The names guides use for a competition, beyond Vesper's own. A guide that
// shows the competition during a game is a lead for its feed, written as the
// guide writes it: LaLiga, Liga de Campeones, Bundesliiga. Normalized words.

const _also = <String, List<String>>{
  'Champions League': ['champions league', 'liga de campeones', 'ligue des champions', 'uefa champions', 'ucl'],
  'Premier League': ['premier league', 'epl', 'barclays premier', 'valioliiga'],
  'La Liga': ['la liga', 'laliga', 'liga ea sports', 'primera division', 'la ligan'],
  'Bundesliga': ['bundesliga', 'bundesliiga', 'bundesligan', '1 bundesliga', 'bundesligaen'],
  'Serie A': ['serie a'],
  'Ligue 1': ['ligue 1', 'ligue1'],
  'MLS': ['mls', 'major league soccer'],
  'Europa League': ['europa league', 'liga europa', 'uefa europa'],
  'Conference League': ['conference league'],
  'Nations League': ['uefa nations league', 'nations league', 'liga de naciones uefa', 'ligue des nations', 'nations league uefa'],
  'CONCACAF Nations League': ['concacaf nations league', 'liga de naciones concacaf', 'liga de naciones de la concacaf'],
  'Africa Cup of Nations': ['africa cup of nations', 'afcon', 'can 2025', 'can 2027', 'copa africana', 'coupe d afrique', 'totalenergies afcon'],
  'WC Qualifying UEFA': ['world cup qualifier', 'world cup qualifying', 'wc qualifier', 'eliminatorias', 'qualificazioni mondiali', 'wm qualifikation'],
  'WC Qualifying CONMEBOL': ['eliminatorias sudamericanas', 'eliminatorias conmebol', 'world cup qualifier', 'world cup qualifying'],
  'WC Qualifying CONCACAF': ['eliminatorias concacaf', 'world cup qualifier', 'world cup qualifying'],
  'WC Qualifying CAF': ['world cup qualifier', 'world cup qualifying', 'eliminatoires'],
  'WC Qualifying AFC': ['world cup qualifier', 'world cup qualifying'],
  'Euro': ['euro 2028', 'uefa euro', 'eurocopa', 'european championship'],
  'Euro Qualifying': ['euro qualifier', 'euro qualifying', 'clasificacion eurocopa'],
  'Copa America': ['copa america'],
  'Gold Cup': ['gold cup', 'copa oro'],
  'Asian Cup': ['asian cup', 'afc asian cup'],
  'Liga MX': ['liga mx', 'liga bbva mx', 'futbol mexicano'],
  'Libertadores': ['libertadores', 'copa libertadores'],
  'FA Cup': ['fa cup'],
  'Copa del Rey': ['copa del rey'],
  'Carabao Cup': ['carabao cup', 'efl cup', 'league cup'],
  'Championship': ['efl championship', 'sky bet championship'],
  'Eredivisie': ['eredivisie'],
  'Primeira Liga': ['primeira liga', 'liga portugal'],
  'Scottish Premiership': ['scottish premiership', 'spfl'],
  'Super Lig': ['super lig', 'superlig', 'trendyol super lig'],
  'Saudi Pro League': ['saudi pro league', 'roshn saudi', 'saudi league'],
  'Argentine Primera': ['liga profesional', 'primera argentina', 'lpf', 'primera division argentina', 'futbol argentino'],
  'Brasileirao': ['brasileirao', 'serie a brasil', 'brasileiro', 'campeonato brasileiro'],
  'NBA': ['nba', 'nba basketball'],
  'NFL': ['nfl', 'football night', 'sunday night football', 'monday night football', 'thursday night football'],
  'NHL': ['nhl'],
  'MLB': ['mlb'],
  'WNBA': ['wnba'],
  'NCAAF': ['college football', 'ncaaf'],
  'NCAAM': ['college basketball', 'ncaab'],
  'UFC': ['ufc'],
  'Formula 1': ['formula 1', 'formula one', 'f1 grand prix'],
};

/// Every name a guide may give [league], normalized, its own first.
List<String> leagueNames(String league) => {norm(league), ...?_also[league]}.where((n) => n.isNotEmpty).toList();

/// True when a normalized guide title names [league] as a whole word or words.
bool leagueNamed(String title, String league) => leagueNames(league).any((n) => RegExp('\\b${RegExp.escape(n)}\\b').hasMatch(title));

/// A channel name that sounds like sport, so one team's name in its guide
/// means that game rather than, say, huskies on a nature channel.
final sportyChannel = RegExp(r'\b(sport|sports|espn|bein|dazn|tnt|tsn|sportsnet|eurosport|arena|nba|nfl|nhl|mlb|ncaa|tennis|golf|fight|ppv|event|bally|nesn|msg|yes|sec|acc|btn|fs1|fs2|cbssn|supersport|canal sport)\b');
