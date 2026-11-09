import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/screens/popout.dart';

void main() {
  const window = Size(1500, 900);
  const box = Size(380, 214);

  test('the pop-out can sit anywhere on screen', () {
    expect(keepOnScreen(const Offset(600, 300), window, box), const Offset(600, 300));
  });

  test('it cannot be dragged off any edge', () {
    expect(keepOnScreen(const Offset(-200, -50), window, box), const Offset(10, 10));
    expect(keepOnScreen(const Offset(5000, 5000), window, box), const Offset(1110, 676));
  });

  test('a window smaller than the box still keeps it reachable', () {
    expect(keepOnScreen(const Offset(50, 50), const Size(300, 150), box), const Offset(10, 10));
  });
}
