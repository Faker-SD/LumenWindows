import 'dart:math' as math;

import '../sources/normalize.dart';

/// A US city For You can measure from. Vesper's own list, so where a person
/// lives never leaves the device.
class Place {
  const Place(this.name, this.state, this.lat, this.lon);
  final String name;
  final String state;
  final double lat;
  final double lon;
  String get label => '$name, $state';
  @override
  String toString() => label;
}

const usStates = {
  'AL': 'Alabama', 'AK': 'Alaska', 'AZ': 'Arizona', 'AR': 'Arkansas', 'CA': 'California', 'CO': 'Colorado', 'CT': 'Connecticut',
  'DE': 'Delaware', 'DC': 'District of Columbia', 'FL': 'Florida', 'GA': 'Georgia', 'HI': 'Hawaii', 'ID': 'Idaho', 'IL': 'Illinois',
  'IN': 'Indiana', 'IA': 'Iowa', 'KS': 'Kansas', 'KY': 'Kentucky', 'LA': 'Louisiana', 'ME': 'Maine', 'MD': 'Maryland',
  'MA': 'Massachusetts', 'MI': 'Michigan', 'MN': 'Minnesota', 'MS': 'Mississippi', 'MO': 'Missouri', 'MT': 'Montana',
  'NE': 'Nebraska', 'NV': 'Nevada', 'NH': 'New Hampshire', 'NJ': 'New Jersey', 'NM': 'New Mexico', 'NY': 'New York',
  'NC': 'North Carolina', 'ND': 'North Dakota', 'OH': 'Ohio', 'OK': 'Oklahoma', 'OR': 'Oregon', 'PA': 'Pennsylvania',
  'RI': 'Rhode Island', 'SC': 'South Carolina', 'SD': 'South Dakota', 'TN': 'Tennessee', 'TX': 'Texas', 'UT': 'Utah',
  'VT': 'Vermont', 'VA': 'Virginia', 'WA': 'Washington', 'WV': 'West Virginia', 'WI': 'Wisconsin', 'WY': 'Wyoming',
};

// Pacific, Mountain, Alaska and Hawaii time: national channels' West feeds suit them.
const _westStates = {'WA', 'OR', 'CA', 'NV', 'ID', 'MT', 'WY', 'UT', 'CO', 'AZ', 'NM', 'AK', 'HI'};

bool westOf(String state) => _westStates.contains(state);

/// West when the device's own clock is on Mountain time or further west.
/// The zone's name decides first, because Mountain summer time (UTC-6) shares
/// its offset with Central standard time.
bool westByClock([DateTime? at]) {
  final t = at ?? DateTime.now();
  final name = t.timeZoneName.toLowerCase();
  if (RegExp(r'pacific|mountain|alaska|hawaii|arizona|^p[sd]t$|^m[sd]t$|^ak[sd]t$|^hst$').hasMatch(name)) return true;
  if (RegExp(r'eastern|central|atlantic|^e[sd]t$|^c[sd]t$').hasMatch(name)) return false;
  return t.timeZoneOffset.inHours <= -7;
}

// One city per line, state by state: name|lat|lon. Where a name repeats across
// states, the larger city comes first, so a name with no state finds it.
const _data = {
  'CA': 'Los Angeles|34.05|-118.24;San Diego|32.72|-117.16;San Jose|37.34|-121.89;San Francisco|37.77|-122.42;Fresno|36.74|-119.79;Sacramento|38.58|-121.49;Long Beach|33.77|-118.19;Oakland|37.80|-122.27;Bakersfield|35.37|-119.02;Anaheim|33.84|-117.91;Santa Ana|33.75|-117.87;Riverside|33.95|-117.40;Stockton|37.96|-121.29;Irvine|33.68|-117.83;Fremont|37.55|-121.99;San Bernardino|34.11|-117.29;Modesto|37.64|-120.99;Oxnard|34.20|-119.18;Glendale|34.14|-118.26;Pasadena|34.15|-118.14;Burbank|34.18|-118.31;Berkeley|37.87|-122.27;Palo Alto|37.44|-122.14;Santa Rosa|38.44|-122.71;Ventura|34.27|-119.23;Visalia|36.33|-119.29;Santa Barbara|34.42|-119.70;San Luis Obispo|35.28|-120.66;Monterey|36.60|-121.89;Salinas|36.68|-121.66;Santa Cruz|36.97|-122.03;Chico|39.73|-121.84;Redding|40.59|-122.39;Eureka|40.80|-124.16;El Centro|32.79|-115.56;Palm Springs|33.83|-116.55;Walnut Creek|37.91|-122.06;Daly City|37.69|-122.47;San Mateo|37.56|-122.32;Hayward|37.67|-122.08;Vallejo|38.10|-122.26;Concord|37.98|-122.03;Merced|37.30|-120.48;Torrance|33.84|-118.34;Santa Clarita|34.39|-118.54;Ontario|34.06|-117.65;Temecula|33.49|-117.15;Chula Vista|32.64|-117.08;Escondido|33.12|-117.09;Hanford|36.33|-119.65',
  'TX': 'Houston|29.76|-95.37;San Antonio|29.42|-98.49;Dallas|32.78|-96.80;Austin|30.27|-97.74;Fort Worth|32.76|-97.33;El Paso|31.76|-106.49;Arlington|32.74|-97.11;Corpus Christi|27.80|-97.40;Plano|33.02|-96.70;Laredo|27.51|-99.51;Lubbock|33.58|-101.86;Irving|32.81|-96.95;Garland|32.91|-96.64;Frisco|33.15|-96.82;McKinney|33.20|-96.64;Amarillo|35.22|-101.83;Brownsville|25.90|-97.50;McAllen|26.20|-98.23;Harlingen|26.19|-97.70;Killeen|31.12|-97.73;Temple|31.10|-97.34;Waco|31.55|-97.15;Midland|32.00|-102.08;Odessa|31.85|-102.37;Beaumont|30.08|-94.13;Port Arthur|29.90|-93.93;Tyler|32.35|-95.30;Longview|32.50|-94.74;Bryan|30.67|-96.37;College Station|30.63|-96.33;Abilene|32.45|-99.73;San Angelo|31.46|-100.44;Wichita Falls|33.91|-98.49;Victoria|28.81|-97.00;Sherman|33.64|-96.61;Galveston|29.30|-94.80;Sugar Land|29.62|-95.63;The Woodlands|30.17|-95.46;Round Rock|30.51|-97.68;Denton|33.21|-97.13;Nacogdoches|31.60|-94.66;Rio Grande City|26.38|-98.82',
  'FL': 'Jacksonville|30.33|-81.66;Miami|25.76|-80.19;Tampa|27.95|-82.46;Orlando|28.54|-81.38;St. Petersburg|27.77|-82.64;Hialeah|25.86|-80.28;Tallahassee|30.44|-84.28;Fort Lauderdale|26.12|-80.14;West Palm Beach|26.72|-80.05;Boca Raton|26.37|-80.13;Clearwater|27.97|-82.80;Gainesville|29.65|-82.32;Pensacola|30.42|-87.22;Fort Myers|26.64|-81.87;Cape Coral|26.56|-81.95;Naples|26.14|-81.79;Daytona Beach|29.21|-81.02;Sarasota|27.34|-82.53;Bradenton|27.50|-82.57;Lakeland|28.04|-81.95;Melbourne|28.08|-80.61;Ocala|29.19|-82.14;Panama City|30.16|-85.66;Port St. Lucie|27.27|-80.35;Key West|24.56|-81.78',
  'NY': 'New York|40.71|-74.01;Brooklyn|40.68|-73.94;Queens|40.73|-73.79;Bronx|40.84|-73.86;Staten Island|40.58|-74.15;Manhattan|40.78|-73.97;Long Island|40.79|-73.13;Hempstead|40.71|-73.62;Yonkers|40.93|-73.90;White Plains|41.03|-73.76;Buffalo|42.89|-78.88;Rochester|43.16|-77.61;Syracuse|43.05|-76.15;Albany|42.65|-73.75;Schenectady|42.81|-73.94;Troy|42.73|-73.69;Binghamton|42.10|-75.91;Utica|43.10|-75.23;Elmira|42.09|-76.81;Watertown|43.97|-75.91;Plattsburgh|44.70|-73.45;Ithaca|42.44|-76.50;Poughkeepsie|41.70|-73.92;Niagara Falls|43.09|-79.06',
  'PA': 'Philadelphia|39.95|-75.17;Pittsburgh|40.44|-80.00;Allentown|40.60|-75.49;Bethlehem|40.63|-75.37;Erie|42.13|-80.09;Reading|40.34|-75.93;Scranton|41.41|-75.66;Wilkes-Barre|41.25|-75.88;Harrisburg|40.27|-76.88;Lancaster|40.04|-76.31;York|39.96|-76.73;Johnstown|40.33|-78.92;Altoona|40.52|-78.39;State College|40.79|-77.86;Williamsport|41.24|-77.00',
  'IL': 'Chicago|41.88|-87.63;Aurora|41.76|-88.32;Naperville|41.75|-88.15;Joliet|41.53|-88.08;Rockford|42.27|-89.09;Springfield|39.78|-89.65;Peoria|40.69|-89.59;Champaign|40.12|-88.24;Urbana|40.11|-88.21;Evanston|42.05|-87.69;Decatur|39.84|-88.95;Bloomington|40.48|-88.99;Quincy|39.94|-91.41;Moline|41.51|-90.52;Rock Island|41.51|-90.58;Carbondale|37.73|-89.22;Schaumburg|42.03|-88.08',
  'OH': 'Columbus|39.96|-83.00;Cleveland|41.50|-81.69;Cincinnati|39.10|-84.51;Toledo|41.65|-83.54;Akron|41.08|-81.52;Dayton|39.76|-84.19;Youngstown|41.10|-80.65;Canton|40.80|-81.38;Lima|40.74|-84.11;Zanesville|39.94|-82.01;Sandusky|41.45|-82.71;Mansfield|40.76|-82.52;Steubenville|40.36|-80.61',
  'GA': 'Atlanta|33.75|-84.39;Augusta|33.47|-81.97;Columbus|32.46|-84.99;Macon|32.84|-83.63;Savannah|32.08|-81.09;Athens|33.96|-83.38;Albany|31.58|-84.16;Marietta|33.95|-84.55;Valdosta|30.83|-83.28',
  'NC': 'Charlotte|35.23|-80.84;Raleigh|35.78|-78.64;Greensboro|36.07|-79.79;Durham|35.99|-78.90;Winston-Salem|36.10|-80.24;Fayetteville|35.05|-78.88;Cary|35.79|-78.78;Wilmington|34.23|-77.94;High Point|35.96|-80.01;Asheville|35.60|-82.55;Greenville|35.61|-77.37;Chapel Hill|35.91|-79.06;New Bern|35.11|-77.04;Hickory|35.73|-81.34',
  'MI': 'Detroit|42.33|-83.05;Grand Rapids|42.96|-85.67;Warren|42.51|-83.01;Lansing|42.73|-84.56;Ann Arbor|42.28|-83.74;Flint|43.01|-83.69;Kalamazoo|42.29|-85.59;Saginaw|43.42|-83.95;Bay City|43.59|-83.89;Traverse City|44.76|-85.62;Marquette|46.54|-87.40;Alpena|45.06|-83.43;Battle Creek|42.32|-85.18',
  'NJ': 'Newark|40.74|-74.17;Jersey City|40.73|-74.08;Paterson|40.92|-74.17;Trenton|40.22|-74.76;Camden|39.93|-75.12;Atlantic City|39.36|-74.42;New Brunswick|40.49|-74.45;Hoboken|40.74|-74.03;Secaucus|40.79|-74.06',
  'VA': 'Virginia Beach|36.85|-75.98;Norfolk|36.85|-76.29;Richmond|37.54|-77.44;Hampton|37.03|-76.35;Portsmouth|36.84|-76.30;Newport News|37.09|-76.47;Roanoke|37.27|-79.94;Lynchburg|37.41|-79.14;Charlottesville|38.03|-78.48;Harrisonburg|38.45|-78.87;Arlington|38.88|-77.10;Alexandria|38.80|-77.05',
  'WA': 'Seattle|47.61|-122.33;Spokane|47.66|-117.43;Tacoma|47.25|-122.44;Bellevue|47.61|-122.20;Everett|47.98|-122.20;Yakima|46.60|-120.51;Olympia|47.04|-122.90;Kennewick|46.21|-119.14;Pasco|46.24|-119.10;Richland|46.29|-119.28;Bellingham|48.75|-122.48;Vancouver|45.64|-122.66',
  'AZ': 'Phoenix|33.45|-112.07;Tucson|32.22|-110.97;Mesa|33.42|-111.83;Chandler|33.31|-111.84;Scottsdale|33.49|-111.93;Glendale|33.54|-112.19;Tempe|33.43|-111.94;Flagstaff|35.20|-111.65;Yuma|32.69|-114.63',
  'MA': 'Boston|42.36|-71.06;Worcester|42.26|-71.80;Springfield|42.10|-72.59;Cambridge|42.37|-71.11;Lowell|42.63|-71.32;New Bedford|41.64|-70.93;Foxborough|42.07|-71.25',
  'TN': 'Nashville|36.16|-86.78;Memphis|35.15|-90.05;Knoxville|35.96|-83.92;Chattanooga|35.05|-85.31;Jackson|35.61|-88.81;Johnson City|36.31|-82.35;Kingsport|36.55|-82.56;Bristol|36.60|-82.19;Murfreesboro|35.85|-86.39',
  'IN': 'Indianapolis|39.77|-86.16;Fort Wayne|41.08|-85.14;Evansville|37.97|-87.57;South Bend|41.68|-86.25;Bloomington|39.17|-86.53;Gary|41.59|-87.35;Lafayette|40.42|-86.88;Terre Haute|39.47|-87.41;Muncie|40.19|-85.39',
  'MO': 'Kansas City|39.10|-94.58;St. Louis|38.63|-90.20;Springfield|37.21|-93.29;Columbia|38.95|-92.33;Independence|39.09|-94.42;Jefferson City|38.58|-92.17;Joplin|37.08|-94.51;St. Joseph|39.77|-94.85;Cape Girardeau|37.31|-89.52',
  'MD': 'Baltimore|39.29|-76.61;Annapolis|38.98|-76.49;Frederick|39.41|-77.41;Salisbury|38.36|-75.60;Hagerstown|39.64|-77.72;Bethesda|38.98|-77.10;Silver Spring|38.99|-77.03',
  'WI': 'Milwaukee|43.04|-87.91;Madison|43.07|-89.40;Green Bay|44.51|-88.01;Kenosha|42.58|-87.82;Appleton|44.26|-88.42;La Crosse|43.80|-91.24;Wausau|44.96|-89.63;Eau Claire|44.81|-91.50;Superior|46.72|-92.10;Rhinelander|45.64|-89.41',
  'CO': 'Denver|39.74|-104.99;Colorado Springs|38.83|-104.82;Aurora|39.73|-104.83;Fort Collins|40.59|-105.08;Boulder|40.01|-105.27;Pueblo|38.25|-104.61;Grand Junction|39.06|-108.55',
  'MN': 'Minneapolis|44.98|-93.27;St. Paul|44.95|-93.09;Rochester|44.02|-92.47;Duluth|46.79|-92.10;Bloomington|44.84|-93.30;Mankato|44.16|-94.00;St. Cloud|45.56|-94.16;Austin|43.67|-92.97',
  'SC': 'Columbia|34.00|-81.03;Charleston|32.78|-79.93;Greenville|34.85|-82.40;Spartanburg|34.95|-81.93;Myrtle Beach|33.69|-78.89;Florence|34.20|-79.76;Anderson|34.50|-82.65;Rock Hill|34.92|-81.03',
  'AL': 'Birmingham|33.52|-86.81;Huntsville|34.73|-86.59;Montgomery|32.37|-86.30;Mobile|30.69|-88.04;Tuscaloosa|33.21|-87.57;Dothan|31.22|-85.39;Auburn|32.61|-85.48',
  'LA': 'New Orleans|29.95|-90.07;Baton Rouge|30.45|-91.15;Shreveport|32.53|-93.75;Lafayette|30.22|-92.02;Lake Charles|30.23|-93.22;Monroe|32.51|-92.12;Alexandria|31.31|-92.45',
  'KY': 'Louisville|38.25|-85.76;Lexington|38.04|-84.50;Bowling Green|36.99|-86.44;Paducah|37.08|-88.60;Frankfort|38.20|-84.87',
  'OR': 'Portland|45.52|-122.68;Salem|44.94|-123.04;Eugene|44.05|-123.09;Medford|42.33|-122.87;Bend|44.06|-121.31',
  'OK': 'Oklahoma City|35.47|-97.52;Tulsa|36.15|-95.99;Norman|35.22|-97.44;Lawton|34.60|-98.39',
  'CT': 'Bridgeport|41.19|-73.20;New Haven|41.31|-72.92;Hartford|41.76|-72.68;Stamford|41.05|-73.54;Waterbury|41.56|-73.05;New London|41.36|-72.10',
  'UT': 'Salt Lake City|40.76|-111.89;Provo|40.23|-111.66;Ogden|41.22|-111.97;St. George|37.10|-113.58',
  'IA': 'Des Moines|41.59|-93.62;Cedar Rapids|41.98|-91.67;Davenport|41.52|-90.58;Sioux City|42.50|-96.40;Iowa City|41.66|-91.53;Waterloo|42.49|-92.34;Ottumwa|41.02|-92.41;Mason City|43.15|-93.20;Dubuque|42.50|-90.66',
  'NV': 'Las Vegas|36.17|-115.14;Henderson|36.04|-114.98;Reno|39.53|-119.81;Carson City|39.16|-119.77',
  'AR': 'Little Rock|34.75|-92.29;Fort Smith|35.39|-94.40;Fayetteville|36.06|-94.16;Jonesboro|35.84|-90.70',
  'MS': 'Jackson|32.30|-90.18;Gulfport|30.37|-89.09;Biloxi|30.40|-88.89;Hattiesburg|31.33|-89.29;Tupelo|34.26|-88.70;Meridian|32.36|-88.70;Greenwood|33.52|-90.18;Columbus|33.50|-88.43;Laurel|31.69|-89.13',
  'KS': 'Wichita|37.69|-97.34;Overland Park|38.98|-94.67;Kansas City|39.11|-94.63;Topeka|39.05|-95.68;Lawrence|38.97|-95.24;Pittsburg|37.41|-94.70',
  'NM': 'Albuquerque|35.08|-106.65;Las Cruces|32.31|-106.78;Santa Fe|35.69|-105.94;Roswell|33.39|-104.52',
  'NE': 'Omaha|41.26|-95.93;Lincoln|40.81|-96.70;Grand Island|40.93|-98.34;Kearney|40.70|-99.08;North Platte|41.12|-100.77',
  'ID': 'Boise|43.62|-116.20;Idaho Falls|43.49|-112.03;Pocatello|42.87|-112.45;Twin Falls|42.56|-114.46',
  'WV': 'Charleston|38.35|-81.63;Huntington|38.42|-82.45;Wheeling|40.06|-80.72;Morgantown|39.63|-79.96;Parkersburg|39.27|-81.56;Clarksburg|39.28|-80.34;Bluefield|37.27|-81.22;Beckley|37.78|-81.19',
  'HI': 'Honolulu|21.31|-157.86;Hilo|19.72|-155.09',
  'NH': 'Manchester|42.99|-71.46;Nashua|42.77|-71.47;Concord|43.21|-71.54',
  'ME': 'Portland|43.66|-70.26;Bangor|44.80|-68.77;Augusta|44.31|-69.78;Presque Isle|46.68|-68.02',
  'RI': 'Providence|41.82|-71.41;Warwick|41.70|-71.42',
  'MT': 'Billings|45.78|-108.50;Missoula|46.87|-113.99;Great Falls|47.50|-111.30;Bozeman|45.68|-111.04;Butte|46.00|-112.53;Helena|46.59|-112.04',
  'DE': 'Wilmington|39.74|-75.55;Dover|39.16|-75.52',
  'SD': 'Sioux Falls|43.54|-96.73;Rapid City|44.08|-103.23;Pierre|44.37|-100.35',
  'ND': 'Fargo|46.88|-96.79;Bismarck|46.81|-100.78;Grand Forks|47.93|-97.03;Minot|48.23|-101.29',
  'AK': 'Anchorage|61.22|-149.90;Fairbanks|64.84|-147.72;Juneau|58.30|-134.42',
  'DC': 'Washington|38.91|-77.04',
  'VT': 'Burlington|44.48|-73.21;Montpelier|44.26|-72.58',
  'WY': 'Cheyenne|41.14|-104.82;Casper|42.87|-106.31',
};

// Names stations and providers use for a whole area.
const _nicknames = {
  'bay area': 'San Francisco|CA', 'sf': 'San Francisco|CA', 'twin cities': 'Minneapolis|MN', 'dfw': 'Dallas|TX',
  'nyc': 'New York|NY', 'philly': 'Philadelphia|PA', 'socal': 'Los Angeles|CA', 'south florida': 'Miami|FL',
  'tampa bay': 'Tampa|FL', 'dc': 'Washington|DC', 'washington dc': 'Washington|DC', 'triad': 'Greensboro|NC',
  'triangle': 'Raleigh|NC', 'hampton roads': 'Norfolk|VA', 'inland empire': 'Riverside|CA', 'central florida': 'Orlando|FL',
  'north texas': 'Dallas|TX', 'new england': 'Boston|MA', 'quad cities': 'Davenport|IA', 'rio grande valley': 'McAllen|TX',
  'southwest florida': 'Fort Myers|FL', 'upstate': 'Greenville|SC', 'las vegas valley': 'Las Vegas|NV', 'vegas': 'Las Vegas|NV',
  'kc': 'Kansas City|MO', 'stl': 'St. Louis|MO', 'atl': 'Atlanta|GA', 'chi': 'Chicago|IL', 'indy': 'Indianapolis|IN', 'nola': 'New Orleans|LA',
};

List<Place>? _built;

/// Every place, in the order above.
List<Place> get usPlaces => _built ??= [
  for (final e in _data.entries)
    for (final line in e.value.split(';'))
      if (line.split('|') case [final n, final la, final lo]) Place(n, e.key, double.parse(la), double.parse(lo)),
];

/// Words a name is matched by: `St. Louis` and `Saint Louis` alike, `Ft` for `Fort`.
String placeKey(String name) => norm(name).split(' ').map((w) => switch (w) {
  'saint' => 'st',
  'ft' => 'fort',
  'mt' => 'mount',
  _ => w,
}).join(' ');

Map<String, List<Place>>? _byName;
Map<String, List<Place>> get _names => _byName ??= () {
  final m = <String, List<Place>>{};
  for (final p in usPlaces) {
    (m[placeKey(p.name)] ??= []).add(p);
  }
  _nicknames.forEach((nick, to) {
    final [n, st] = to.split('|');
    final p = placeNamed(n, st, m);
    if (p != null) (m[nick] ??= []).add(p);
  });
  return m;
}();

int _maxWords = 3;

/// The place called [city], in [state] when one is given.
Place? placeNamed(String city, [String? state, Map<String, List<Place>>? raw]) {
  final list = (raw ?? _names)[placeKey(city)];
  if (list == null) return null;
  if (state == null) return list.first;
  return list.where((p) => p.state == state).firstOrNull;
}

List<Place> placesIn(String state) => [for (final p in usPlaces) if (p.state == state) p]..sort((a, b) => a.name.compareTo(b.name));

/// Straight-line miles between two points.
double milesBetween(double lat1, double lon1, double lat2, double lon2) {
  const r = 3958.8;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.sqrt(a));
}

double milesTo(Place a, Place b) => milesBetween(a.lat, a.lon, b.lat, b.lon);

final _stateNames = {for (final e in usStates.entries) norm(e.value): e.key};

/// A place named in a channel's words, the longest name winning. A state code
/// or name right after it picks between cities that share a name; otherwise
/// every city of that name comes back, larger first. [start] and [length] say
/// which words it took.
({List<Place> places, int start, int length})? placeInWords(List<String> words) {
  ({List<Place> places, int start, int length})? best;
  for (var i = 0; i < words.length; i++) {
    for (var n = math.min(_maxWords, words.length - i); n >= 1; n--) {
      final key = placeKey(words.sublist(i, i + n).join(' '));
      final found = _names[key];
      if (found == null) continue;
      if (best != null && best.length >= n) break;
      var places = found;
      var took = n;
      final after = i + n < words.length ? words[i + n] : null;
      final after2 = i + n + 1 < words.length ? '$after ${words[i + n + 1]}' : null;
      final state = (after2 != null ? _stateNames[after2] : null) ?? (after == null ? null : usStates.containsKey(after.toUpperCase()) ? after.toUpperCase() : _stateNames[after]);
      if (state != null) {
        final here = found.where((p) => p.state == state).toList();
        if (here.isNotEmpty) {
          places = here;
          took += _stateNames[after2] != null ? 2 : 1;
        }
      }
      best = (places: places, start: i, length: took);
      break;
    }
  }
  return best;
}
