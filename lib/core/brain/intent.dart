import '../sources/normalize.dart';
import 'scores.dart';
import 'teams.dart';

const noiseWords = {'game', 'games', 'match', 'matches', 'tonight', 'today', 'live', 'watch', 'the', 'vs', 'v', 'versus', 'at', 'on', 'where', 'is', 'stream'};

class Intent {
  Intent(this.teams, this.words, {this.corrected = false});
  final List<Team> teams;
  final String words;
  final bool corrected;
}

final Map<String, List<Team>> _index = () {
  final m = <String, List<Team>>{};
  for (final t in teams) {
    for (final a in t.aliases) {
      (m[a] ??= []).add(t);
    }
  }
  return m;
}();

/// Reads text as teams, longest phrase first, so "golden state" beats "state".
/// Abbreviations need an exact match, and fuzzy spelling only applies to longer words.
Intent understand(String text) {
  final tokens = norm(text).split(' ').where((t) => t.isNotEmpty && !noiseWords.contains(t)).toList();
  final found = <Team>[];
  final rest = <String>[];
  var corrected = false;
  var i = 0;
  while (i < tokens.length) {
    var hit = false;
    for (var n = (tokens.length - i).clamp(1, 4); n >= 1; n--) {
      final match = _index[tokens.sublist(i, i + n).join(' ')];
      if (match != null) {
        found.addAll(match);
        i += n;
        hit = true;
        break;
      }
    }
    if (hit) continue;
    final near = _closest(tokens[i]);
    if (near != null) {
      found.addAll(near);
      corrected = true;
    } else {
      rest.add(tokens[i]);
    }
    i++;
  }
  return Intent(found.toSet().toList(), rest.join(' '), corrected: corrected);
}

List<Team>? _closest(String word) {
  if (word.length < 5) return null;
  String? best;
  var bestDist = Score.fuzzyMaxEdits + 1;
  for (final a in _index.keys) {
    if (a.contains(' ') || a.length < 5) continue;
    final d = levenshtein(word, a, max: Score.fuzzyMaxEdits);
    if (d < bestDist) {
      best = a;
      bestDist = d;
    }
  }
  return best == null ? null : _index[best];
}
