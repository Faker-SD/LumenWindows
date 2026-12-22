part of 'watch_player.dart';

/// The game whose other addons were asked for its streams (asked again next time when none came).
String? _widenedFor;

/// A game from an addon: the same game's events in the other addons, their streams added to Sources under
/// the name of the addon listing each (the owner, 2026-12-21, as on the TV and the phone).
extension _GameSources on _WatchPlayerState {
  bool get _fromGame {
    final p = addonGamePlaying;
    return p != null && liveCatalogType(_a.meta.type) && p.events.any((e) => e.meta.id == _a.meta.id);
  }

  void _widenGame() {
    final p = addonGamePlaying;
    if (p == null || !_fromGame || _widening) return;
    final g = p.g;
    final key = '${_a.meta.id}|${g['home']}|${g['away']}';
    if (_widenedFor == key) return;
    _widening = true;
    () async {
      final more = <WatchStream>[];
      try {
        final evs = [for (final e in p.events) if (e.meta.id != _a.meta.id) e];
        // asked again too: an addon that answered late on the game's page
        final again = await addonEventsFor(
          _s,
          home: '${g['home'] ?? ''}',
          away: '${g['away'] ?? ''}',
          homeShort: '${g['home_short'] ?? ''}',
          awayShort: '${g['away_short'] ?? ''}',
        ).timeout(const Duration(seconds: 12), onTimeout: () => const <AddonEvent>[]);
        for (final e in again) {
          if (e.meta.id != _a.meta.id && !evs.any((x) => x.addonId == e.addonId && x.meta.id == e.meta.id)) evs.add(e);
        }
        final had = {for (final s in _sources) s.url};
        await Future.wait([
          for (final e in evs)
            _s
                .loadStreams(e.meta.type, e.meta.id, (groups) {
                  for (final gr in groups) {
                    for (final s in gr.streams) {
                      if (s.playable && had.add(s.url)) more.add(s.under(e.addonName));
                    }
                  }
                })
                .timeout(const Duration(seconds: 15), onTimeout: () {})
                .catchError((_) {}),
        ]);
      } on Object {
        // what came is kept
      }
      _widening = false;
      if (!mounted || more.isEmpty) return;
      _widenedFor = key;
      _update(() => _more = rankStreams(more));
    }();
  }
}
