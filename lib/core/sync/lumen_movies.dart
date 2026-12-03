part of 'lumen_sync.dart';

/// Where this PC keeps what it last put on the account of Movies' Home, so it is sent again only when
/// changed here.
const _moviesSentPref = 'lumen.movies_sent';

/// Movies' Home from this PC in the phone's and the TV's form (the owner's ask, 2026-12-02): its rows'
/// order, the ones off, their names, and the collections. Rows are "cat:<addon link>|type|list", the
/// collections "col:<id>"; the phone's own places (its banner, Continue watching…) keep theirs.
extension LumenMovies on LumenSync {
  Future<Map<String, Object?>> _moviesHere(Map theirs) async {
    final me = activeProfile(s.db);
    // the addons' links, by the manifest id the rows are kept under (x, x#2 for the same one twice)
    final links = <String, String>{};
    final seen = <String, int>{};
    for (final a in s.watchAddons()) {
      final n = seen[a.manifest.id] = (seen[a.manifest.id] ?? 0) + 1;
      String? link;
      try {
        link = await s.readSecret(addonSecretName(me, a.id));
      } on Object {
        link = null;
      }
      if (link != null) links[n == 1 ? a.manifest.id : '${a.manifest.id}#$n'] = '$link/manifest.json';
    }
    String? phoneKey(String k) {
      if (k.startsWith('collection:')) return 'col:${k.substring(11)}';
      final parts = k.split(' ');
      if (parts.length < 3) return null;
      final link = links[parts[0]];
      return link == null ? null : 'cat:$link|${parts[1]}|${parts.sublist(2).join(' ')}';
    }

    Map<String, Object?> plan;
    try {
      final j = jsonDecode(s.watchPref(watchRowsPref) ?? '{}');
      plan = j is Map ? {for (final e in j.entries) '${e.key}': e.value} : {};
    } on Object {
      plan = {};
    }
    final order = [for (final k in (plan['order'] as List? ?? const [])) ?phoneKey('$k')];
    final off = [for (final k in (plan['hidden'] as List? ?? const [])) ?phoneKey('$k')];
    Map names;
    try {
      final j = jsonDecode(s.watchPref(watchRowNamesPref) ?? '{}');
      names = j is Map ? j : const {};
    } on Object {
      names = const {};
    }
    // the phone's own places stay where its layout has them, ahead of the rows
    final theirLayout = theirs['movies_layout'] is List ? [for (final k in theirs['movies_layout'] as List) '$k'] : const <String>[];
    final own = [for (final k in theirLayout) if (!k.startsWith('cat:') && !k.startsWith('col:')) k];
    return {
      'movies_layout': [...own, ...order],
      'movies_off': off,
      'movies_row_names': jsonEncode({
        for (final e in names.entries)
          if (phoneKey('${e.key}') case final k?) k: '${e.value}',
      }),
      'collections': s.watchPref(watchCollectionsPref) ?? '[]',
    };
  }

  /// The account's settings with this PC's Movies' Home in them; null when nothing changed here since
  /// the last time (the first time only remembers, so a phone's layout isn't overwritten unasked).
  Future<Map<String, Object?>?> _moviesUp(Map theirs, {bool always = false}) async {
    if (s.kidsMode) return null;
    final mine = await _moviesHere(theirs);
    final text = jsonEncode(mine);
    final sent = s.pref(_moviesSentPref);
    if (!always) {
      if (sent == text) return null;
      s.setPref(_moviesSentPref, text);
      if (sent == null) return null;
    }
    return {for (final e in theirs.entries) '${e.key}': e.value, ...mine};
  }
}
