import 'core/sync/vesper_account.dart';
import 'core/sync/lumen_sync.dart'; import 'core/sync/lumen_live.dart';
import 'dart:async' show Timer, unawaited;
import 'dart:io' show Platform, exit;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

import 'core/background_recording.dart';
import 'core/clip_relay.dart';
import 'core/data/capture_data.dart'; import 'core/data/care_data.dart';
import 'core/data/key_data.dart';
import 'core/data/live_proxy_data.dart';
import 'core/data/look_data.dart';
import 'core/data/profile_data.dart';
import 'core/data/update_safety_data.dart';
import 'core/data/upkeep_data.dart';
import 'core/data/watch_data.dart';
import 'core/data_folder.dart';
import 'core/downloads/downloader.dart' show Downloader;
import 'core/lights/lights.dart' show Lights; import 'core/log.dart';
import 'core/popout_wire.dart' show popOutFlag;
import 'core/store.dart';
import 'core/addons/watch_rows.dart' show WatchRows;
import 'core/data/catalog_data.dart' show CatalogData;
import 'core/data/addon_data.dart' show AddonData;
import 'core/tv_box.dart';
import 'core/updates.dart';
import 'core/voice.dart';
import 'screens/settings_device.dart' show reopenMark, reopenedFrom;
import 'screens/alerts.dart';
import 'screens/ambient.dart';
import 'screens/app_keys.dart';
import 'screens/box_apps.dart';
import 'screens/browse.dart';
import 'screens/game_entry.dart';
import 'screens/guide.dart';
import 'screens/home.dart';
import 'screens/live.dart';
import 'screens/matches.dart';
import 'screens/multiview.dart';
import 'screens/bottom_menu.dart';
import 'screens/rail_menu.dart';
import 'screens/nav.dart';
import 'screens/player.dart';
import 'screens/popout.dart';
import 'screens/profiles.dart';
import 'screens/settings.dart';
import 'screens/whats_changed.dart';
import 'screens/settings_about.dart';
import 'screens/side_edit.dart';
import 'screens/sports_board.dart' show SportsTab;
import 'screens/tv_shell.dart';
import 'screens/update_prompt.dart';
import 'screens/watch/watch_player.dart' show watchWindow;
import 'screens/watch/watch_popout_window.dart' show runPopOutWindow;
import 'screens/watch/watch_routes.dart';
import 'screens/window_keys.dart';
import 'ui/logo.dart';
import 'ui/look.dart';
import 'ui/net_image.dart' show netImageDir, trimNetImages;
import 'ui/scale.dart';
import 'ui/subtitle_look.dart' show addSubtitleFontLicenses;
import 'ui/tv.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Started by Vesper itself as the Movies & Shows pop-out window: playback alone, nothing else (ADR 0017).
  if (args.contains(popOutFlag)) return runPopOutWindow();
  addSubtitleFontLicenses();
  // Opened again by Vesper itself after signing out cleared it: the copy before
  // has let go of the data already and waits, on screen, for this window.
  final takesOver = reopenedFrom(args);
  if (takesOver != null) await Future<void>.delayed(const Duration(milliseconds: 300));
  // Started by Windows to record: no window, nothing to play, and it closes when done.
  final background = Platform.isWindows && args.contains(recordFlag);
  // Before anything opens the data folder: 0.1.1 to 0.1.10 kept it somewhere else.
  final appData = Platform.isWindows ? Platform.environment['APPDATA'] : null;
  if (appData != null) await bringBackDataFolder(appData);
  // A Samsung TV plays through its own player, with no mpv to load.
  if (!isTizen && !background) MediaKit.ensureInitialized();
  if (hasWindow && !background) await windowManager.ensureInitialized();
  // A PC keeps far more pictures than Flutter's 100 MB, so posters are still
  // there coming back from a title (the owner's report, 2026-11-09).
  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = budget.imageCacheMb * 1048576
    ..maximumSize = budget.imageCount;
  final support = await getApplicationSupportDirectory();
  // Android has no Documents to write to, so recordings stay in the app's own storage.
  final saves = hasWindow ? await getApplicationDocumentsDirectory() : (await getExternalStorageDirectory() ?? support);
  final home = p.join(saves.path, 'Lumen');
  vlog.open(p.join(support.path, 'logs'));
  // Posters kept on disk between runs, on a PC (lib/ui/net_image.dart).
  if (hasWindow && !isTv && !background) {
    netImageDir = p.join(support.path, 'pictures');
    unawaited(trimNetImages());
  }
  await finishReset(support.path, home);
  var store = Store(p.join(support.path, 'vesper.db'), support.path, home);
  // Remember this device off (Account): this start signs out and clears the
  // device, as Sign out does, and Vesper opens as new (the owner, 2026-11-17).
  // Only with an account signed in: a box unticked and never signed in to
  // keeps everything.
  if (!background && store.pref(rememberDevicePref) == '0' && await store.accountSession() != null) {
    try {
      await store.signOut();
    } on Object {
      // Cleared all the same.
    }
    await store.resetEverything();
    await finishReset(support.path, home);
    vlog.open(p.join(support.path, 'logs'));
    store = Store(p.join(support.path, 'vesper.db'), support.path, home);
  }
  // Live TV through a VPN's proxy, when it is switched on (Settings, VPN for Live TV),
  // recordings made in the background included. The keystore can be slow on
  // Windows, so the window does not wait for it.
  background ? await store.applyLiveProxy() : unawaited(store.applyLiveProxy());
  // No runApp, so no frame is ever drawn and the window is never shown.
  if (background) return recordInBackground(store);
  _firstPath = store.startPath();
  _listen(store);
  // Downloads that were on their way when Vesper closed carry on (ADR 0019).
  if (hasWindow && !isTv) Downloader.of(store).start();
  // Windows is kept told when the next recording starts, so it can start Vesper for it while closed.
  ensureCaptureScheduler(store, onNext: syncWakeTask);
  if (hasWindow) {
    unawaited(sweepClipFolders());
    // A recording going when the window closes carries on in a background copy.
    await windowManager.setPreventClose(true);
    windowManager.addListener(_Closing(store));
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(size: Size(1500, 900), minimumSize: Size(800, 600), center: true, title: 'Lumen', titleBarStyle: TitleBarStyle.hidden, backgroundColor: Ink0.bg),
      () async {
        await windowManager.show();
        await windowManager.focus();
        // The copy before can go now that this window is up (reopenAppNow).
        if (takesOver != null) {
          try {
            reopenMark(takesOver).writeAsStringSync('up');
          } on Object {
            // It goes after a while all the same.
          }
        }
      },
    );
  }
  // Once: Lumen's orange over the colour Vesper left (its gold still tinted the films' player: 2026-12-02).
  if (store.pref('lumen.orange_once') == null) {
    store.setPref('accent', defaultAccent);
    store.setPref('lumen.orange_once', '1');
  }
  runApp(StoreScope(store: store, child: const VesperApp()));
  // Movies & Shows made ready a moment after launch: the addons' links read
  // from the keystore (slow on Windows) and Home's rows from the kept replies,
  // so opening it is not a black wait (the owner's report, 2026-11-09).
  if (hasWindow && !isTv && !background) {
    Timer(const Duration(seconds: 2), () async {
      try {
        // Once: Autoplay set to the best stream becomes the first addon's, the
        // owner's choice (2026-11-10). Changing it back afterwards sticks.
        if (store.watchPref('watch.autoplay') == 'best' && store.watchPref('watch.autoplay.first_once') == null) {
          store.setWatchPref('watch.autoplay', 'first');
          store.setWatchPref('watch.autoplay.first_once', '1');
        }
        await store.watchCatalogKey();
        await store.warmAddonLinks();
        await store.loadHomeRows((_) {});
      } on Object {
        // Only a head start; Movies & Shows does all this itself when opened.
      }
    });
  }
  // TV mode on a PC fills the screen, the way a TV shows it. F leaves full
  // screen. Only after the first frame: going full screen before it left the
  // picture white at the old window size.
  // Open in full screen (Settings, Appearance): the whole screen, the taskbar too, as a game does (the owner, 2026-12-02)
  if (hasWindow && !background && (isTv || store.pref(startFullPref) == '1')) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await windowManager.setFullScreen(true);
      // Going full screen can leave the window hidden, and the runner no
      // longer shows it again at the first frame (ADR 0017), so it is shown here.
      await windowManager.show();
      await windowManager.focus();
    });
  }
  if (isTv) {
    void leavePlayerThenGo(String path) => _goKey(path);
    tvNav.listen = () => leavePlayerThenGo('/search?voice=1');
    voice.answer(search: (text) => leavePlayerThenGo('/search?q=${Uri.encodeQueryComponent(text)}'), listen: tvNav.listen!);
    // The PC's TV mode keeps the mic, so it looks like the box it stands in for.
    if (Platform.isAndroid) {
      unawaited(voice.check());
      // Whether Vesper is the home screen, for the Apps page in the rail.
      unawaited(tvBox.refresh());
    }
  }
  final news = versionToAnnounce(store);
  // What changed since last time (whats_changed.dart), after the version's own card if any.
  final changes = changesToAnnounce(store);
  if (news != null || changes.isNotEmpty) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final at = _rootKey.currentContext;
      if (at == null) return;
      if (news != null) await showWhatsNew(at, news);
      if (changes.isNotEmpty && at.mounted) await showChanges(at, changes);
    });
  }
  // An update shows as a line at the top the moment it is found, at launch or while Vesper is open.
  // Nothing installs until a whole copy of what the person set up is saved.
  updateRun.beforeInstall = (u) => store.copyBeforeUpdate(u.version);
  startCare(store);
  // A signed-in Vesper account keeps this device in step with the others.
  LumenSync.start(store);
  // Live TV the same on every device, change by change (the owner, 2026-12-21)
  LumenLive.start(store);
  // Home sits underneath, so leaving the player or a channel that fails has somewhere to land.
  // The launch picker comes first, so nothing plays for the wrong person.
  final last = store.needsProfilePick ? null : store.startChannel();
  if (last != null) WidgetsBinding.instance.addPostFrameCallback((_) => _router.push<void>('/play', extra: PlayArgs(channel: last, instant: true)));
}

final _rootKey = GlobalKey<NavigatorState>();

/// Closing the window. It goes from the screen at once; anything recording is
/// handed to a background copy, the log is written out, and Vesper ends.
///
/// Ending directly, rather than letting the engine wind down, is what keeps
/// closing quick: a preview or pop-out still holding a live stream could keep
/// the process alive for many seconds after the window had gone. Every change
/// is already in the database as it happens, and SQLite's journal survives the
/// process ending at any moment, so nothing is lost by not waiting.
class _Closing with WindowListener {
  _Closing(this.store);
  final Store store;
  bool _going = false;

  @override
  Future<void> onWindowClose() async {
    if (_going) return;
    _going = true;
    await windowManager.hide();
    try {
      // The background copy carries on either way, and Windows lets go of the lock when this one ends.
      await handOffRecordings(store).timeout(const Duration(seconds: 5), onTimeout: () {});
      // A pop-out recording a show marks it finished, but is not waited on for long.
      await popOut.close().timeout(_closeWait, onTimeout: () {}); await Lights.i.closing(); // a film was on: the room's lights back
      // The pop-out window says where it got to, and closes. It would close anyway, as this one ends.
      await watchWindow.close().timeout(_closeWait, onTimeout: () {});
      await LumenSync.running?.clock.closing(); // what was just watched, for the TV and the phone
    } catch (_) {
      // Closing never stops for a recording that would not let go.
    }
    vlog.info('app', 'Closed');
    await vlog.flush().timeout(_closeWait, onTimeout: () {});
    exit(0);
  }
}

const _closeWait = Duration(seconds: 2);

/// Where this launch opens. Read once, by the router, after the store is open.
var _firstPath = '/home';

final _trail = BackTrail();

/// Errors go to the log, the keys go to their commands, and routes are followed
/// so Back and Last screen know where the person has been.
void _listen(Store store) {
  final showError = FlutterError.onError;
  FlutterError.onError = (d) {
    vlog.info('error', d.exceptionAsString());
    showError?.call(d);
  };
  _router.routerDelegate.addListener(() {
    final path = _router.state.uri.path;
    _trail.visit(path);
    store.noteScreen(path);
  });
  if (isTv) return;
  final keys = AppKeys(store: store, go: _goKey, back: _backKey, sheet: () => _rootKey.currentContext);
  FocusManager.instance.addLateKeyEventHandler(keys.handle);
}

/// A key that goes somewhere leaves the player first, as a note does.
void _goKey(String path) async {
  if (_router.state.matchedLocation == '/play') {
    _router.pop();
    await Future<void>.delayed(_playerLetsGo);
  }
  _router.go(path);
}

void _backKey() {
  if (_rootKey.currentState?.canPop() ?? false) {
    _rootKey.currentState!.maybePop();
  } else {
    final to = _trail.back();
    if (to != null) _router.go(to);
  }
}

// Moving around feels connected rather than cut.
/// A page in the shell. No route transition, so the page before it leaves in the
/// same frame.
Page<void> shellPage(GoRouterState s, Widget child) => CustomTransitionPage(
  key: s.pageKey,
  child: child,
  transitionDuration: Duration.zero,
  reverseTransitionDuration: Duration.zero,
  transitionsBuilder: (_, _, _, w) => PageEnter(child: w),
);

final _router = GoRouter(
  navigatorKey: _rootKey,
  initialLocation: _firstPath,
  routes: [
    ShellRoute(
      builder: (_, s, child) => Shell(path: s.uri.path, child: child),
      routes: [
        for (final (path, screen) in <(String, Widget)>[
          ('/home', const HomeScreen()),
          ('/guide', const GuideScreen()),
          ('/movies', const MediaScreen(kind: 'movie')),
          ('/series', const MediaScreen(kind: 'series')),
          ('/sports', const SportsTab()),
          ('/saved', const SavedScreen()),
          ('/recordings', const CapturesScreen()),
          ('/settings', const PinGate(child: SettingsScreen())),
          ('/multiview', const MultiviewScreen()),
          ('/matches', const PinGate(child: MatchesScreen())),
          ('/apps', const BoxAppsScreen()),
        ])
          GoRoute(path: path, pageBuilder: (_, s) => shellPage(s, screen)),
        // On a PC, Movies sits in Lumen's own frame, a tab like the others (the owner, 2026-12-02).
        if (!isTv) watchRoutes,
        GoRoute(
          path: '/live',
          pageBuilder: (_, s) {
            final starred = s.uri.queryParameters['list'] == 'starred';
            return shellPage(s, LiveScreen(key: ValueKey(starred), starred: starred));
          },
        ),
        GoRoute(
          path: '/search',
          pageBuilder: (_, s) {
            final q = s.uri.queryParameters;
            return shellPage(s, SearchScreen(key: ValueKey(s.uri.query), initial: q['q'] ?? '', listen: q['voice'] == '1'));
          },
        ),
        GoRoute(
          path: '/game/:id',
          pageBuilder: (_, s) => shellPage(s, GameEntry(key: ValueKey(s.pathParameters['id']), id: s.pathParameters['id']!)),
        ),
        GoRoute(
          path: '/title/:id',
          pageBuilder: (_, s) => shellPage(s, TitleScreen(id: s.pathParameters['id']!)),
        ),
      ],
    ),
    if (isTv) watchRoutes,
    watchGoRoute,
    watchPlayRoute,
    GoRoute(
      path: '/play',
      parentNavigatorKey: _rootKey,
      pageBuilder: (_, s) {
        final a = s.extra! as PlayArgs;
        // No zoom in or out: scaling a whole page over video drops frames.
        return NoTransitionPage<void>(
          key: s.pageKey,
          child: PlayerScreen(args: a),
        );
      },
    ),
  ],
);

class VesperApp extends StatefulWidget {
  const VesperApp({super.key});
  @override
  State<VesperApp> createState() => _VesperAppState();
}

class _VesperAppState extends State<VesperApp> {
  ThemeData? _theme;
  String? _look;

  // A new theme rebuilds every screen, so it is made only when the look changes.
  ThemeData _themeFor(Store store) {
    final look = '${store.pref('accent')}|${store.pref(themePref)}';
    if (look != _look) {
      _look = look;
      _theme = buildTheme(accentFrom(store.pref('accent')), tone: toneFrom(store.pref(themePref)));
    }
    return _theme!;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    clockHours24 = store.clock24;
    rowScale = store.density.rows;
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'Lumen',
      theme: _themeFor(store),
      routerConfig: _router,
      builder: (_, child) {
        final app = AlertLayer(
          open: _openFromNote,
          banner: const UpdateStrip(),
          bannerInset: _bannerInset,
          child: PopOutLayer(
            // Back to the game's own player when the stream came from one.
            onExpand: (p) => expandPopOut(p, () => _router.push<void>('/play', extra: PlayArgs(popped: p, clip: p.clip))),
            child: child ?? const SizedBox.shrink(),
          ),
        );
        if (isTv) return TvFrame(navigator: _rootKey, child: app);
        return Stack(
          fit: StackFit.expand,
          children: [
            UiScale(scale: store.uiScale, child: app),
            Positioned.fill(child: ZoomWheel(onStep: store.stepUiScale)),
          ],
        );
      },
    );
  }
}

// Many accounts allow one stream, so the player lets go before the next thing opens.
const _playerLetsGo = Duration(milliseconds: 350);

/// A note sits above the router, so it opens things from here.
Future<void> _openFromNote(String path, {Object? extra}) async {
  if (_router.state.matchedLocation == '/play') {
    _router.pop();
    await Future<void>.delayed(_playerLetsGo);
  }
  _router.push<void>(path, extra: extra);
}

/// The update line runs from the side panel's edge to just short of the
/// clock and the window's buttons, across the top of the page.
EdgeInsets _bannerInset(double width) => EdgeInsets.only(left: _sideGap + (width >= _sideFoldsAt ? _sideW : _sideNarrow) + _sideGap, right: 170);

List<(String, List<(String, String, IconData, IconData)>)> get _nav => menuNav;

const _sideW = 216.0;
const _sideFoldsAt = 980.0;
const _sideNarrow = 64.0;
const _sideGap = 8.0;
const _headH = 33.0;
const _rowH = 35.0;

class Shell extends StatelessWidget {
  const Shell({super.key, required this.path, required this.child});
  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final nav = arrangeNav(_nav, (n) => n.$1, hidden: {...store.menuLeftOut, if (store.kidsMode) '/watch'}, order: store.menuOrder);
    if (isTv) return TvShell(path: path, nav: nav, backdrop: const Ambient(), child: child);
    // The picker at launch takes the whole window, with only the window keys left.
    final pick = store.needsProfilePick;
    // Below this the labels would cost the page more than they give.
    final roomy = MediaQuery.sizeOf(context).width >= _sideFoldsAt;
    final labels = store.sideLabels && roomy;
    final side = labels ? _sideW : _sideNarrow;
    // the phone's menu, floating at the foot, in place of the side one (Settings, Appearance)
    final bottom = store.bottomMenu;
    // or the thin rail of icons on the left, its names sliding out over the page
    final rail = store.railMenu;
    return ValueListenableBuilder(
      valueListenable: multiAlone,
      builder: (_, alone, _) => Focus(
        autofocus: true,
        child: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: Ambient()),
              AnimatedPositioned(
                duration: motion(context, glide),
                curve: ease,
                top: 0,
                bottom: 0,
                right: 0,
                left: pick || alone || bottom ? 0 : rail ? (store.railOpen == 'names' ? railWide : railNarrow) + railGap : side + _sideGap,
                // Home and Movies run under the window's keys to the top edge, as Vesper does, with no
                // black strip over their pictures (the owner, 2026-12-02); the rest keep the strip's room.
                child: Stack(
                  children: [
                    Positioned.fill(
                      top: alone || pick || path == '/home' || path.startsWith('/watch') ? 0 : 40,
                      child: pick
                          ? const ProfileGate()
                          // the pages run to the window's foot, the menu floating over them (the owner, 2026-12-02)
                          : child,
                    ),
                    // a shade along the top, so the clock and the window's keys show over a bright picture
                    if (!alone && !pick && (path == '/home' || path.startsWith('/watch')))
                      const Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 96,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB3000000), Color(0x00000000)])),
                          ),
                        ),
                      ),
                    if (!alone)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 40,
                        child: Stack(
                          children: [
                            const Positioned(left: 0, right: 0, top: 0, height: 30, child: DragToMoveArea(child: SizedBox.expand())),
                            Row(
                              children: [
                                const Spacer(),
                                Text(clock(DateTime.now().millisecondsSinceEpoch ~/ 1000), style: ts(13, c: Ink0.dim)),
                                const SizedBox(width: 8),
                                const WindowKeys(),
                                const SizedBox(width: 4),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (!pick && !alone && bottom)
                Positioned(left: 0, right: 0, bottom: 0, child: Center(child: BottomMenu(path: path, kids: store.kidsMode))),
              if (!pick && !alone && rail)
                Positioned(left: railGap, top: railGap, bottom: railGap, child: RailMenu(path: path, kids: store.kidsMode)),
              if (!pick && !alone && !bottom && !rail)
                AnimatedPositioned(
                  duration: motion(context, glide),
                  curve: ease,
                  left: _sideGap,
                  top: _sideGap,
                  bottom: _sideGap,
                  width: side,
                  // Laid out at its final width, so the slide only uncovers it.
                  child: Glass0(
                    radius: 18,
                    blur: 0,
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: side,
                      maxWidth: side,
                      child: _Sidebar(path, nav, labels: labels),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar(this.path, this.nav, {required this.labels});
  final String path;
  final List<(String, List<(String, String, IconData, IconData)>)> nav;
  final bool labels;

  // Rows have fixed heights, so the pill's place is simple arithmetic.
  double? _pillTop() {
    var y = 0.0;
    for (final (_, items) in nav) {
      y += _headH;
      for (final n in items) {
        if (path.startsWith(n.$1)) return y;
        y += _rowH;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final top = _pillTop();
    // Room for the Hidden row too, while any place is hidden.
    final someHidden = store.menuHiddenByPerson.isNotEmpty;
    final height = nav.fold(0.0, (h, g) => h + _headH + g.$2.length * _rowH) + (someHidden ? _headH + _rowH : 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 52,
          child: DragToMoveArea(
            child: Padding(
              padding: EdgeInsets.only(left: labels ? 18 : 0),
              child: Align(
                alignment: labels ? Alignment.centerLeft : Alignment.center,
                child: VesperLogo(height: 30, words: labels),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Card0(
            onTap: () => context.go('/search'),
            radius: 9,
            color: Ink0.text.withValues(alpha: 0.09),
            hoverColor: Ink0.text.withValues(alpha: 0.14),
            pad: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            child: Row(
              children: [
                const Icon(Icons.search_rounded, size: 16, color: Ink0.dim),
                if (labels) ...[
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text('Search', style: ts(13.5, c: Ink0.dim)),
                  ),
                  Text(store.keys.labels(Cmd.search).firstOrNull ?? '', style: ts(11.5, c: Ink0.faint)),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: SizedBox(
              height: height,
              child: Stack(
                children: [
                  AnimatedPositioned(
                    top: top ?? 0,
                    left: 0,
                    right: 0,
                    height: _rowH - 1,
                    duration: motion(context, slide),
                    curve: ease,
                    child: AnimatedOpacity(
                      opacity: top == null ? 0 : 1,
                      duration: quick,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(color: Ink0.text.withValues(alpha: 0.13), shape: squircle(9)),
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (group, items) in nav) ...[
                        SizedBox(
                          height: _headH,
                          child: labels
                              ? Padding(
                                  padding: const EdgeInsets.fromLTRB(10, 12, 0, 0),
                                  child: Text(
                                    group,
                                    style: ts(12, w: FontWeight.w600, c: Ink0.faint),
                                  ),
                                )
                              : null,
                        ),
                        for (final n in items) sideEditable(context, n.$1, n.$2, [for (final x in items) x.$1], _SideItem(n.$1, n.$2, n.$3, n.$4, path.startsWith(n.$1), labels: labels)),
                      ],
                      if (someHidden) ...[const SizedBox(height: _headH), HiddenMenuRow(labels: labels, height: _rowH)],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (store.stage != null && labels)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 14, 4),
            child: Row(
              children: [
                SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: Ink0.dim)),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    store.stageCount > 0 ? '${store.stage} · ${store.stageCount}' : store.stage!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(12.5, c: Ink0.dim),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
          child: _SideItem('/settings', 'Settings', Icons.settings_outlined, Icons.settings_rounded, path.startsWith('/settings'), solo: true, labels: labels),
        ),
        ProfileButton(compact: !labels),
        // A window too narrow for labels has no choice to offer.
        if (MediaQuery.sizeOf(context).width >= _sideFoldsAt)
          Align(
            alignment: labels ? Alignment.centerRight : Alignment.center,
            child: IconButton(
              tooltip: labels ? 'Hide menu labels' : 'Show menu labels',
              iconSize: 17,
              visualDensity: VisualDensity.compact,
              onPressed: () => store.setPref(sideLabelsPref, labels ? '0' : '1'),
              icon: Icon(labels ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: Ink0.faint),
            ),
          ),
      ],
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem(this.path, this.label, this.icon, this.iconOn, this.on, {this.solo = false, this.labels = true});
  final String path;
  final String label;
  final IconData icon;
  final IconData iconOn;
  final bool on;

  /// Sits apart from the list, so it shows its own selection rather than the pill.
  final bool solo;

  /// False shows the icon alone, with the name as a tooltip.
  final bool labels;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: _rowH,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Tooltip(
        message: labels ? '' : label,
        child: Card0(
          onTap: () {
            on ? pressedAgain(context, path) : leavePage(() => context.go(path));
          },
          instant: true,
          radius: 9,
          color: on && solo ? Ink0.text.withValues(alpha: 0.13) : Colors.transparent,
          hoverColor: on ? (solo ? Ink0.text.withValues(alpha: 0.13) : Colors.transparent) : Ink0.text.withValues(alpha: 0.07),
          pad: EdgeInsets.symmetric(horizontal: labels ? 10 : 0),
          child: Row(
            mainAxisAlignment: labels ? MainAxisAlignment.start : MainAxisAlignment.center,
            children: [
              Icon(on ? iconOn : icon, size: 18, color: on ? context.accent : Ink0.dim),
              if (labels) ...[
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(14, w: on ? FontWeight.w500 : FontWeight.w400),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
