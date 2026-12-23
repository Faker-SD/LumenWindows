import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/ui/place_icon.dart';

// Sports' menu icon is every sport's balls, the rest their own icon (the owner, 2026-12-22).
void main() {
  testWidgets('Sports draws three balls in the menu key, another place its icon', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Row(children: [
        Container(width: 40, height: 34, child: placeIcon(Icons.sports_soccer_rounded, size: 23, color: Colors.white)),
        Container(width: 40, height: 34, child: placeIcon(Icons.home_rounded, size: 23, color: Colors.white)),
      ]),
    ));
    expect(find.byType(SportsBalls), findsOneWidget);
    expect(find.byIcon(Icons.sports_basketball_rounded), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
