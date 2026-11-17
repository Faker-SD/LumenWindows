import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/teams.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/data/sports_layout_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/sports.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

// Hide sports lives in the Customize menu of the Sports header.
Future<void> _customize(WidgetTester t) async {
  final named = find.text('Customize');
  await t.tap(named.evaluate().isNotEmpty ? named : find.byTooltip('Customize'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

Future<void> _closeMenu(WidgetTester t) async {
  await t.tapAt(const Offset(2, 2));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('a sport is favorited from its right-click menu, and no button sits beside its tab', (t) async {
    tvMode = false;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1500, 900);
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('vsportmenu');
    final store = (await t.runAsync(() async => Store(p.join(dir.path, 'v.db'), dir.path, dir.path)))!;
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        store.dispose();
      });
    });
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: SportsScreen()))));
    await t.pump();
    final sport = sports.first;
    await t.tap(find.text(sport).first);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Add to favorites'), findsNothing, reason: 'picking a sport adds nothing to the row');

    await t.tap(find.text(sport).first, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Add to favorites'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(store.favoriteSports, [sport]);

    await t.tap(find.text(sport).first, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Remove from favorites'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(store.favoriteSports, isEmpty);
  });

  testWidgets('a sport is dragged along the bar to a new place, and a click still picks it', (t) async {
    tvMode = false;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1500, 900);
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('vsporttabs');
    final store = (await t.runAsync(() async => Store(p.join(dir.path, 'v.db'), dir.path, dir.path)))!;
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        store.dispose();
      });
    });
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: SportsScreen()))));
    await t.pump();
    final first = sports[0], third = sports[2];
    double x(String sport) => t.getCenter(find.text(sport).first).dx;
    expect(x(first), lessThan(x(third)));
    // Press the first sport and drag it past the third (the owner, 2026-11-17).
    final g = await t.startGesture(t.getCenter(find.text(first).first), kind: PointerDeviceKind.mouse);
    await t.pump();
    for (var i = 0; i < 12; i++) {
      await g.moveBy(Offset((x(third) - x(first) + 60) / 12, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pumpAndSettle();
    expect(store.sportTabOrder.indexOf(first), greaterThan(store.sportTabOrder.indexOf(third)), reason: '${store.sportTabOrder}');
    expect(x(first), greaterThan(x(third)), reason: 'the bar shows the new order');
    await t.tap(find.text(third).first);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Add to favorites'), findsNothing);
  });

  testWidgets('a sport is hidden from its right-click menu and brought back from Hide sports', (t) async {
    tvMode = false;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1500, 900);
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('vsporthide');
    final store = (await t.runAsync(() async => Store(p.join(dir.path, 'v.db'), dir.path, dir.path)))!;
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        store.dispose();
      });
    });
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: SportsScreen()))));
    await t.pump();
    final sport = sports.first;
    await t.tap(find.text(sport).first);
    await t.pump(const Duration(milliseconds: 100));

    await t.tap(find.text(sport).first, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Hide $sport'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(store.hiddenSports, [sport]);
    expect(find.text(sport), findsNothing, reason: 'its tab is gone, and the page went back to All');
    await _customize(t);
    expect(find.text('Hide sports  1'), findsOneWidget);

    await t.tap(find.text('Hide sports  1'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Hidden'), findsOneWidget);
    await t.tap(find.text(sport));
    await t.pump();
    expect(store.hiddenSports, isEmpty);
    await t.tap(find.text('Done'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text(sport), findsOneWidget, reason: 'the tab is back');
    await _customize(t);
    expect(find.text('Hide sports'), findsOneWidget);
    await _closeMenu(t);
  });

  testWidgets('a league is hidden from its right-click menu and brought back from Customize leagues', (t) async {
    tvMode = false;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1500, 900);
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('vleaguehide');
    final store = (await t.runAsync(() async => Store(p.join(dir.path, 'v.db'), dir.path, dir.path)))!;
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        store.dispose();
      });
    });
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: SportsScreen()))));
    await t.pump();
    final league = leagueList.firstWhere((l) => l.sport == 'Soccer').name;
    // The row of leagues shows a short name, such as Premier.
    final short = leagueShort(league);
    await t.tap(find.text('Soccer').first);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text(short), findsNothing, reason: 'folded, the row shows only Leagues');
    final leagues = find.descendant(of: find.byType(Picker0<String?>), matching: find.text('Leagues'));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(leagues));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text(short), findsNothing, reason: 'the pointer alone opens nothing');
    await t.tap(leagues);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text(short), findsWidgets, reason: 'pressing Leagues opens every league');
    await t.tap(leagues);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text(short), findsNothing, reason: 'pressing it again folds the row');
    await t.tap(leagues);
    await t.pump(const Duration(milliseconds: 400));

    await t.tap(find.text(short).first, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Hide $league'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(store.hiddenLeagues, [league]);
    expect(find.text(short), findsNothing, reason: 'it leaves the row of leagues');

    await _customize(t);
    expect(find.text('Hide sports'), findsOneWidget, reason: 'leagues are not counted under Hide sports');
    await _closeMenu(t);

    await t.tap(leagues, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Customize leagues'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text(league), findsOneWidget, reason: 'a hidden league is still listed there, to bring back');
    await t.tap(find.byTooltip('Show'));
    await t.pump();
    expect(store.hiddenLeagues, isEmpty);
    await t.tap(find.text('Done'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text(short), findsWidgets, reason: 'back in the row, which stayed open');
  });

  test('hidden sports leave the board and keep their order', () {
    final dir = Directory.systemTemp.createTempSync('vsporthide2');
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    addTearDown(s.dispose);
    s.setSportHidden('Golf', true);
    s.setSportHidden('Field hockey', true);
    s.setSportHidden('Golf', true);
    expect(s.hiddenSports, ['Field hockey', 'Golf']);
    s.setSportHidden('Field hockey', false);
    expect(s.hiddenSports, ['Golf']);
    final b = Board([{'sport': 'Golf'}, {'sport': 'Soccer'}], const [], const [], const []);
    expect(b.without({'Golf'}).all.map((g) => g['sport']), ['Soccer']);
    final l = Board([{'sport': 'Soccer', 'league': 'Liga MX'}, {'sport': 'Soccer', 'league': 'La Liga'}], const [], const [], const []);
    expect(l.without({}, {'Liga MX'}).all.map((g) => g['league']), ['La Liga']);
    s.setLeagueHidden('Liga MX', true);
    expect(s.hiddenLeagues, ['Liga MX']);
  });
}
