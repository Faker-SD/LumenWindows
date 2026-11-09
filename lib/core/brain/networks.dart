import '../sources/normalize.dart';

/// Channel names a broadcast network goes by. Keys are normalized network names.
const _aliases = <String, List<String>>{
  'espn': ['espn', 'espn hd', 'espn usa'],
  'espn2': ['espn2', 'espn 2'],
  'espnu': ['espnu', 'espn u'],
  'espnews': ['espnews', 'espn news'],
  'abc': ['abc', 'abc east', 'abc west', 'abc network'],
  'nbc': ['nbc', 'nbc east', 'nbc west'],
  'cbs': ['cbs', 'cbs east', 'cbs west'],
  'fox': ['fox', 'fox east', 'fox west'],
  'fs1': ['fs1', 'fox sports 1', 'fox sports one'],
  'fs2': ['fs2', 'fox sports 2', 'fox sports two'],
  'tnt': ['tnt', 'tnt east', 'tnt west', 'tnt usa'],
  'tbs': ['tbs', 'tbs east', 'tbs west'],
  'trutv': ['trutv', 'tru tv'],
  'usa net': ['usa', 'usa network', 'usa network east'],
  'nba tv': ['nba tv', 'nbatv'],
  'nfl net': ['nfl network', 'nfl net'],
  'nfl network': ['nfl network', 'nfl net'],
  'mlb net': ['mlb network', 'mlb net'],
  'mlb network': ['mlb network', 'mlb net'],
  'nhl network': ['nhl network'],
  'peacock': ['peacock', 'peacock sports'],
  'prime video': ['prime video', 'amazon prime', 'prime sports'],
  'cbssn': ['cbs sports network', 'cbssn'],
  'cbs sports network': ['cbs sports network', 'cbssn'],
  'sec network': ['sec network', 'sec net'],
  'acc network': ['acc network', 'acc net'],
  'big ten network': ['big ten network', 'btn'],
  'btn': ['big ten network', 'btn'],
  'tennis channel': ['tennis channel', 'tennis channel hd', 'tennis'],
  'tennis channel 2': ['tennis channel 2', 't2'],
  'golf channel': ['golf channel', 'golf'],
  // Streaming services, not the channels that share their name. A normalized
  // name loses its +, so `espn` here would be the ESPN channel itself.
  'espn+': ['espn plus'],
  'paramount+': ['paramount plus'],
  'apple tv': ['apple tv', 'apple tv plus', 'f1 tv'],
  'dazn': ['dazn', 'dazn 1', 'dazn 2'],
};

/// Normalized channel names to look for, given a network from the schedule.
List<String> channelNamesFor(String network) {
  final n = norm(network);
  // A normalized name has lost its +, which is the whole difference.
  if (network.trim().endsWith('+')) return _aliases['$n+'] ?? ['$n plus'];
  return _aliases[n] ?? [n];
}
