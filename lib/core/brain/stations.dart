import '../sources/normalize.dart';
import 'station_list_a.dart';
import 'station_list_b.dart';

/// Facts about US TV stations, regional sports channels and national channels,
/// written for Vesper from public records: a call sign, its network and the city
/// it serves. Nothing here is a stream; For You only finds these among a
/// person's own channels.

/// Broadcast networks a local station carries, in For You's order, with the
/// names providers write them by.
const localNetworks = <String, List<String>>{
  'abc': ['abc'],
  'cbs': ['cbs'],
  'nbc': ['nbc'],
  'fox': ['fox'],
  'cw': ['cw', 'the cw'],
  'pbs': ['pbs'],
  'mynetwork': ['mynetwork', 'mynetworktv', 'my network', 'mytv', 'my9'],
  'univision': ['univision'],
  'telemundo': ['telemundo'],
  'unimas': ['unimas'],
  'estrella': ['estrella', 'estrella tv'],
};

/// How a network reads on screen.
const networkNames = {
  'abc': 'ABC', 'cbs': 'CBS', 'nbc': 'NBC', 'fox': 'FOX', 'cw': 'CW', 'pbs': 'PBS', 'mynetwork': 'MyNetwork',
  'univision': 'Univision', 'telemundo': 'Telemundo', 'unimas': 'UniMás', 'estrella': 'Estrella', 'ind': 'Independent',
};

class Station {
  const Station(this.call, this.network, this.city, this.state, this.brands);
  final String call;
  final String network;
  final String city;
  final String state;

  /// On-air names distinctive enough to find the station alone.
  final List<String> brands;
}

// call|network|city|state|brands, comma separated. Brands only where the name
// could not be any other station: `NBC Bay Area`, not `News 4`.
const _stations = '$stationRowsA$stationRowsB';

List<Station>? _stationList;
List<Station> get usStations => _stationList ??= [
  for (final line in _stations.trim().split('\n'))
    if (line.split('|') case [final call, final net, final city, final st, final brands])
      Station(call, net, city, st, [for (final b in brands.split(',')) if (b.trim().isNotEmpty) norm(b)]),
];

Map<String, Station>? _byCall;
Map<String, Station> get stationsByCall => _byCall ??= {for (final s in usStations) s.call: s};

List<(List<String>, Station)>? _brands;

/// Each brand as its words, longest first, so `nbc bay area` wins over `nbc`.
List<(List<String>, Station)> get stationBrands => _brands ??= [
  for (final s in usStations)
    for (final b in s.brands) (b.split(' '), s),
]..sort((a, b) => b.$1.length.compareTo(a.$1.length));

/// A regional sports channel: the market it serves and the teams it carries.
class Regional {
  const Regional(this.key, this.name, this.city, this.state, this.aliases, this.teams);
  final String key;
  final String name;
  final String city;
  final String state;
  final List<String> aliases;

  /// Team keys as `Team.key` writes them, such as `NBA:GS`.
  final List<String> teams;
}

const regionals = [
  Regional('nbcs bay area', 'NBC Sports Bay Area', 'San Francisco', 'CA', ['nbc sports bay area', 'nbcs bay area', 'nbcsba', 'csn bay area', 'comcast sportsnet bay area'], ['NBA:GS', 'MLB:SF']),
  Regional('nbcs california', 'NBC Sports California', 'Sacramento', 'CA', ['nbc sports california', 'nbcs california', 'nbcsca', 'csn california'], ['NBA:SAC', 'NHL:SJ', 'MLB:ATH']),
  Regional('sportsnet la', 'Spectrum SportsNet LA', 'Los Angeles', 'CA', ['spectrum sportsnet la', 'sportsnet la'], ['MLB:LAD']),
  Regional('spectrum sportsnet', 'Spectrum SportsNet', 'Los Angeles', 'CA', ['spectrum sportsnet'], ['NBA:LAL']),
  Regional('fdsn socal', 'FanDuel Sports Network SoCal', 'Los Angeles', 'CA', ['fanduel sports network socal', 'fanduel sports socal', 'bally sports socal', 'fox sports west', 'bally sports west'], ['NHL:LA', 'NHL:ANA', 'MLB:LAA']),
  Regional('fdsn detroit', 'FanDuel Sports Network Detroit', 'Detroit', 'MI', ['fanduel sports network detroit', 'fanduel sports detroit', 'bally sports detroit', 'fox sports detroit'], ['NBA:DET', 'NHL:DET', 'MLB:DET']),
  Regional('fdsn florida', 'FanDuel Sports Network Florida', 'Miami', 'FL', ['fanduel sports network florida', 'fanduel sports florida', 'bally sports florida', 'fox sports florida'], ['NBA:MIA', 'MLB:MIA']),
  Regional('fdsn sun', 'FanDuel Sports Network Sun', 'Tampa', 'FL', ['fanduel sports network sun', 'fanduel sports sun', 'bally sports sun', 'fox sports sun', 'sun sports'], ['NHL:TB', 'MLB:TB', 'NBA:ORL']),
  Regional('fdsn ohio', 'FanDuel Sports Network Ohio', 'Cincinnati', 'OH', ['fanduel sports network ohio', 'fanduel sports ohio', 'bally sports ohio', 'fox sports ohio'], ['MLB:CIN', 'NBA:CLE', 'NHL:CBJ']),
  Regional('fdsn great lakes', 'FanDuel Sports Network Great Lakes', 'Cleveland', 'OH', ['fanduel sports network great lakes', 'fanduel sports great lakes', 'bally sports great lakes', 'sportstime ohio'], ['MLB:CLE']),
  Regional('fdsn indiana', 'FanDuel Sports Network Indiana', 'Indianapolis', 'IN', ['fanduel sports network indiana', 'fanduel sports indiana', 'bally sports indiana', 'fox sports indiana'], ['NBA:IND']),
  Regional('fdsn kansas city', 'FanDuel Sports Network Kansas City', 'Kansas City', 'MO', ['fanduel sports network kansas city', 'fanduel sports kansas city', 'bally sports kansas city', 'fox sports kansas city'], ['MLB:KC']),
  Regional('fdsn midwest', 'FanDuel Sports Network Midwest', 'St. Louis', 'MO', ['fanduel sports network midwest', 'fanduel sports midwest', 'bally sports midwest', 'fox sports midwest'], ['MLB:STL', 'NHL:STL']),
  Regional('fdsn new orleans', 'FanDuel Sports Network New Orleans', 'New Orleans', 'LA', ['fanduel sports network new orleans', 'fanduel sports new orleans', 'bally sports new orleans'], ['NBA:NO']),
  Regional('fdsn north', 'FanDuel Sports Network North', 'Minneapolis', 'MN', ['fanduel sports network north', 'fanduel sports north', 'bally sports north', 'fox sports north'], ['MLB:MIN', 'NHL:MIN', 'NBA:MIN']),
  Regional('fdsn oklahoma', 'FanDuel Sports Network Oklahoma', 'Oklahoma City', 'OK', ['fanduel sports network oklahoma', 'fanduel sports oklahoma', 'bally sports oklahoma', 'fox sports oklahoma'], ['NBA:OKC']),
  Regional('fdsn south', 'FanDuel Sports Network South', 'Atlanta', 'GA', ['fanduel sports network south', 'fanduel sports south', 'bally sports south', 'fox sports south'], ['NBA:MEM', 'NBA:CHA', 'NHL:CAR']),
  Regional('fdsn southeast', 'FanDuel Sports Network Southeast', 'Atlanta', 'GA', ['fanduel sports network southeast', 'fanduel sports southeast', 'bally sports southeast', 'fox sports southeast'], ['MLB:ATL', 'NBA:ATL']),
  Regional('fdsn southwest', 'FanDuel Sports Network Southwest', 'Dallas', 'TX', ['fanduel sports network southwest', 'fanduel sports southwest', 'bally sports southwest', 'fox sports southwest'], ['NBA:DAL', 'NHL:DAL', 'MLB:TEX']),
  Regional('fdsn wisconsin', 'FanDuel Sports Network Wisconsin', 'Milwaukee', 'WI', ['fanduel sports network wisconsin', 'fanduel sports wisconsin', 'bally sports wisconsin', 'fox sports wisconsin'], ['NBA:MIL', 'MLB:MIL']),
  Regional('yes', 'YES Network', 'New York', 'NY', ['yes network', 'yes net'], ['MLB:NYY', 'NBA:BKN']),
  Regional('sny', 'SNY', 'New York', 'NY', ['sny', 'sportsnet new york'], ['MLB:NYM']),
  Regional('msg', 'MSG', 'New York', 'NY', ['msg', 'msg network', 'madison square garden network'], ['NBA:NY', 'NHL:NYR']),
  Regional('msg sportsnet', 'MSG Sportsnet', 'New York', 'NY', ['msg sportsnet', 'msg plus', 'msg 2', 'msg2'], ['NHL:NYI', 'NHL:NJ']),
  Regional('nesn', 'NESN', 'Boston', 'MA', ['nesn', 'nesn plus', 'new england sports network'], ['MLB:BOS', 'NHL:BOS']),
  Regional('nbcs boston', 'NBC Sports Boston', 'Boston', 'MA', ['nbc sports boston', 'nbcs boston', 'csn new england'], ['NBA:BOS']),
  Regional('chsn', 'Chicago Sports Network', 'Chicago', 'IL', ['chicago sports network', 'chsn', 'nbc sports chicago', 'nbcs chicago'], ['NBA:CHI', 'NHL:CHI', 'MLB:CHW']),
  Regional('marquee', 'Marquee Sports Network', 'Chicago', 'IL', ['marquee sports network', 'marquee sports', 'marquee'], ['MLB:CHC']),
  Regional('nbcs philadelphia', 'NBC Sports Philadelphia', 'Philadelphia', 'PA', ['nbc sports philadelphia', 'nbcs philadelphia', 'nbcs philly', 'csn philly', 'csn philadelphia'], ['MLB:PHI', 'NBA:PHI', 'NHL:PHI']),
  Regional('monumental', 'Monumental Sports Network', 'Washington', 'DC', ['monumental sports network', 'monumental sports', 'nbc sports washington'], ['NBA:WAS', 'NHL:WSH']),
  Regional('masn', 'MASN', 'Baltimore', 'MD', ['masn', 'masn2', 'mid atlantic sports network'], ['MLB:BAL', 'MLB:WSH']),
  Regional('sportsnet pittsburgh', 'SportsNet Pittsburgh', 'Pittsburgh', 'PA', ['sportsnet pittsburgh', 'att sportsnet pittsburgh', 'root sports pittsburgh'], ['MLB:PIT', 'NHL:PIT']),
  Regional('root northwest', 'Root Sports Northwest', 'Seattle', 'WA', ['root sports northwest', 'root sports nw', 'root sports'], ['MLB:SEA', 'NHL:SEA']),
  Regional('space city', 'Space City Home Network', 'Houston', 'TX', ['space city home network', 'space city', 'att sportsnet southwest'], ['MLB:HOU', 'NBA:HOU']),
  Regional('altitude', 'Altitude Sports', 'Denver', 'CO', ['altitude sports', 'altitude'], ['NBA:DEN', 'NHL:COL']),
];

/// A channel every US package carries, in the part of For You it belongs to.
class National {
  const National(this.key, this.name, this.part, this.aliases);
  final String key;
  final String name;

  /// `sports`, `news`, `entertainment` or `premium`.
  final String part;
  final List<String> aliases;
}

const nationals = [
  National('espn', 'ESPN', 'sports', ['espn', 'espn usa']),
  National('espn2', 'ESPN2', 'sports', ['espn2', 'espn 2']),
  National('espnu', 'ESPNU', 'sports', ['espnu', 'espn u']),
  National('espnews', 'ESPNews', 'sports', ['espnews', 'espn news']),
  National('fs1', 'FS1', 'sports', ['fs1', 'fox sports 1', 'fox sports one']),
  National('fs2', 'FS2', 'sports', ['fs2', 'fox sports 2']),
  National('tnt', 'TNT', 'sports', ['tnt']),
  National('tbs', 'TBS', 'sports', ['tbs']),
  National('trutv', 'truTV', 'sports', ['trutv', 'tru tv']),
  National('usa', 'USA Network', 'sports', ['usa network', 'usa']),
  National('cbssn', 'CBS Sports Network', 'sports', ['cbs sports network', 'cbssn', 'cbs sports']),
  National('nba tv', 'NBA TV', 'sports', ['nba tv', 'nbatv']),
  National('nfl network', 'NFL Network', 'sports', ['nfl network', 'nfl net']),
  National('nfl redzone', 'NFL RedZone', 'sports', ['nfl redzone', 'redzone', 'red zone']),
  National('mlb network', 'MLB Network', 'sports', ['mlb network', 'mlb net']),
  National('nhl network', 'NHL Network', 'sports', ['nhl network']),
  National('golf', 'Golf Channel', 'sports', ['golf channel', 'golf']),
  National('tennis', 'Tennis Channel', 'sports', ['tennis channel']),
  National('btn', 'Big Ten Network', 'sports', ['big ten network', 'btn']),
  National('sec', 'SEC Network', 'sports', ['sec network']),
  National('acc', 'ACC Network', 'sports', ['acc network']),
  National('cnn', 'CNN', 'news', ['cnn']),
  National('fox news', 'Fox News', 'news', ['fox news', 'fox news channel', 'fnc']),
  National('msnbc', 'MSNBC', 'news', ['msnbc', 'ms now']),
  National('cnbc', 'CNBC', 'news', ['cnbc']),
  National('fox business', 'Fox Business', 'news', ['fox business', 'fox business network', 'fbn']),
  National('bloomberg', 'Bloomberg', 'news', ['bloomberg', 'bloomberg tv']),
  National('newsnation', 'NewsNation', 'news', ['newsnation', 'news nation']),
  National('cbs news', 'CBS News', 'news', ['cbs news', 'cbs news 24 7', 'cbsn']),
  National('abc news', 'ABC News Live', 'news', ['abc news live', 'abc news']),
  National('nbc news', 'NBC News Now', 'news', ['nbc news now', 'nbc news']),
  National('weather', 'Weather Channel', 'news', ['weather channel', 'the weather channel', 'twc']),
  National('history', 'History', 'entertainment', ['history', 'history channel']),
  National('discovery', 'Discovery', 'entertainment', ['discovery', 'discovery channel']),
  National('ae', 'A&E', 'entertainment', ['a e', 'ae', 'a and e']),
  National('amc', 'AMC', 'entertainment', ['amc']),
  National('fx', 'FX', 'entertainment', ['fx']),
  National('fxx', 'FXX', 'entertainment', ['fxx']),
  National('bravo', 'Bravo', 'entertainment', ['bravo']),
  National('e', 'E!', 'entertainment', ['e', 'e entertainment']),
  National('food', 'Food Network', 'entertainment', ['food network', 'food']),
  National('hgtv', 'HGTV', 'entertainment', ['hgtv']),
  National('tlc', 'TLC', 'entertainment', ['tlc']),
  National('travel', 'Travel Channel', 'entertainment', ['travel channel', 'travel']),
  National('paramount', 'Paramount Network', 'entertainment', ['paramount network', 'paramount']),
  National('comedy central', 'Comedy Central', 'entertainment', ['comedy central']),
  National('freeform', 'Freeform', 'entertainment', ['freeform']),
  National('hallmark', 'Hallmark', 'entertainment', ['hallmark', 'hallmark channel']),
  National('lifetime', 'Lifetime', 'entertainment', ['lifetime']),
  National('syfy', 'Syfy', 'entertainment', ['syfy']),
  National('nat geo', 'National Geographic', 'entertainment', ['national geographic', 'nat geo', 'natgeo']),
  National('animal planet', 'Animal Planet', 'entertainment', ['animal planet']),
  National('id', 'Investigation Discovery', 'entertainment', ['investigation discovery', 'id']),
  National('bet', 'BET', 'entertainment', ['bet']),
  National('mtv', 'MTV', 'entertainment', ['mtv']),
  National('vh1', 'VH1', 'entertainment', ['vh1']),
  National('cartoon', 'Cartoon Network', 'entertainment', ['cartoon network']),
  National('disney', 'Disney Channel', 'entertainment', ['disney channel', 'disney']),
  National('nick', 'Nickelodeon', 'entertainment', ['nickelodeon', 'nick']),
  National('hbo', 'HBO', 'premium', ['hbo']),
  National('showtime', 'Showtime', 'premium', ['showtime', 'paramount with showtime']),
  National('starz', 'Starz', 'premium', ['starz']),
  National('cinemax', 'Cinemax', 'premium', ['cinemax']),
  National('mgm', 'MGM+', 'premium', ['mgm', 'mgm plus', 'epix']),
];

/// Where a team plays, for teams whose name is not a city Vesper knows.
const teamHomes = {
  'NBA:GS': 'San Francisco|CA', 'NFL:SF': 'San Francisco|CA', 'NHL:SJ': 'San Jose|CA', 'MLB:ATH': 'Sacramento|CA',
  'NFL:NE': 'Boston|MA', 'NBA:MIN': 'Minneapolis|MN', 'NFL:MIN': 'Minneapolis|MN', 'MLB:MIN': 'Minneapolis|MN', 'NHL:MIN': 'St. Paul|MN',
  'NBA:IND': 'Indianapolis|IN', 'NFL:TEN': 'Nashville|TN', 'NFL:CAR': 'Charlotte|NC', 'NHL:CAR': 'Raleigh|NC',
  'NFL:ARI': 'Phoenix|AZ', 'MLB:ARI': 'Phoenix|AZ', 'NBA:UTA': 'Salt Lake City|UT', 'NHL:UTA': 'Salt Lake City|UT',
  'MLB:COL': 'Denver|CO', 'NHL:COL': 'Denver|CO', 'MLB:TEX': 'Arlington|TX', 'NHL:FLA': 'Miami|FL', 'NHL:VGK': 'Las Vegas|NV',
  'NFL:TB': 'Tampa|FL', 'MLB:TB': 'St. Petersburg|FL', 'NHL:TB': 'Tampa|FL', 'NBA:BKN': 'Brooklyn|NY', 'NHL:NJ': 'Newark|NJ',
  'NFL:NYG': 'Newark|NJ', 'NFL:NYJ': 'Newark|NJ', 'NBA:WAS': 'Washington|DC', 'NFL:WSH': 'Washington|DC', 'MLB:WSH': 'Washington|DC', 'NHL:WSH': 'Washington|DC',
  'NBA:LAC': 'Los Angeles|CA', 'NHL:LA': 'Los Angeles|CA', 'NFL:LAC': 'Los Angeles|CA', 'NFL:LAR': 'Los Angeles|CA',
  'NFL:GB': 'Green Bay|WI', 'NFL:DAL': 'Arlington|TX', 'NFL:LV': 'Las Vegas|NV', 'NHL:ANA': 'Anaheim|CA', 'MLB:LAA': 'Anaheim|CA',
  'NBA:NO': 'New Orleans|LA', 'NFL:NO': 'New Orleans|LA', 'NBA:POR': 'Portland|OR', 'NBA:SA': 'San Antonio|TX',
};
