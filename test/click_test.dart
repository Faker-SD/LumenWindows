import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/ui/look.dart';

Future<void> _show(WidgetTester t, Widget w) => t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: w))));

void main() {
  testWidgets('a choice answers a mouse on the press, once', (t) async {
    var n = 0;
    await _show(t, Tag('Soccer', onTap: () => n++));
    final g = await t.startGesture(t.getCenter(find.text('Soccer')), kind: PointerDeviceKind.mouse);
    expect(n, 1, reason: 'before the button comes up');
    await g.up();
    await t.pump();
    expect(n, 1, reason: 'the release does not act again');
  });

  testWidgets('a button waits for the release, so a press can slide away', (t) async {
    var n = 0;
    await _show(t, Action0('Delete', onTap: () => n++));
    final g = await t.startGesture(t.getCenter(find.text('Delete')), kind: PointerDeviceKind.mouse);
    expect(n, 0);
    await g.up();
    await t.pump();
    expect(n, 1);
  });

  testWidgets('touch still acts on the tap, so a list can scroll', (t) async {
    var n = 0;
    await _show(t, Tag('Soccer', onTap: () => n++));
    final g = await t.startGesture(t.getCenter(find.text('Soccer')));
    expect(n, 0);
    await g.up();
    await t.pump();
    expect(n, 1);
  });

  testWidgets('having a double click never holds a single click back', (t) async {
    var one = 0;
    var two = 0;
    await _show(t, Card0(onTap: () => one++, onDoubleTap: () => two++, child: const Text('Cell')));
    await t.tap(find.text('Cell'));
    expect(one, 1, reason: 'no wait for a second click');
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.text('Cell'));
    expect((one, two), (1, 1));
  });

  testWidgets('a right click does not press', (t) async {
    var n = 0;
    await _show(t, Tag('Soccer', onTap: () => n++));
    final g = await t.startGesture(t.getCenter(find.text('Soccer')), kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await g.up();
    await t.pump();
    expect(n, 0);
  });
}
