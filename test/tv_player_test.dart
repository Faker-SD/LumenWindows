import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'demo_source.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/player.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

typedef K = LogicalKeyboardKey;

// The real player, driven by key. It needs libmpv, which only a Windows build
// has, so without one this file skips rather than fails. Nothing plays here: no
// stream opens and no video surface exists, only the screen and its keys.
const _libmpv = 'build/windows/x64/runner/Debug/libmpv-2.dll';

PhysicalKeyboardKey? _physical(K key) => key == K.goBack || key == K.guide ? PhysicalKeyboardKey.escape : null;

Future<void> _press(WidgetTester t, K key) async {
  await simulateKeyDownEvent(key, physicalKey: _physical(key));
  await simulateKeyUpEvent(key, physicalKey: _physical(key));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

String _focused() {
  final c = FocusManager.instance.primaryFocus?.context;
  final words = <String>[];
  void walk(Element e) {
    final w = e.widget;
    if (w is Text && w.data != null) words.add(w.data!);
    e.visitChildren(walk);
  }

  if (c is Element) walk(c);
  return words.join(' ');
}

void main() {
  final have = File(_libmpv).existsSync();
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    if (!have) return;
    MediaKit.ensureInitialized(libmpv: File(_libmpv).absolute.path);
    // media_kit_video's plugin is not there in a test, and nothing draws here anyway.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('com.alexmercerind/media_kit_video'), (_) async => null);
  });

  setUp(() => tvMode = true);
  tearDown(() => tvMode = null);

  testWidgets('the real player on a remote', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('vtp');
    final store = (await t.runAsync(() async {
      final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
      expect(await s.addPlaylist(await s.demoPlaylist()), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return s;
    }))!;
    final first = store.sql("SELECT id FROM item WHERE kind = 'live' ORDER BY number LIMIT 1").first['id'] as String;
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/home',
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const Scaffold(body: Focus(autofocus: true, child: Text('home')))),
        GoRoute(path: '/play', parentNavigatorKey: root, builder: (_, s) => PlayerScreen(args: s.extra! as PlayArgs)),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(routerConfig: router, theme: buildTheme(accentFrom(null)), builder: (_, c) => TvFrame(navigator: root, child: c!))));
    await t.pump();
    router.push('/play', extra: PlayArgs(channel: first));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(t.takeException(), isNull);
    // The controls stay in the tree, faded out and out of focus's reach.
    double shown() => t.widget<AnimatedOpacity>(find.ancestor(of: find.text('Guide'), matching: find.byType(AnimatedOpacity)).first).opacity;
    expect(shown(), 0, reason: 'the controls start hidden on a remote');

    // Up tunes the next channel without the controls coming up.
    await _press(t, K.arrowUp);
    expect(find.textContaining('Open Sport'), findsWidgets);
    expect(shown(), 0);

    // Left rewinds with the controls down, and says so.
    await _press(t, K.arrowLeft);
    expect(find.text('Back 10 seconds'), findsOneWidget);
    expect(shown(), 0);

    // OK shows the controls, on the play button.
    await _press(t, K.select);
    expect(_focused(), 'Pause');

    // Now the arrows walk the controls, with nothing lost at either end.
    await _press(t, K.arrowRight);
    expect(_focused(), 'Back');
    await _press(t, K.arrowRight);
    await _press(t, K.arrowRight);
    expect(_focused(), 'Guide');
    await _press(t, K.arrowRight);
    await _press(t, K.arrowRight);
    expect(_focused(), 'More');
    await _press(t, K.arrowRight);
    expect(_focused(), 'More');

    // OK on More opens the panel, on its first row, and Back closes it and the controls.
    await _press(t, K.select);
    expect(find.text('Stream stats'), findsOneWidget);
    expect(_focused(), contains('Channel + and -'));
    await _press(t, K.goBack);
    expect(find.text('Stream stats'), findsNothing);
    expect(router.state.matchedLocation, '/play');

    // Number keys jump, and the badge shows what was typed.
    await _press(t, K.digit3);
    expect(find.text('3'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1400));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('3'), findsNothing);
    expect(find.textContaining('Cine One'), findsWidgets);

    // A number with no channel says so, and stays where it is.
    await _press(t, K.digit9);
    await t.pump(const Duration(milliseconds: 1400));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('No channel 9'), findsOneWidget);

    // The Guide key opens channels over the picture, and Back closes it.
    await _press(t, K.guide);
    expect(find.text('Starred'), findsOneWidget);
    await _press(t, K.arrowDown);
    await _press(t, K.goBack);
    expect(find.text('Starred'), findsNothing);

    // With controls up, Back only hides them. The next Back leaves.
    await _press(t, K.select);
    expect(shown(), 1);
    await _press(t, K.goBack);
    await t.pump(const Duration(milliseconds: 400));
    expect(shown(), 0);
    expect(router.state.matchedLocation, '/play');
    await _press(t, K.goBack);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('home'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    await t.runAsync(() async {
      await store.refreshScores(days: 8);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      store.dispose();
    });
  }, skip: !have);
}
