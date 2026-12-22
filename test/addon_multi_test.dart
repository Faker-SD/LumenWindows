import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/screens/addon_multi.dart';
import 'package:vesper/screens/addon_multi_keys.dart';

void main() {
  testWidgets('Multi from Sports opens with two places to add a game, each filling its half', (t) async {
    t.view.physicalSize = const Size(1600, 900);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(const MaterialApp(home: AddonMultiScreen()));
    expect(find.text('Add a game'), findsNWidgets(2));
    final place = find.ancestor(of: find.text('Add a game').first, matching: find.byType(Container)).last;
    expect(t.getSize(place).height, greaterThan(400), reason: 'a place fills its half, not a thin line');
    // only the + in the middle answers a click, not the whole place (the owner, 2026-12-21)
    final key = find.ancestor(of: find.text('Add a game').first, matching: find.byType(GestureDetector)).first;
    expect(t.getSize(key).height, lessThan(150));
  });

  test('Multi is offered for games and channels, not films or series', () {
    expect(liveKind('tv'), isTrue);
    expect(liveKind('events'), isTrue);
    expect(liveKind('movie'), isFalse);
    expect(liveKind('series'), isFalse);
  });

  testWidgets('a source\'s Multi key says Multi and answers a click', (t) async {
    var hit = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: MultiChip(onTap: () => hit++)))));
    await t.tap(find.text('Multi'));
    expect(hit, 1);
  });
}
