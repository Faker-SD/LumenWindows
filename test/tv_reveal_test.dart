import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/ui/tv.dart';

// A row of posters nearly as tall as the space for rows, as on a TV's Movies &
// Shows Home. Moving along it must leave the page still: it bobbed up and down
// with each press (the owner's Google TV, 2026-11-11).
void main() {
  setUp(() => tvMode = true);
  tearDown(() => tvMode = null);

  testWidgets('moving along a tall row keeps the page still', (t) async {
    final page = ScrollController();
    addTearDown(page.dispose);
    final root = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: root,
        builder: (_, c) => TvFrame(navigator: root, child: c!),
        home: Scaffold(
          body: SizedBox(
            height: 300,
            child: ListView(
              controller: page,
              children: [
                const SizedBox(height: 40, child: Text('Trending movies')),
                SizedBox(
                  height: 290,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: 12,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => Focus(autofocus: i == 0, child: Builder(builder: (c) => Container(width: 160, color: Focus.of(c).hasFocus ? Colors.white : Colors.grey))),
                  ),
                ),
                const SizedBox(height: 400),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final seen = <double>[];
    for (var i = 0; i < 5; i++) {
      await simulateKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await simulateKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      seen.add(page.offset);
    }
    expect(seen.toSet().length, 1, reason: 'the page moved: $seen');
  });
}
