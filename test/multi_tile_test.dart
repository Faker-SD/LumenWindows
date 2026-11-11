import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/key_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/multi_layout.dart';
import 'package:vesper/screens/multi_tile.dart';
import 'package:vesper/screens/multiview.dart';
import 'package:vesper/ui/level_bar.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

typedef K = LogicalKeyboardKey;

// Tiles are drawn here with a plain picture in place of video, so nothing plays.

class _Seen {
  final calls = <String>[];
  final levels = <double>[];
  TileActs acts({bool player = true, bool move = true}) => TileActs(
    sound: () => calls.add('sound'),
    mute: () => calls.add('mute'),
    level: levels.add,
    change: () => calls.add('change'),
    close: () => calls.add('close'),
    reload: () => calls.add('reload'),
    big: () => calls.add('big'),
    move: move ? () => calls.add('move') : null,
    player: player ? () => calls.add('player') : null,
  );
}

const _picture = Key('picture');

Widget _tile(_Seen seen, {bool loud = false, double level = 100, TileSize size = TileSize.grid, Duration? hideAfter}) => MultiTileView(
  title: 'Sports One',
  now: 'The late game',
  why: 'Likely: the guide lists this game',
  picture: const ColoredBox(key: _picture, color: Colors.black),
  note: const SizedBox.shrink(),
  acts: seen.acts(),
  loud: loud,
  level: level,
  size: size,
  hideAfter: hideAfter,
);

Future<void> _pump(WidgetTester t, Widget child) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(1600, 900);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: buildTheme(accentFrom(null)), home: Scaffold(body: Center(child: SizedBox(width: 640, height: 360, child: child)))));
}

double _shown(WidgetTester t, String tip) => t.widget<AnimatedOpacity>(find.ancestor(of: find.byTooltip(tip), matching: find.byType(AnimatedOpacity)).first).opacity;

Future<TestGesture> _hover(WidgetTester t) async {
  final g = await t.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: Offset.zero);
  addTearDown(g.removePointer);
  await g.moveTo(t.getCenter(find.byKey(_picture)));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
  return g;
}

void main() {
  setUp(() => tvMode = false);
  tearDown(() => tvMode = null);

  group('the overlay on a computer', () {
    testWidgets('the keys wait for the mouse, then fade after a moment', (t) async {
      final seen = _Seen();
      await _pump(t, _tile(seen, hideAfter: const Duration(seconds: 2)));
      expect(_shown(t, 'Reload this channel'), 0);
      expect(find.text('Sports One'), findsNWidgets(2), reason: 'the name is always readable at rest');
      await _hover(t);
      expect(_shown(t, 'Reload this channel'), 1);
      expect(find.text('The late game'), findsWidgets);
      expect(find.text('Likely: the guide lists this game'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(milliseconds: 300));
      expect(_shown(t, 'Reload this channel'), 0, reason: 'like the player, the keys go once the mouse rests');
    });

    testWidgets('in the grid the keys stay for as long as the mouse is over the tile', (t) async {
      final seen = _Seen();
      await _pump(t, _tile(seen));
      final g = await _hover(t);
      await t.pump(const Duration(seconds: 10));
      expect(_shown(t, 'Reload this channel'), 1, reason: 'a resting mouse still sees them');
      await g.moveTo(const Offset(-50, -50));
      await t.pump(const Duration(milliseconds: 400));
      expect(_shown(t, 'Reload this channel'), 0);
    });

    testWidgets('every key does its own thing', (t) async {
      final seen = _Seen();
      await _pump(t, _tile(seen));
      await _hover(t);
      for (final (tip, call) in [('Reload this channel', 'reload'), ('Change channel', 'change'), ('Fill Multi with this tile (M)', 'big'), ('Open in the full player', 'player'), ('Close tile', 'close'), ('Play sound from this tile', 'sound')]) {
        await t.tap(find.byTooltip(tip));
        await t.pump(const Duration(milliseconds: 400));
        expect(seen.calls.last, call, reason: tip);
      }
      expect(find.byTooltip('Move to the next spot'), findsNothing, reason: 'a mouse drags instead');
    });

    testWidgets('the sound says plainly whether it is on, and the sound tile has a level', (t) async {
      final seen = _Seen();
      await _pump(t, _tile(seen));
      await _hover(t);
      expect(find.text('Sound off'), findsOneWidget);
      expect(find.byType(LevelBar), findsNothing);

      // The same tile, still under the mouse, as the sound arrives and is muted.
      await _pump(t, _tile(seen, loud: true));
      expect(find.text('Sound on'), findsOneWidget);
      expect(find.byType(LevelBar), findsOneWidget);
      await t.tap(find.byTooltip('Mute'));
      expect(seen.calls.last, 'mute');

      await _pump(t, _tile(seen, loud: true, level: 0));
      expect(find.text('Sound off'), findsOneWidget);
      expect(find.byTooltip('Turn sound on'), findsOneWidget);
    });

    testWidgets('the level slider moves the sound, not the tile', (t) async {
      final seen = _Seen();
      await _pump(t, Draggable<int>(data: 0, feedback: const Text('dragging'), child: _tile(seen, loud: true)));
      final hover = await _hover(t);
      await hover.removePointer();
      final g = await t.startGesture(t.getCenter(find.byType(LevelBar)), kind: PointerDeviceKind.mouse);
      await g.moveBy(const Offset(20, 0));
      await t.pump();
      await g.moveBy(const Offset(20, 0));
      await t.pump();
      expect(find.text('dragging'), findsNothing);
      await g.up();
      await t.pump();
      expect(seen.levels, isNotEmpty);
    });

    testWidgets('a click picks the sound, and a double click fills Multi', (t) async {
      final seen = _Seen();
      await _pump(t, _tile(seen));
      await t.tap(find.byKey(_picture));
      await t.pump(const Duration(milliseconds: 50));
      expect(seen.calls, ['sound']);
      await t.tap(find.byKey(_picture));
      await t.pump(const Duration(milliseconds: 400));
      expect(seen.calls, ['sound', 'sound', 'big']);
    });

    testWidgets('the big tile offers the way back, and its right-click menu has the rest', (t) async {
      final seen = _Seen();
      await _pump(t, _tile(seen, size: TileSize.big));
      await _hover(t);
      expect(find.byTooltip('Back to the grid (M)'), findsOneWidget);
      await t.tap(find.byKey(_picture), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      for (final item in ['Change channel', 'Back to the grid', 'Reload', 'Open in the full player', 'Close tile']) {
        expect(find.text(item), findsWidgets, reason: item);
      }
      await t.tap(find.text('Reload').last);
      await t.pumpAndSettle();
      expect(seen.calls.last, 'reload');
    });

    testWidgets('a thumbnail has no keys, and a click makes it the big one', (t) async {
      final seen = _Seen();
      await _pump(t, _tile(seen, size: TileSize.thumb));
      await _hover(t);
      expect(find.byTooltip('Reload this channel'), findsNothing);
      await t.tap(find.byKey(_picture));
      await t.pump(const Duration(milliseconds: 400));
      expect(seen.calls, ['big']);
    });
  });

  group('the layout', () {
    Future<Map<int, (TileSize, Size)>> laid(WidgetTester t, int? big) async {
      final got = <int, (TileSize, Size)>{};
      await _pump(
        t,
        MultiArea(
          count: 4,
          cols: 2,
          big: big,
          filled: const [0, 1, 3],
          slot: (i, size, w, h) {
            got[i] = (size, Size(w, h));
            return const SizedBox.expand();
          },
        ),
      );
      return got;
    }

    testWidgets('the grid gives every slot the same room', (t) async {
      final got = await laid(t, null);
      expect(got.keys.toSet(), {0, 1, 2, 3});
      expect(got.values.map((v) => v.$1).toSet(), {TileSize.grid});
    });

    testWidgets('a big tile fills Multi and the others play on in a row under it', (t) async {
      final got = await laid(t, 1);
      expect(got[1]!.$1, TileSize.big);
      expect(got[1]!.$2.width, 640);
      expect(got[0]!.$1, TileSize.thumb);
      expect(got[3]!.$1, TileSize.thumb);
      expect(got.containsKey(2), isFalse, reason: 'an empty slot is left out of the row');
      expect(got[1]!.$2.height + 10 + got[0]!.$2.height, closeTo(360, 0.01));
      expect(got[0]!.$2.width, lessThan(640 / 2));
    });
  });

  group('keys', () {
    test('M fills Multi, on Multi only, and takes no key from anything else there', () {
      final m = KeyMap();
      expect(m.of(Cmd.maximize).single.key, K.keyM);
      expect(Cmd.maximize.scope, KeyScope.multi);
      expect(m.holder(Cmd.maximize, const Bind(K.keyM)), isNull, reason: 'Mute is in the player, which Multi never meets');
    });

    testWidgets('F fills the screen with the tiles alone, and Esc comes back', (t) async {
      final dir = Directory.systemTemp.createTempSync('vmtile');
      final s = (await t.runAsync(() async => Store(p.join(dir.path, 'v.db'), dir.path, dir.path)))!;
      addTearDown(() async {
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          s.dispose();
        });
      });
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1500, 900);
      addTearDown(t.view.reset);
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: MultiviewScreen()))));
      await t.pump();
      expect(find.text('Multi'), findsOneWidget);
      expect(find.textContaining('M fills Multi'), findsOneWidget);
      await t.sendKeyEvent(K.keyF);
      await t.pump();
      expect(multiAlone.value, isTrue, reason: 'the shell hides its menu and window bar');
      expect(find.text('Multi'), findsNothing);
      expect(find.text('Add a channel'), findsNWidgets(2), reason: 'the tiles stay');
      await t.sendKeyEvent(K.keyM);
      await t.pump();
      expect(t.takeException(), isNull, reason: 'M with no tile does nothing');
      await t.sendKeyEvent(K.escape);
      await t.pump();
      expect(multiAlone.value, isFalse);
      expect(find.text('Multi'), findsOneWidget);
    });
  });

  group('on a remote', () {
    setUp(() => tvMode = true);

    Future<void> press(WidgetTester t, K key, {bool hold = false}) async {
      final phys = key == K.goBack ? PhysicalKeyboardKey.escape : null;
      await simulateKeyDownEvent(key, physicalKey: phys);
      if (hold) await t.pump(longPress + const Duration(milliseconds: 40));
      await simulateKeyUpEvent(key, physicalKey: phys);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

    testWidgets('focus shows the keys, Down reaches them, OK picks the sound and a hold opens the menu', (t) async {
      final seen = _Seen();
      final root = GlobalKey<NavigatorState>();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1920, 1080);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: root,
          theme: buildTheme(accentFrom(null)),
          builder: (_, c) => TvFrame(navigator: root, child: c!),
          home: Scaffold(body: Center(child: SizedBox(width: 760, height: 420, child: _tile(seen)))),
        ),
      );
      double keys() => t.widget<AnimatedOpacity>(find.ancestor(of: find.text('Sound off'), matching: find.byType(AnimatedOpacity)).first).opacity;
      expect(keys(), 0);
      t.widget<FocusableActionDetector>(find.descendant(of: find.byType(MultiTileView), matching: find.byType(FocusableActionDetector)).first).focusNode!.requestFocus();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(focused(), 'multi tile');
      expect(keys(), 1, reason: 'the tile in focus shows its keys');

      await press(t, K.arrowDown);
      expect(focused(), 'multi tile keys');
      await press(t, K.arrowRight);
      expect(find.text('Reload this channel'), findsOneWidget, reason: 'a remote has no tooltips, so the key in focus is named');
      await press(t, K.select);
      expect(seen.calls.last, 'reload');
      for (var i = 0; i < 4; i++) {
        await press(t, K.arrowRight);
      }
      expect(find.text('Move to the next spot'), findsOneWidget, reason: 'Move is a key for a remote');
      await press(t, K.arrowUp);
      expect(focused(), 'multi tile');

      await press(t, K.select);
      expect(seen.calls.last, 'sound');
      await press(t, K.select, hold: true);
      await t.pumpAndSettle();
      expect(find.text('Fill Multi with this tile'), findsOneWidget);
      expect(find.text('Reload'), findsOneWidget);
      await t.tap(find.text('Fill Multi with this tile'));
      await t.pumpAndSettle();
      expect(seen.calls.last, 'big');
    });
  });
}
