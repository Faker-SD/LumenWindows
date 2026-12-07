// A channel's short name and the game's own streams, as the phone's channel list (the owner, 2026-12-06).

/// "US (ESPN+ 132) | Soccer: Atlético Madrid vs. Real Betis" is "Atlético Madrid vs. Real Betis" from
/// "US (ESPN+ 132)"; a channel's own name stays as it is, with nothing under it.
(String, String) feedTitle(String name) {
  final parts = name.split('|').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  if (parts.length < 2) return (name.trim(), '');
  // the part that says the two sides ("vs", "x", "at"), else the longest
  var at = parts.indexWhere((e) => _vs.hasMatch(' $e '));
  if (at < 0) {
    at = 0;
    for (var k = 1; k < parts.length; k++) {
      if (parts[k].length > parts[at].length) at = k;
    }
  }
  final title = parts[at].replaceFirst(RegExp(r'^[A-Za-z ]{2,14}:\s*'), '');
  final rest = [for (var k = 0; k < parts.length; k++) if (k != at && !RegExp(r'^[\d\-./: ]+$').hasMatch(parts[k])) parts[k]];
  return (title, rest.join(' · '));
}

final _vs = RegExp(r' (vs\.?|v|x|at|@|-) ', caseSensitive: false);

/// A stream of the game itself (its name says "vs", or both sides), not a channel.
bool isGameFeed(String name, String home, String away) {
  final n = ' ${name.toLowerCase()} ';
  if (_vs.hasMatch(n)) return true;
  bool has(String team) => team
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((e) => e.length >= 4 && !const {'city', 'united', 'real', 'club', 'sporting', 'atlético', 'atletico'}.contains(e))
      .any(n.contains);
  return home.isNotEmpty && away.isNotEmpty && has(home) && has(away);
}
