import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_next.dart' show outVideos;
import '../../core/data/shelf_data.dart';
import '../../core/data/watch_library_data.dart';
import '../../core/data/watch_progress_data.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_download_keys.dart';
import 'watch_episodes.dart';
import 'watch_go.dart';
import 'watch_next.dart';
import 'watch_library.dart' show shelfMenu;

// The title page's round keys and its episode and season menus. Split from
// watch_title_more.dart.

/// The round keys beside Play: 52 on a PC, 48 on a TV.
double get watchKeySize => isTv ? 48 : 52;

/// Shuffle's dice. Tests may swap them for fixed ones.
math.Random watchDice = math.Random();

/// The round keys after Play, in Nuvio's order: Shuffle for a series, then
/// Watched and Save to Library. [season] holds the season in view and [watched]
/// the episodes already finished.
List<Widget> watchTitleKeys(BuildContext context, Meta m, {ValueListenable<int?>? season, required Set<String> watched}) {
  final store = context.store;
  final saved = store.inLibrary(m.type, m.id);
  final episodes = m.type != 'movie' && m.videos.isNotEmpty;
  return [
    if (episodes) WRound(Icons.shuffle_rounded, tip: 'Shuffle', size: watchKeySize, onTap: () => _shuffle(context, m)),
    if (!episodes)
      WRound(watched.isEmpty ? Icons.check_circle_outline_rounded : Icons.check_circle_rounded, tip: watched.isEmpty ? 'Mark watched' : 'Mark unwatched', size: watchKeySize, onTap: () => watched.isEmpty ? store.markWatched(m, [(m.id, null)]) : store.markUnwatched(m.type, m.id, watched))
    else if (season != null)
      Builder(
        builder: (at) => WRound(
          Icons.check_circle_outline_rounded,
          tip: 'Watched',
          size: watchKeySize,
          onTap: () {
            if (season.value case final s?) _seasonMenu(at, m, s, watched);
          },
        ),
      ),
    titleDownloadKey(context, m, season: season, size: watchKeySize),
    WRound(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, tip: saved ? 'Remove from Library' : 'Save to Library', size: watchKeySize, onTap: () => store.bookmark(m, !saved)),
    // which of the Library's lists it's on
    Builder(builder: (at) => WRound(Icons.playlist_add_check_rounded, tip: 'Lists', size: watchKeySize, onTap: () => shelfMenu(at, m))),
  ];
}

/// A random episode that is out, never a special, played the way Play is.
void _shuffle(BuildContext context, Meta m) {
  final aired = outVideos(m.videos, DateTime.now().toUtc());
  final out = [
    for (final v in m.videos)
      if ((v.season ?? 0) > 0 && aired.contains(v.id)) v,
  ];
  final pool = out.isEmpty ? m.videos : out;
  watchPlay(context, m.type, m.id, videoId: pool[watchDice.nextInt(pool.length)].id);
}

List<MetaVideo> _season(Meta m, int? season) => [
  for (final v in m.videos)
    if (v.season == season) v,
];

Future<void> _run(BuildContext at, List<PopupMenuEntry<VoidCallback>> items) async {
  final run = await showMenuBelow<VoidCallback>(at, items);
  if (run != null && at.mounted) run();
}

PopupMenuItem<VoidCallback> _item(String label, VoidCallback run) => PopupMenuItem(value: run, child: Text(label));

Future<void> _seasonMenu(BuildContext at, Meta m, int season, Set<String> watched) {
  final store = at.storeOnce;
  final eps = _season(m, season);
  final all = eps.isNotEmpty && eps.every((v) => watched.contains(v.id));
  final name = seasonName(season).toLowerCase();
  return _run(at, [
    if (all) _item('Mark $name unwatched', () => store.markUnwatched(m.type, m.id, [for (final v in eps) v.id])) else _item('Mark $name watched', () => markEpisodesWatched(store, m, eps)),
  ]);
}

/// One episode's menu, from a right-click, a long press or the remote's menu
/// key: mark it, everything up to it, or its whole season.
Future<void> watchEpisodeMenu(BuildContext at, Meta m, MetaVideo v, Set<String> watched) {
  final store = at.storeOnce;
  final season = _season(m, v.season);
  final seasonDone = season.every((e) => watched.contains(e.id));
  final upTo = [
    for (final e in episodesUpTo(m.videos, v))
      if (e.id == v.id || !watched.contains(e.id)) e,
  ];
  return _run(at, [
    _item('Choose a source', () => at.push(watchPickPath(m.type, m.id, videoId: v.id))),
    ...episodeDownloadItems(at, m, v),
    if (watched.contains(v.id)) _item('Mark unwatched', () => store.markUnwatched(m.type, m.id, [v.id])) else _item('Mark watched', () => markEpisodesWatched(store, m, [v])),
    _item('Mark watched up to here', () => markEpisodesWatched(store, m, upTo)),
    if (v.season != null)
      if (seasonDone) _item('Mark season unwatched', () => store.markUnwatched(m.type, m.id, [for (final e in season) e.id])) else _item('Mark season watched', () => markEpisodesWatched(store, m, season)),
  ]);
}
