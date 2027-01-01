import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../core/db.dart';
import '../../core/device.dart';
import '../../main.dart' show shellPage;
import '../../ui/look.dart';
import '../shortcuts_sheet.dart' show settingsJump;
import 'watch_calendar.dart';
import 'watch_collections_view.dart';
import 'watch_see_all.dart';
import 'watch_sagas.dart';
import 'watch_sagas_all.dart';
import 'watch_settings.dart';
import 'watch_home.dart';
import 'watch_go.dart';
import 'watch_library.dart';
import 'watch_play_args.dart';
import 'watch_download_keys.dart' show watchDownloadsPath;
import 'watch_download_show.dart';
import 'watch_downloads.dart';
import 'watch_download_film.dart';
import 'watch_our_player.dart';
import 'watch_player.dart';
import 'watch_player_deck.dart' show EngineDeck;
import 'watch_search.dart';
import 'watch_shell.dart';
import 'watch_streams_page.dart';
import 'watch_title.dart';

/// Movies & Shows lives under /watch, in its own frame rather than Vesper's.
final watchRoutes = ShellRoute(
  builder: (_, s, child) => WatchShell(path: s.uri.path, child: child),
  routes: [
    GoRoute(
      path: '/watch',
      pageBuilder: (_, s) => shellPage(s, _PerProfile(child: WatchHome(customize: s.uri.queryParameters['customize'] == '1'))),
    ),
    GoRoute(
      path: '/watch/search',
      pageBuilder: (_, s) => shellPage(s, const _PerProfile(child: WatchSearch())),
    ),
    GoRoute(
      path: '/watch/library',
      pageBuilder: (_, s) => shellPage(s, const _PerProfile(child: WatchLibrary())),
    ),
    GoRoute(
      path: watchCalendarPath,
      pageBuilder: (_, s) => shellPage(s, const _PerProfile(child: WatchCalendarPage())),
    ),
    GoRoute(
      path: watchDownloadsPath,
      pageBuilder: (_, s) => shellPage(s, const _PerProfile(child: WatchDownloads())),
    ),
    GoRoute(
      path: '$watchDownloadFilmPath/:id',
      pageBuilder: (_, s) => shellPage(s, _PerProfile(child: WatchDownloadFilm(id: s.pathParameters['id']!))),
    ),
    GoRoute(
      path: '$watchDownloadShowPath/:id',
      pageBuilder: (_, s) => shellPage(s, _PerProfile(child: WatchDownloadShow(id: s.pathParameters['id']!))),
    ),
    GoRoute(
      path: '/watch/all/:addon/:type/:catalog',
      pageBuilder: (_, s) => shellPage(
        s,
        _PerProfile(
          child: WatchSeeAll(addonId: int.tryParse(s.pathParameters['addon']!) ?? 0, type: s.pathParameters['type']!, catalog: s.pathParameters['catalog']!, genre: s.uri.queryParameters['genre']),
        ),
      ),
    ),
    GoRoute(
      path: '/watch/collection/:c/:f',
      pageBuilder: (_, s) => shellPage(s, _PerProfile(child: WatchFolderPage(collectionId: s.pathParameters['c']!, folderId: s.pathParameters['f']!))),
    ),
    // On a PC, Movies' settings are in Lumen's own Settings, under Movies (the owner, 2026-12-02).
    GoRoute(
      path: '/watch/settings',
      redirect: (_, _) => isTv ? null : _toSettings('Movies look'),
      pageBuilder: (_, s) => shellPage(s, const _PerProfile(child: WatchSettings())),
    ),
    // Addons live in Settings now; the old address still lands there.
    GoRoute(
      path: '/watch/addons',
      redirect: (_, _) => isTv ? null : _toSettings('Addons'),
      pageBuilder: (_, s) => shellPage(s, const _PerProfile(child: WatchSettings(tab: WatchSettingsTab.addons))),
    ),
    GoRoute(
      path: '/watch/streams/:type/:id',
      pageBuilder: (_, s) => shellPage(
        s,
        _PerProfile(
          child: WatchStreamsPage(type: s.pathParameters['type']!, id: s.pathParameters['id']!, videoId: s.uri.queryParameters['video'], pick: s.uri.queryParameters['pick'] == '1'),
        ),
      ),
    ),
    GoRoute(
      path: watchAllSagasPath,
      pageBuilder: (_, s) => shellPage(s, const _PerProfile(child: WatchAllSagas())),
    ),
    GoRoute(
      path: '/watch/saga/:id',
      pageBuilder: (_, s) => shellPage(s, _PerProfile(child: WatchSagaPage(id: s.pathParameters['id']!))),
    ),
    GoRoute(
      path: '/watch/title/:type/:id',
      pageBuilder: (_, s) => shellPage(
        s,
        _PerProfile(
          child: WatchTitle(type: s.pathParameters['type']!, id: s.pathParameters['id']!),
        ),
      ),
    ),
  ],
);

String _toSettings(String section) {
  settingsJump.value = section;
  return '/settings';
}

/// Each profile has its own addons, so a switch builds the page afresh.
class _PerProfile extends StatelessWidget {
  const _PerProfile({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => KeyedSubtree(key: ValueKey(activeProfile(context.store.db)), child: child);
}

/// Finding the best stream fills the window too, so the player starts in the same frame.
final watchGoRoute = GoRoute(
  path: '/watch/go/:type/:id',
  pageBuilder: (_, s) => NoTransitionPage<void>(
    key: s.pageKey,
    child: _PerProfile(
      child: WatchGoPage(type: s.pathParameters['type']!, id: s.pathParameters['id']!, videoId: s.uri.queryParameters['video'], from: int.tryParse(s.uri.queryParameters['from'] ?? '')),
    ),
  ),
);

/// The player fills the whole window, outside Movies & Shows' frame.
final watchPlayRoute = GoRoute(
  path: '/watch/play',
  pageBuilder: (_, s) => NoTransitionPage<void>(
    key: s.pageKey,
    // Our movies player (watch_our_player.dart). Movies & Shows' own is kept
    // for its tests, which hand it a stand-in playback in place of libmpv.
    child: identical(makeWatchDeck, EngineDeck.new) ? WatchOurPlayer(args: s.extra! as WatchPlayArgs) : WatchPlayer(args: s.extra! as WatchPlayArgs),
  ),
);
