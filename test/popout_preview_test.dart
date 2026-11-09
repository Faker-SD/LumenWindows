import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/screens/popout.dart';

void main() {
  testWidgets('a preview beside the pop-out is one press away, and says what it costs', (t) async {
    var chose = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PreviewBesidePopOut(onChoose: () => chose++))));
    expect(find.text('Your pop-out is playing'), findsOneWidget);
    expect(find.textContaining('second connection'), findsOneWidget);
    await t.tap(find.text('Preview here too'));
    expect(chose, 1);
  });

  test('with nothing popped out, previews are never held back', () {
    expect(popOut.active, isFalse);
    expect(popOut.busy, isFalse);
  });

  test('choosing previews lets them run, and lasts until the next pop-out', () {
    popOut.allowPreviews();
    expect(popOut.previewsToo, isTrue);
    expect(popOut.busy, isFalse);
    popOut.previewsToo = false;
  });
}
