import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/screens/watch/watch_shell.dart';

// The sagas have a place of their own in Movies (the owner, 2027-01-01).

void main() {
  test('Sagas is among the places and the tabs', () {
    expect([for (final p in watchPlaces) p.$1], contains('/watch/sagas'));
    expect([for (final p in watchPcTabs) p.$1], contains('/watch/sagas'));
    expect(watchPcTabs.firstWhere((p) => p.$1 == '/watch/sagas').$4, isA<IconData>());
  });
}
