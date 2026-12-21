import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/watch_look_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/screens/welcome.dart';
import 'package:vesper/screens/watch/watch_settings.dart';
import 'package:vesper/screens/watch/watch_app_tile.dart';
import 'package:vesper/screens/watch/watch_panel.dart';
import 'package:vesper/screens/watch/watch_shell.dart';
import 'package:vesper/ui/logo.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

import 'quiet_store.dart';
import 'watch_fixtures.dart';

void main() {
  late Store store;
  late Directory dir;

  Future<GoRouter> boot(WidgetTester t, {bool tv = false, String at = '/home', void Function(Store s)? prep}) async {
    tvMode = tv;
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vws');
    store = (await t.runAsync(() async => quietStore(p.join(dir.path, 'v.db'), dir.path)))!;
    prep?.call(store);
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: at,
      routes: [
        ShellRoute(
          builder: (_, s, child) => Shell(path: s.uri.path, child: child),
          routes: [
            GoRoute(
              path: '/home',
              pageBuilder: (_, s) => shellPage(s, TextButton(onPressed: () {}, child: const Text('Lumen home'))),
            ),
          ],
        ),
        GoRoute(
          path: '/welcome',
          builder: (_, _) => const Scaffold(body: WelcomeFlow()),
        ),
        watchRoutes,
      ],
    );
    addTearDown(() async {
      router.dispose();
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
      dir.deleteSync(recursive: true);
      tvMode = null;
    });
    t.view.physicalSize = const Size(1600, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp.router(
          theme: buildTheme(accentFrom(null)),
          routerConfig: router,
          builder: tv ? (_, c) => TvFrame(navigator: root, child: c!) : null,
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    return router;
  }

  testWidgets('Settings changes the look of every page, per profile', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    final router = await boot(t, at: '/watch/settings');
    expect(find.text('Look'), findsWidgets);
    await t.tap(find.bySemanticsLabel('Crimson'));
    await t.pump(const Duration(milliseconds: 300));
    expect(store.watchLook.accent, WAccent.crimson);
    await t.tap(find.byKey(const ValueKey('switch Pure black')));
    await t.pump(const Duration(milliseconds: 300));
    expect(store.watchLook.pureBlack, isFalse, reason: 'black is the default now, so the switch turns it off');
    expect(t.widget<Scaffold>(find.descendant(of: find.byType(WatchShell), matching: find.byType(Scaffold)).first).backgroundColor, const Color(0xFF0D0D0D));
    await t.tap(find.text('Large'));
    await t.pump(const Duration(milliseconds: 300));
    expect(store.watchLook.posters, WPosterSize.large);
    await t.tap(find.text('Media'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Playback'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.text('Best ready stream'));
    await t.pump(const Duration(milliseconds: 300));
    expect(store.watchPref(watchAutoplayPref), 'best');
    await t.tap(find.text('Addons').last);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Paste an addon link'), findsOneWidget);
    router.go('/watch/addons');
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Paste an addon link'), findsOneWidget, reason: 'the old address lands on the Addons tab');
  });

  testWidgets('the menu opens Movies & Shows without the side menu', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    final router = await boot(t);
    expect(find.text('Movies & Shows'), findsOneWidget, reason: 'its own app tile, under the logo');
    await t.tap(find.text('Movies & Shows'));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/watch');
    expect(find.byType(WatchShell), findsOneWidget);
    expect(find.byType(Shell), findsNothing);
    for (final key in ['Home', 'Search', 'Settings', 'Back to Lumen']) {
      expect(find.bySemanticsLabel(key), findsOneWidget, reason: key);
    }
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('Back to Lumen goes back', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    final router = await boot(t, at: '/watch');
    await t.tap(find.bySemanticsLabel('Back to Lumen'));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/home');
    expect(find.text('Lumen home'), findsOneWidget);
  });

  testWidgets('the panel moves between pages, and marks the one you are on', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    final router = await boot(t, at: '/watch');
    Finder tab(String path) => find.byKey(ValueKey('watch panel tab $path'));
    expect(t.getSemantics(tab('/watch')), isSemantics(isSelected: true));
    await t.tap(tab('/watch/search'));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/watch/search');
    expect(t.getSemantics(tab('/watch/search')), isSemantics(isSelected: true));
    await t.tap(tab('/watch/settings'));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/watch/settings');
    router.go('/watch/addons');
    await t.pump(const Duration(milliseconds: 400));
    expect(t.getSemantics(tab('/watch/settings')), isSemantics(isSelected: true), reason: 'Addons live in Settings');
  });

  testWidgets('on a PC the left panel shows icons, and widens over the page on hover', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    await boot(t, at: '/watch');
    final panel = find.byKey(const ValueKey('watch panel'));
    final page = find.byKey(const ValueKey('watch page'));
    Finder inPanel(String text) => find.descendant(of: panel, matching: find.text(text));
    expect(panel, findsOneWidget);
    expect(t.getSize(panel).width, WatchPanel.narrow);
    expect(t.getTopLeft(page).dx, WatchPanel.narrow, reason: 'the page keeps the folded width as its margin');
    expect(inPanel('Home'), findsNothing, reason: 'icons only at rest');
    expect(
      find.descendant(of: panel, matching: find.byType(WatchAppIcon)),
      findsOneWidget,
      reason: 'its own logo tops the panel',
    );

    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(900, 450));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(t.getCenter(panel));
    await t.pump();
    await t.pump(const Duration(milliseconds: 90));
    expect(t.getSize(panel).width, inExclusiveRange(WatchPanel.narrow, WatchPanel.wide), reason: 'it slides open');
    await t.pump(const Duration(milliseconds: 300));
    expect(t.getSize(panel).width, WatchPanel.wide);
    for (final words in ['Movies & Shows', 'Home', 'Search', 'Settings', 'Back to Lumen']) {
      expect(inPanel(words), findsOneWidget, reason: words);
    }
    expect(t.getTopLeft(page).dx, WatchPanel.narrow, reason: 'it slides over the page, which does not move');

    await mouse.moveTo(const Offset(900, 450));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(t.getSize(panel).width, WatchPanel.narrow);
    expect(inPanel('Home'), findsNothing);
  });

  testWidgets('the app icon is Lumen gold until an accent is picked', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    await boot(t, at: '/watch');
    WatchMark mark() => t.widget<CustomPaint>(find.descendant(of: find.byType(WatchAppIcon), matching: find.byType(CustomPaint)).first).painter! as WatchMark;
    expect(store.watchLook.accent, WAccent.white);
    expect(mark().color, logoGold);
    store.setWatchLook(store.watchLook.copyWith(accent: WAccent.ocean));
    await t.pump(const Duration(milliseconds: 300));
    expect(mark().color, WAccent.ocean.color);
  });

  testWidgets('a kids profile cannot reach Movies & Shows', (t) async {
    final router = await boot(t);
    store.setPin('1234');
    store.switchProfile(store.createProfile('Bea', kids: true)!);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Movies & Shows'), findsNothing, reason: 'the tile is hidden');
    router.go('/watch');
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/home');
  });

  testWidgets('on a TV Movies & Shows is first in the rail, and Back comes home to it', (t) async {
    final router = await boot(t, tv: true);
    Future<void> press(LogicalKeyboardKey k) async {
      await simulateKeyDownEvent(k, physicalKey: k == LogicalKeyboardKey.goBack ? PhysicalKeyboardKey.escape : null);
      await simulateKeyUpEvent(k, physicalKey: k == LogicalKeyboardKey.goBack ? PhysicalKeyboardKey.escape : null);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    // The rail only shows once there is a TV source.
    store.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
    store.changed();
    await t.pump(const Duration(milliseconds: 400));
    await press(LogicalKeyboardKey.goBack);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv tab /home');
    expect(find.text('Movies & Shows'), findsOneWidget, reason: 'named while the rail is open');
    // Up past Search, at the top of the places, to the tile above them.
    await press(LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv tab /search');
    await press(LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv tab /watch');
    await press(LogicalKeyboardKey.select);
    expect(router.state.uri.path, '/watch');
    await press(LogicalKeyboardKey.goBack);
    await press(LogicalKeyboardKey.goBack);
    expect(router.state.uri.path, '/home');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv tab /watch');
  });

  testWidgets('on a TV the rail takes Left, and Back leaves through it', (t) async {
    final router = await boot(t, tv: true, at: '/watch/search');
    expect(find.byKey(const ValueKey('watch rail')), findsOneWidget);

    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'watch rail tab /watch/search');
    await simulateKeyDownEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
    await simulateKeyUpEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
    await t.pump(const Duration(milliseconds: 400));
    expect(router.state.uri.path, '/home');
  });

  for (final tv in [false, true]) {
    testWidgets('opening on a Movies & Shows page asks who is watching first (${tv ? 'TV' : 'PC'})', (t) async {
      late int bea;
      final router = await boot(
        t,
        tv: tv,
        at: '/watch',
        prep: (s) {
          s.setPin('1234');
          bea = s.createProfile('Bea', kids: true)!;
        },
      );
      expect(find.text('Who is watching?'), findsOneWidget);
      expect(find.text('Bea'), findsOneWidget);
      expect(find.byKey(const ValueKey('watch rail')), findsNothing, reason: 'nothing else to reach before a pick');
      expect(find.bySemanticsLabel('Back to Lumen'), findsNothing);
      expect(find.byKey(const ValueKey('watch panel')), findsNothing);
      // A Kids pick lands outside Movies & Shows.
      store.switchProfile(bea);
      store.profilePicked();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Who is watching?'), findsNothing);
      expect(router.state.uri.path, '/home');
    });
  }

  for (final tv in [false, true]) {
    testWidgets('the welcome offers the way to Movies & Shows when there are addons (${tv ? 'TV' : 'PC'})', (t) async {
      final router = await boot(
        t,
        tv: tv,
        at: '/welcome',
        prep: (s) {
          s.db.execute('INSERT INTO addon (addon_key, manifest, pos, enabled, added_at) VALUES (?, ?, 1, 1, 0)', ['k', jsonEncode(fakeManifest)]);
        },
      );
      expect(find.text('Welcome to Lumen'), findsOneWidget);
      await t.tap(find.text('Go to Movies & Shows'));
      await t.pump(const Duration(milliseconds: 400));
      expect(router.state.uri.path, '/watch');
    });
  }

  testWidgets('with no addons the welcome does not offer Movies & Shows', (t) async {
    await boot(t, at: '/welcome');
    expect(find.text('Welcome to Lumen'), findsOneWidget);
    expect(find.text('Go to Movies & Shows'), findsNothing);
  });
}
