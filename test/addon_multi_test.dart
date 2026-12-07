import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/screens/addon_multi.dart';

void main() {
  testWidgets('Multi from Sports opens with two places to add a game, each filling its half', (t) async {
    t.view.physicalSize = const Size(1600, 900);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(const MaterialApp(home: AddonMultiScreen()));
    expect(find.text('Add a game'), findsNWidgets(2));
    final place = find.ancestor(of: find.text('Add a game').first, matching: find.byType(GestureDetector)).first;
    expect(t.getSize(place).height, greaterThan(400), reason: 'a place fills its half, not a thin line');
  });
}
