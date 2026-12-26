import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/screens/watch/watch_pc_hero.dart';
import 'package:vesper/ui/smooth_wheel.dart';

void main() {
  Future<SmoothWheel> page(WidgetTester t, {bool still = false}) async {
    final c = SmoothWheel();
    addTearDown(c.dispose);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: ListView(controller: c, children: [for (var i = 0; i < 40; i++) const SizedBox(height: 100)]),
      ),
    ));
    return c;
  }

  Future<void> wheel(WidgetTester t, double dy) => t.sendEventToBinding(PointerScrollEvent(position: const Offset(300, 300), scrollDelta: Offset(0, dy)));

  testWidgets('a turn of the wheel glides, and turns add up', (t) async {
    final c = await page(t);
    await wheel(t, 100);
    await t.pump();
    expect(c.offset, lessThan(100), reason: 'not all at once');
    await t.pump(const Duration(milliseconds: 60));
    expect(c.offset, inExclusiveRange(1, 100));
    await wheel(t, 100);
    await t.pumpAndSettle();
    expect(c.offset, 200);
    // turned back halfway: it goes back, from where it is
    await wheel(t, 300);
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    final at = c.offset;
    await wheel(t, -100);
    await t.pumpAndSettle();
    expect(c.offset, closeTo(at - 100, 0.1));
  });

  testWidgets('it stops at the ends', (t) async {
    final c = await page(t);
    await wheel(t, -100);
    await t.pumpAndSettle();
    expect(c.offset, 0);
    await wheel(t, 99999);
    await t.pumpAndSettle();
    expect(c.offset, c.position.maxScrollExtent);
  });

  testWidgets("a touchpad's small steps, and motion turned down, move at once", (t) async {
    final c = await page(t);
    await wheel(t, 12);
    expect(c.offset, 12);
    final still = await page(t, still: true);
    await wheel(t, 100);
    expect(still.offset, 112);
  });

  test("the banner's picture fills the window, and never stops short of the banner", () {
    expect(watchHeroArtHeight(const Size(1600, 900), 560), 900);
    expect(watchHeroArtHeight(const Size(2560, 1000), 800), 1000);
    expect(watchHeroArtHeight(const Size(900, 1400), 420), 506.25);
    expect(watchHeroArtHeight(const Size(700, 1400), 420), 420);
  });
}
