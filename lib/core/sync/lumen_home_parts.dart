part of 'lumen_sync.dart';

extension on LumenSync {
  // The TMDB lists the collections read come through Vesper Catalog, which needs a TMDB key: once the
  // account brought one, it's put in, first (the owner's collections didn't show, 2026-12-02). The
  // account's addons never list it, so syncing leaves it be.
  Future<void> _catalogHere() async {
    if (s.kidsMode || await s.watchCatalogKey() == null) return;
    final me = activeProfile(s.db);
    for (final r in s.sql('SELECT id FROM me.addon')) {
      if (await s.readSecret(addonSecretName(me, r['id'] as int)) == vesperCatalogLink) return;
    }
    try {
      final id = await s.addAddon(vesperCatalogLink);
      s.moveAddon(id, 0);
      vlog.info('account', 'Vesper Catalog added, for the collections\' TMDB lists');
    } on Object {
      vlog.info('account', 'Vesper Catalog could not be added');
    }
  }

  // The phone's and the TV's Home (the owner's ask, 2026-12-02): its rows' order, the ones off, their names,
  // and Movies' collections, which Home's rows can be. Taken as they are; the collections replace this PC's
  // only when the phone's or the TV's changed, so one made here stays until then.
  void _homeParts(Map prefs) {
    if (s.kidsMode) return;
    List<String> list(Object? v) {
      if (v is String) {
        try {
          v = jsonDecode(v);
        } on Object {
          return const [];
        }
      }
      return v is List ? [for (final x in v) '$x'] : const [];
    }

    Object? names = prefs['home_row_names'];
    if (names is String) {
      try {
        names = jsonDecode(names);
      } on Object {
        names = null;
      }
    }
    final home = jsonEncode({'order': list(prefs['home_order']), 'off': list(prefs['home_off']), 'names': names is Map ? names : const {}});
    if (s.pref(lumenHomePref) != home) s.setPref(lumenHomePref, home);
    final cols = prefs['collections'];
    final raw = cols is String ? cols : (cols is List ? jsonEncode(cols) : null);
    if (raw == null || raw.trim().isEmpty || raw.trim() == '[]') return;
    if (s.pref('lumen.collections_seen') == raw) return;
    try {
      if (watchCollectionList(jsonDecode(raw)) == null) return;
    } on Object {
      return;
    }
    s.setWatchPref(watchCollectionsPref, raw);
    s.setPref('lumen.collections_seen', raw);
  }

  // The add-ons kept out of Continue watching (the owner, 2026-12-04, as on the phone and the TV). The
  // account knows them by their links; this PC keeps only its own add-ons' numbers, its links staying in the
  // keystore. A change made here goes up; otherwise the account's is taken.
  Future<Map<String, Object?>?> _noResume(Map prefs) async {
    if (s.kidsMode) return null;
    final me = activeProfile(s.db);
    final links = <int, String>{};
    for (final r in s.sql('SELECT id FROM me.addon')) {
      try {
        final l = await s.readSecret(addonSecretName(me, r['id'] as int));
        if (l != null) links[r['id'] as int] = l;
      } on Object {
        // left out
      }
    }
    String bare(String u) => u.replaceAll(RegExp(r'/manifest\.json$'), '').replaceAll(RegExp(r'/+$'), '');
    if (s.watchPref(noResumeChangedPref) == '1') {
      final mine = s.noResumeIds();
      s.setWatchPref(noResumeChangedPref, '0');
      return {
        'no_resume_addons': [
          // the account's links for add-ons this PC doesn't have stay as they were
          for (final x in _strings(prefs['no_resume_addons'])) if (!links.values.any((l) => bare(l) == bare(x))) x,
          for (final e in links.entries) if (mine.contains(e.key)) '${e.value}/manifest.json',
        ],
      };
    }
    final theirs = {for (final x in _strings(prefs['no_resume_addons'])) bare(x)};
    final ids = {for (final e in links.entries) if (theirs.contains(bare(e.value))) e.key};
    if (!setEquals(ids, s.noResumeIds())) s.putNoResumeIds(ids);
    return null;
  }

  static List<String> _strings(Object? v) {
    if (v is String) {
      try {
        v = jsonDecode(v);
      } on Object {
        return const [];
      }
    }
    return v is List ? [for (final x in v) '$x'] : const [];
  }
}
