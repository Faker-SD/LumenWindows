import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/ui/logo.dart';
import 'package:vesper/ui/look.dart';

void main() {
  test('the logo is gold on every dark look, and bronze with dark words on a light one', () {
    for (final tone in tones.values) {
      expect(logoColors(tone), (logoGold, logoGold), reason: tone.name);
    }
    const paper = Tone('Paper', Color(0xFFF4F1EA), Color(0xFFFFFFFF), Color(0xFFF0EDE6), Color(0xCCFFFFFF));
    expect(logoColors(paper), (logoBronze, logoInk));
  });

  testWidgets('the logo takes the look it is shown in', (t) async {
    const paper = Tone('Paper', Color(0xFFF4F1EA), Color(0xFFFFFFFF), Color(0xFFF0EDE6), Color(0xCCFFFFFF));
    for (final (tone, ink) in [(tones['harbor']!, logoGold), (paper, logoInk)]) {
      await t.pumpWidget(MaterialApp(theme: buildTheme(accentFrom(null), tone: tone), home: const Scaffold(body: VesperLogo())));
      // A new theme fades in, so the look changes once that settles.
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.text('VESPER')).style!.color, ink, reason: tone.name);
    }
    await t.pumpWidget(MaterialApp(theme: buildTheme(accentFrom(null)), home: const Scaffold(body: VesperLogo(words: false))));
    expect(find.text('VESPER'), findsNothing);
    expect(find.bySemanticsLabel('Vesper'), findsOneWidget);
  });
}
