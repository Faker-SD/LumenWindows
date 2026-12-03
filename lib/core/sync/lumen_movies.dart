part of 'lumen_sync.dart';

/// Where this PC keeps what it last put on the account of Movies' Home, so it is sent again only when
/// changed here.
const _moviesSentPref = 'lumen.movies_sent2';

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
      // the account's as they are while this PC only took them; this PC's, in their form, once changed here
      'collections': s.watchPref(watchCollectionsPref) != null && s.watchPref(watchCollectionsPref) == s.pref('lumen.collections_seen') && '${theirs['collections'] ?? ''}'.contains('tileShape')
          ? theirs['collections']
          : jsonEncode(lumenCollectionsOut(s.watchCollections, region: s.watchRegion)),
    };
  }

  /// The account's settings with this PC's Movies' Home in them; null when nothing changed here since
  /// the last time (the first time only remembers, so a phone's layout isn't overwritten unasked).
  Future<Map<String, Object?>?> _moviesUp(Map theirs, {bool always = false}) async {
    if (s.kidsMode) return null;
    final mine = await _moviesHere(theirs);
    // what this PC itself arranged: its rows, their names, and its collections once changed here. What it
    // only took from the account never goes back, so a phone's layout taken here isn't sent over by the
    // PC's (the owner's phone is the one whose collections lead, 2026-12-03)
    final ownCols = s.watchPref(watchCollectionsPref) == s.pref('lumen.collections_seen') ? '' : s.watchPref(watchCollectionsPref) ?? '';
    final text = jsonEncode([s.watchPref(watchRowsPref) ?? '', s.watchPref(watchRowNamesPref) ?? '', ownCols]);
    final sent = s.pref(_moviesSentPref);
    if (!always) {
      if (sent == text) return null;
      s.setPref(_moviesSentPref, text);
      if (sent == null) return null;
    }
    return {for (final e in theirs.entries) '${e.key}': e.value, ...mine};
  }
}

/// This PC's collections in the phone's and the TV's form (Nuvio's), which is what they read: the PC keeps
/// its own, and a TV given the PC's showed none (the owner, 2026-12-03).
List<Map<String, Object?>> lumenCollectionsOut(List<WatchCollection> cols, {required String region}) => [
  for (final c in cols)
    {
      'id': c.id,
      'title': c.title,
      if (c.hidden) 'hidden': true,
      'backdropImageUrl': ?c.backdrop,
      'folders': [
        for (final f in c.folders)
          {
            'id': f.id,
            'title': f.title,
            'tileShape': f.shape.name.toUpperCase(),
            'coverImageUrl': f.cover ?? '',
            'titleLogoUrl': ?f.logo,
            'backgroundImageUrl': ?f.background,
            'focusGifUrl': ?f.gif,
            'focusGifEnabled': f.gif != null,
            'backgroundColor': ?f.color,
            'coverEmoji': ?f.emoji,
            'hideTitle': f.hideName,
            'sources': [for (final s in f.sources) _sourceOut(s, region)],
          },
      ],
    },
];

Map<String, Object?> _sourceOut(CollectionSource s, String region) {
  if (s.addon != 'vesper.catalog') {
    return {'provider': 'addon', 'addonId': s.addon, 'addonName': '', 'type': s.type, 'catalogId': s.catalog, 'catalogName': '', 'genre': s.genre};
  }
  final tv = s.type == 'series' || s.type == 'tv';
  // Vesper Catalog's discover lists carry TMDB's own words; its fixed lists are close to a discover by popularity or rating
  final q = s.catalog == 'vc.discover'
      ? Uri.splitQueryString((s.query ?? '').replaceAll('{region}', region))
      : <String, String>{
          'sort_by': s.catalog.contains('top') ? 'vote_average.desc' : 'popularity.desc',
          if (s.catalog.contains('top')) 'vote_count.gte': '300',
          if (s.genre != null) 'with_genres': s.genre!,
        };
  const names = {
    'with_genres': 'withGenres',
    'without_genres': 'withoutGenres',
    'primary_release_date.gte': 'releaseDateGte',
    'first_air_date.gte': 'releaseDateGte',
    'primary_release_date.lte': 'releaseDateLte',
    'first_air_date.lte': 'releaseDateLte',
    'vote_average.gte': 'voteAverageGte',
    'vote_average.lte': 'voteAverageLte',
    'vote_count.gte': 'voteCountGte',
    'with_original_language': 'withOriginalLanguage',
    'with_origin_country': 'withOriginCountry',
    'with_keywords': 'withKeywords',
    'without_keywords': 'withoutKeywords',
    'with_companies': 'withCompanies',
    'without_companies': 'withoutCompanies',
    'with_networks': 'withNetworks',
    'primary_release_year': 'year',
    'first_air_date_year': 'year',
    'watch_region': 'watchRegion',
    'with_watch_providers': 'withWatchProviders',
    'without_watch_providers': 'withoutWatchProviders',
  };
  return {
    'provider': 'tmdb',
    'mediaType': tv ? 'TV' : 'MOVIE',
    'sortBy': (q['sort_by'] ?? 'popularity.desc').replaceAll('first_air_date', 'primary_release_date'),
    'filters': {
      for (final e in q.entries)
        if (names[e.key] case final n?) n: e.value,
    },
  };
}
