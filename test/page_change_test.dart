import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vesper/main.dart';
import 'package:vesper/ui/art.dart';
import 'package:vesper/ui/look.dart';

void main() {
  Future<GoRouter> boot(WidgetTester t) async {
    final router = GoRouter(
      initialLocation: '/movies',
      routes: [
        ShellRoute(
          builder: (_, s, child) => Material(child: child),
          routes: [
            GoRoute(path: '/movies', pageBuilder: (_, s) => shellPage(s, const Text('MOVIES'))),
            GoRoute(path: '/series', pageBuilder: (_, s) => shellPage(s, const Text('SERIES'))),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(MaterialApp.router(routerConfig: router));
    await t.pumpAndSettle();
    return router;
  }

  bool shown(String text) => find.text(text, skipOffstage: false).evaluate().isNotEmpty;

  testWidgets('the old page is gone in the frame the new one arrives', (t) async {
    final router = await boot(t);
    router.go('/series');
    await t.pump();
    await t.pump();
    expect(shown('SERIES'), isTrue);
    expect(shown('MOVIES'), isFalse, reason: 'pages are see-through, so it would show through');
  });

  testWidgets('a page pushed on top leaves nothing showing below it', (t) async {
    final router = await boot(t);
    router.push('/series');
    await t.pump();
    await t.pump();
    expect(find.text('SERIES'), findsOneWidget);
    expect(find.text('MOVIES'), findsNothing);
  });

  testWidgets('a new page shows from its first frame, then firms up', (t) async {
    await t.pumpWidget(const MaterialApp(home: PageEnter(child: Text('NEW'))));
    double seen() => t.widget<Opacity>(find.byType(Opacity)).opacity;
    expect(seen(), greaterThan(0.4));
    await t.pump(const Duration(milliseconds: 10));
    await t.pump(pageIn);
    expect(seen(), 1);
  });

  testWidgets('content changing in place drops the old at once', (t) async {
    Widget show(String text) => MaterialApp(home: PageEnter(key: ValueKey(text), child: Text(text)));
    await t.pumpWidget(show('Soccer'));
    await t.pumpWidget(show('Tennis'));
    expect(find.text('Soccer', skipOffstage: false), findsNothing);
    expect(find.text('Tennis'), findsOneWidget);
  });

  group('sideways rows', () {
    Future<void> row(WidgetTester t, double width) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              height: 40,
              child: Strip0(child: Row(children: [for (var i = 0; i < 30; i++) SizedBox(width: 90, child: Text('League $i'))])),
            ),
          ),
        ),
      ));
      await t.pump();
      await t.pump();
    }

    double offset(WidgetTester t) => t.state<ScrollableState>(find.byType(Scrollable)).position.pixels;
    double arrow(WidgetTester t, String tip) => t.widget<AnimatedOpacity>(find.ancestor(of: find.byTooltip(tip), matching: find.byType(AnimatedOpacity))).opacity;

    testWidgets('the arrow appears only where there is more, and moves the row', (t) async {
      await row(t, 400);
      expect(arrow(t, 'More'), 1);
      expect(arrow(t, 'Back'), 0);
      await t.tap(find.byTooltip('More'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(offset(t), greaterThan(200));
      await t.pump();
      expect(arrow(t, 'Back'), 1);
    });

    testWidgets('a mouse can drag it', (t) async {
      await row(t, 400);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.down(t.getCenter(find.byType(Strip0)));
      await mouse.moveBy(const Offset(-200, 0));
      await t.pump();
      await mouse.up();
      await t.pump();
      expect(offset(t), greaterThan(100));
      await mouse.removePointer();
    });

    testWidgets('no arrows when everything fits, and they return when the window shrinks', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(3000, 600);
      addTearDown(t.view.reset);
      await row(t, 3000);
      expect(arrow(t, 'More'), 0);
      await row(t, 400);
      expect(arrow(t, 'More'), 1);
    });
  });
}
