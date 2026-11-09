import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/ui/art.dart' show Strip0, StripArrow;
import 'package:vesper/ui/strip_drag.dart';

/// A page that scrolls down, holding one sideways row of 30 cards, 200 wide.
Widget _page(List<int> opened, {double top = 0}) => MaterialApp(
  home: Scaffold(
    body: ListView(
      children: [
        SizedBox(height: top),
        SizedBox(
          height: 120,
          child: Strip0.list(
            wheel: false,
            builder: (c) => ListView.builder(
              controller: c,
              scrollDirection: Axis.horizontal,
              itemExtent: 210,
              itemCount: 30,
              itemBuilder: (_, i) => GestureDetector(
                onTap: () => opened.add(i),
                child: Container(key: ValueKey('card $i'), width: 200, color: Colors.grey, child: Text('Card $i')),
              ),
            ),
          ),
        ),
        const SizedBox(height: 2000),
      ],
    ),
  ),
);

ScrollPosition _row(WidgetTester t) => t.state<ScrollableState>(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right)).position;
ScrollPosition _down(WidgetTester t) => t.state<ScrollableState>(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)).position;

void main() {
  testWidgets('a mouse drags the row, and letting go over a card does not open it', (t) async {
    final opened = <int>[];
    await t.pumpWidget(_page(opened));
    final g = await t.startGesture(t.getCenter(find.text('Card 1')), kind: PointerDeviceKind.mouse);
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(-30, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(_row(t).pixels, closeTo(300, 1), reason: 'the row follows the mouse all the way');
    await g.up();
    await t.pumpAndSettle();
    expect(opened, isEmpty, reason: 'a drag never opens the card under it');
  });

  testWidgets('a plain click opens the card, even when the mouse wobbles a little', (t) async {
    final opened = <int>[];
    await t.pumpWidget(_page(opened));
    await t.tap(find.text('Card 2'), kind: PointerDeviceKind.mouse);
    await t.pump();
    final g = await t.startGesture(t.getCenter(find.text('Card 3')), kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(-4, 1));
    await g.up();
    await t.pump();
    expect(opened, [2, 3]);
    expect(_row(t).pixels, 0, reason: 'a wobble under ${mouseDragSlop}px does not move the row');
  });

  testWidgets('a quick drag glides on after the mouse lets go, and a press stops it', (t) async {
    await t.pumpWidget(_page([]));
    final fling = await t.startGesture(t.getCenter(find.text('Card 1')), kind: PointerDeviceKind.mouse);
    var ms = 0;
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 10));
      await fling.moveBy(const Offset(-60, 0), timeStamp: Duration(milliseconds: ms += 10));
    }
    await fling.up(timeStamp: Duration(milliseconds: ms));
    final letGo = _row(t).pixels;
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(_row(t).pixels, greaterThan(letGo + 20), reason: 'it keeps going');
    final g = await t.startGesture(const Offset(400, 60), kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 16));
    final held = _row(t).pixels;
    await t.pump(const Duration(milliseconds: 200));
    expect(_row(t).pixels, held, reason: 'pressing the gliding row holds it');
    await g.up();
  });

  testWidgets('a finger drags the row too', (t) async {
    final opened = <int>[];
    await t.pumpWidget(_page(opened));
    await t.drag(find.text('Card 1'), const Offset(-250, 0), kind: PointerDeviceKind.touch);
    await t.pumpAndSettle();
    expect(_row(t).pixels, greaterThan(150));
    expect(opened, isEmpty);
  });

  testWidgets('the wheel still scrolls the page, not the row', (t) async {
    await t.pumpWidget(_page([]));
    t.binding.handlePointerEvent(const PointerScrollEvent(position: Offset(300, 60), scrollDelta: Offset(0, 50)));
    await t.pump();
    expect(_down(t).pixels, 50);
    expect(_row(t).pixels, 0);
  });

  testWidgets('a right-click drag does not move the row', (t) async {
    await t.pumpWidget(_page([]));
    final g = await t.startGesture(t.getCenter(find.text('Card 1')), kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await g.moveBy(const Offset(-200, 0));
    await t.pump();
    await g.up();
    await t.pump();
    expect(_row(t).pixels, 0);
  });

  testWidgets("over a row of pictures the arrows sit on the pictures' middle, big and inside the row", (t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: 300,
              // Pictures 200 tall from the top, then words under them.
              child: Strip0.list(
                wheel: false,
                arrowsAt: 100,
                builder: (c) => ListView.builder(controller: c, scrollDirection: Axis.horizontal, itemExtent: 370, itemCount: 10, itemBuilder: (_, i) => Text('Card $i')),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    final more = find.byWidgetPredicate((w) => w is StripArrow && w.tip == 'More');
    final r = t.getRect(more);
    expect(r.size, const Size(48, 48));
    expect(r.center.dy, 100, reason: "the pictures' middle, not the row's");
    expect(r.right, 1200 - StripArrow.inset, reason: 'inside the row, not cut off at its edge');
    expect(find.byWidgetPredicate((w) => w is Icon && w.size == 28 && w.icon == Icons.chevron_right_rounded), findsOneWidget);

    await t.tap(more);
    await t.pumpAndSettle();
    expect(_row(t).pixels, greaterThan(0));
    final back = t.getRect(find.byWidgetPredicate((w) => w is StripArrow && w.tip == 'Back'));
    expect(back.left, StripArrow.inset);
    expect(back.center.dy, 100);
  });
}
