import '../sources/normalize.dart';
import 'guide_match.dart' show channelCountry;
import 'places.dart';
import 'stations.dart';

/// What For You knows about one channel, from its name and group alone.
class Mark {
  const Mark(this.kind, this.key, {this.network, this.places = const [], this.side, this.sure = true, this.why});

  /// `local`, `regional`, `national` or `feed` (a network's national feed).
  final String kind;

  /// Copies of the same station share it: a call sign, `cbs@Bakersfield,CA`,
  /// a regional or national key, or the network for a feed.
  final String key;
  final String? network;

  /// Where a local station or regional channel is, larger city first when a
  /// name could be several.
  final List<Place> places;

  /// `east` or `west` for a channel that comes as both.
  final String? side;

  /// False for a guess, which For You only offers under Maybe.
  final bool sure;

  /// Why a guess is only a guess, in words for the screen.
  final String? why;

  @override
  String toString() => 'Mark($kind, $key, $network, $places, $side, $sure)';
}

// Words about the picture or the copy, not the channel.
const _fill = {'hd', 'fhd', 'uhd', 'sd', '4k', '8k', 'hevc', 'h265', 'h264', 'raw', 'hq', 'lq', 'fps', '50fps', '60fps', 'backup', 'hdr', '1080p', '720p', '1080', '720', 'dt', 'alt', 'vip', 'feed', 'live', 'only', 'channel'};

// Words a local station's name may carry besides its network, number and city.
const _localExtra = {'news', 'tv', 'local', 'the', 'action', 'eyewitness', 'now', 'station', 'affiliate'};

// Tags written before a channel's name that mean the US.
const _usTags = {'us', 'usa', 'u', 's', 'america', 'american', 'locals'};

final _call = RegExp(r'^[kw][a-z]{2,3}$');
final _number = RegExp(r'^\d{1,3}$');
final _joined = RegExp(r'^(abc|cbs|nbc|fox|cw|pbs)(\d{1,2})$');

bool _at(List<String> words, List<String> part, int i) {
  if (i + part.length > words.length) return false;
  for (var k = 0; k < part.length; k++) {
    if (words[i + k] != part[k]) return false;
  }
  return true;
}

int _find(List<String> words, List<String> part) {
  for (var i = 0; i + part.length <= words.length; i++) {
    if (_at(words, part, i)) return i;
  }
  return -1;
}

Map<String, List<(List<String>, Station)>>? _brandIndex;
Map<String, List<(List<String>, Station)>> get _brandsByFirst => _brandIndex ??= () {
  final m = <String, List<(List<String>, Station)>>{};
  for (final e in stationBrands) {
    (m[e.$1.first] ??= []).add(e);
  }
  return m;
}();

List<(List<String>, String)>? _netWords;
List<(List<String>, String)> get _networks => _netWords ??= [
  for (final e in localNetworks.entries)
    for (final a in e.value) (a.split(' '), e.key),
]..sort((a, b) => b.$1.length.compareTo(a.$1.length));

List<(List<String>, Regional)>? _regionalWords;
List<(List<String>, Regional)> get _regionals => _regionalWords ??= [
  for (final r in regionals)
    for (final a in r.aliases) (a.split(' '), r),
]..sort((a, b) => b.$1.length.compareTo(a.$1.length));

Map<String, National>? _nationalWords;
Map<String, National> get _nationalsByWords => _nationalWords ??= {
  for (final n in nationals)
    for (final a in n.aliases) a: n,
};

Place? _home(String city, String state) => placeNamed(city, state);

/// The station Vesper knows for [network] in or right beside [p].
Station? stationNear(String network, Place p) {
  for (final s in usStations) {
    if (s.network != network) continue;
    final home = _home(s.city, s.state);
    if (home != null && milesTo(home, p) < 40) return s;
  }
  return null;
}

/// A local mark settled for someone at [me]: of the cities it could mean, the
/// nearest, and the station Vesper knows there, so copies under a call sign
/// and under a city name come together.
({String key, Place? place}) settleLocal(Mark m, Place? me) {
  if (m.places.length < 2) return (key: m.key, place: m.places.firstOrNull);
  final near = me == null ? m.places.first : (m.places.toList()..sort((a, b) => milesTo(a, me).compareTo(milesTo(b, me)))).first;
  final s = m.network == null ? null : stationNear(m.network!, near);
  return (key: s?.call ?? '${m.network}@${near.name},${near.state}', place: near);
}

Mark _station(Station s, {bool sure = true}) => Mark('local', s.call, network: s.network, places: [?_home(s.city, s.state)], sure: sure);

/// Finds what a channel is, or null for anything For You should leave alone.
/// Only a name confirmed by a call sign, an on-air name, or a network with a
/// city is sure; a network with only a number is a guess.
Mark? recognize(String name, String? group) {
  final country = channelCountry(group, name);
  if (country != null && country != 'us') return null;

  var words = norm(name).split(' ').where((w) => w.isNotEmpty).toList();
  String? side;
  words = [
    for (final w in words)
      if (w == 'east') ...() {
        side = 'east';
        return const <String>[];
      }()
      else if (w == 'west' || w == 'pacific') ...() {
        side = 'west';
        return const <String>[];
      }()
      else if (!_fill.contains(w)) w,
  ];
  // A leading US tag, unless it is the channel's own name, as in USA Network.
  final bare = [...words];
  while (bare.length > 1 && _usTags.contains(bare.first)) {
    bare.removeAt(0);
  }
  if (bare.isEmpty) return null;

  for (final w in [bare, words]) {
    final n = _nationalsByWords[w.join(' ')];
    if (n != null) return Mark('national', n.key, side: side);
  }
  // A national name followed by a US tag or by its own short name, as in
  // `FOX Sports 1 US` or `FOX Sports 1 (FS1)`.
  for (var k = bare.length - 1; k >= 1; k--) {
    final n = _nationalsByWords[bare.take(k).join(' ')];
    if (n == null) continue;
    final rest = bare.skip(k).join(' ');
    if (bare.skip(k).every(_usTags.contains) || n.aliases.contains(rest)) return Mark('national', n.key, side: side);
  }

  // Brands by their first word, so a big account reads each name in a few lookups.
  for (var i = 0; i < bare.length; i++) {
    for (final (b, s) in _brandsByFirst[bare[i]] ?? const <(List<String>, Station)>[]) {
      if (_at(bare, b, i)) return _station(s);
    }
  }
  // A network written together with its channel number, as in `KGO ABC7`,
  // reads as the network and the number from here on.
  for (var i = bare.length - 1; i >= 0; i--) {
    final j = _joined.firstMatch(bare[i]);
    if (j != null) bare.replaceRange(i, i + 1, [j[1]!, j[2]!]);
  }

  for (final (a, r) in _regionals) {
    if (!_at(bare, a, 0)) continue;
    final rest = bare.skip(a.length);
    if (rest.every((w) => _number.hasMatch(w) || w == 'plus' || w == 'extra')) {
      return Mark('regional', r.key, places: [?_home(r.city, r.state)]);
    }
  }

  // The network named, and where in the words.
  String? network;
  var netAt = -1;
  var netLen = 0;
  for (final (a, key) in _networks) {
    final at = _find(bare, a);
    if (at >= 0) {
      network = key;
      netAt = at;
      netLen = a.length;
      break;
    }
  }
  final rest = [
    for (final (i, w) in bare.indexed)
      if (i < netAt || i >= netAt + netLen) w,
  ];

  // A call sign Vesper knows, when the rest of the name could only be that station.
  final placeHit = placeInWords(rest);
  for (final w in rest) {
    if (!_call.hasMatch(w)) continue;
    final s = stationsByCall[w.toUpperCase()];
    if (s == null) continue;
    final inPlace = placeHit != null && placeHit.places.any((p) => p.name == s.city || milesTo(p, _home(s.city, s.state) ?? p) < 60);
    final others = [
      for (final (i, x) in rest.indexed)
        if (x != w && !_number.hasMatch(x) && !_localExtra.contains(x) && !(placeHit != null && i >= placeHit.start && i < placeHit.start + placeHit.length)) x,
    ];
    if (others.isEmpty && (placeHit == null || inPlace) && (network == null || network == s.network)) return _station(s);
  }

  if (network == null) return null;
  final calls = [for (final w in rest) if (_call.hasMatch(w)) w];
  final numbers = [for (final w in rest) if (_number.hasMatch(w)) w];

  if (placeHit != null) {
    final leftover = [
      for (final (i, w) in rest.indexed)
        if ((i < placeHit.start || i >= placeHit.start + placeHit.length) && !_number.hasMatch(w) && !_localExtra.contains(w) && !calls.contains(w)) w,
    ];
    if (leftover.isNotEmpty) return null;
    // A city several states share waits for the person's own place to choose.
    if (placeHit.places.length > 1) return Mark('local', '$network@${placeHit.places.first.name}', network: network, places: placeHit.places);
    final p = placeHit.places.single;
    final known = stationNear(network, p);
    if (known != null) return _station(known);
    return Mark('local', '$network@${p.name},${p.state}', network: network, places: placeHit.places);
  }

  final unknown = [for (final w in rest) if (!_number.hasMatch(w) && !_localExtra.contains(w) && !calls.contains(w)) w];
  final label = networkNames[network] ?? network;
  if (unknown.isEmpty && calls.isNotEmpty) {
    return Mark('local', calls.first.toUpperCase(), network: network, sure: false, why: 'A $label station Vesper does not know yet, so where it is from is unclear.');
  }
  if (unknown.isEmpty && numbers.isNotEmpty) {
    return Mark('local', '$network ${numbers.first}', network: network, sure: false, why: 'Names $label and a channel number, but no city.');
  }
  if (unknown.isEmpty) return Mark('feed', network, network: network, side: side);
  if (numbers.isNotEmpty && unknown.length <= 2) {
    return Mark('local', '$network ${numbers.first} ${unknown.join(' ')}', network: network, sure: false, why: 'Names $label and a number, but not a city Vesper knows.');
  }
  return null;
}
