import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/sports_header.dart';
import 'package:vesper/ui/look.dart';

import 'quiet_store.dart';

void main() {
  late Store store;
  late Directory dir;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vsh');
    store = quietStore(p.join(dir.path, 'v.db'), dir.path);
  });
  tearDown(() {
    store.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<List<String>> pump(WidgetTester t, double width, {int hidden = 0}) async {
    t.view.physicalSize = Size(width, 400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final ran = <String>[];
    await t.pumpWidget(
      StoreScope(store: store, child: MaterialApp(
        theme: buildTheme(Color(accents[defaultAccent]!)),
        home: Scaffold(
          body: SportsHeader(
            find: TextEditingController(),
            onSearch: (_) {},
            hideScores: false,
            onHideScores: () => ran.add('hide scores'),
            picking: false,
            onPicking: () => ran.add('pick'),
            hidden: hidden,
            onFavorites: () => ran.add('favorites'),
            onHideSports: () => ran.add('hide sports'),
            onArrange: () => ran.add('arrange'),
          ),
        ),
      )),
    );
    await t.pump();
    return ran;
  }

  testWidgets('a wide window names Pick for Multi and Customize, and Customize holds the rest', (t) async {
    final ran = await pump(t, 1920, hidden: 2);
    expect(t.takeException(), isNull);
    expect(find.text('Pick for Multi'), findsOneWidget);
    expect(find.text('Favorites'), findsNothing, reason: 'it moved into Customize');
    await t.tap(find.text('Customize'));
    await t.pumpAndSettle();
    expect(find.text('Favorite teams'), findsOneWidget);
    expect(find.text('Hide sports  2'), findsOneWidget);
    await t.tap(find.text('Arrange sections'));
    await t.pumpAndSettle();
    expect(ran, ['arrange']);
  });

  testWidgets('the search stays wide and nothing overflows at any width', (t) async {
    for (final w in [2560.0, 1920.0, 1366.0, 1100.0, 1024.0, 900.0, 760.0, 700.0, 480.0, 375.0]) {
      await pump(t, w);
      expect(t.takeException(), isNull, reason: '$w wide');
      final field = find.byType(TextField);
      if (w >= 900) expect(t.getSize(field).width, greaterThan(180), reason: 'search keeps room at $w');
    }
  });

  testWidgets('a narrow window opens search over the title and keeps the rest in More', (t) async {
    final ran = await pump(t, 600);
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.byTooltip('Find a game or team'));
    await t.pump();
    expect(find.byType(TextField), findsOneWidget);
    await t.tap(find.byTooltip('Close search'));
    await t.pump();
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Pick for Multi'));
    await t.pumpAndSettle();
    expect(ran, ['pick']);
  });
}
