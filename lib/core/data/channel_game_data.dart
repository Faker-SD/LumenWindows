import '../db.dart';
import '../sources/normalize.dart';
import '../store.dart';

// Words in a team's name that do not tell one team from another.
const _common = {'real', 'club', 'city', 'united', 'sporting', 'athletic', 'deportivo', 'olympique', 'borussia', 'internacional', 'saint', 'santa', 'union', 'calcio', 'football', 'soccer', 'the', 'state', 'north', 'south', 'east', 'west'};

List<String> _words(Row0 g, String side) => [
  for (final w in norm('${g[side] ?? ''}').split(' ')) if (w.length >= 4 && !_common.contains(w)) w,
  if (g['${side}_short'] case final String s when s.length >= 3) norm(s),
];

final _games = Expando<(int, List<Row0>)>();

extension ChannelGameData on Store {
  /// The team game a channel or programme title names, as WARRIORS VS HEAT:
  /// a word of each team's name in it. Live games first, then the nearest.
  Row0? gameNamed(String text) {
    final now = nowS();
    var kept = _games[this];
    if (kept == null || now - kept.$1 > 60) {
      kept = _games[this] = (now, sql("SELECT * FROM game WHERE start_at BETWEEN ? AND ? AND (kind IS NULL OR kind = 'team') AND home IS NOT NULL AND away IS NOT NULL", [now - 86400, now + 3 * 86400]));
    }
    final t = ' ${norm(text)} ';
    final day = _dayIn(text);
    bool has(List<String> ws) => ws.any((w) => t.contains(' $w '));
    Row0? best;
    int rank(Row0 g) => (g['state'] == 'in' ? 0 : 1 << 30) + ((g['start_at'] as int? ?? now) - now).abs();
    for (final g in kept.$2) {
      if (!has(_words(g, 'home')) || !has(_words(g, 'away'))) continue;
      // A date in the name, as Thu 05 Nov, holds it to the game of that day.
      if (day != null && !_sameDay(g['start_at'] as int?, day)) continue;
      if (best == null || rank(g) < rank(best)) best = g;
    }
    return best;
  }
}

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

// The day a channel's name gives, as 05 Nov or Nov 5, in this year or the next.
(int, int)? _dayIn(String text) {
  final t = text.toLowerCase();
  final m = RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)?\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b').firstMatch(t) ??
      RegExp(r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\s+(\d{1,2})(?:st|nd|rd|th)?\b').firstMatch(t);
  if (m == null) return null;
  final (d, mo) = int.tryParse(m[1]!) != null ? (int.parse(m[1]!), m[2]!) : (int.parse(m[2]!), m[1]!);
  if (d < 1 || d > 31) return null;
  return (_months.indexOf(mo) + 1, d);
}

bool _sameDay(int? at, (int, int) day) {
  if (at == null) return false;
  final local = DateTime.fromMillisecondsSinceEpoch(at * 1000);
  return local.month == day.$1 && local.day == day.$2;
}

/// Whether the game a channel's name gives is over, so it is no longer worth
/// coming back to.
bool gameOver(Row0? g) => g != null && g['state'] == 'post';

/// Whether a channel's name gives a day that has gone by, as Thu 05 Nov seen
/// on the 6th. A date months ahead reads as last year's.
bool namedDayGone(String text, {DateTime? now}) {
  final d = _dayIn(text);
  if (d == null) return false;
  final today = now ?? DateTime.now();
  var at = DateTime(today.year, d.$1, d.$2);
  if (at.difference(today).inDays > 180) at = DateTime(today.year - 1, d.$1, d.$2);
  return at.isBefore(DateTime(today.year, today.month, today.day));
}

