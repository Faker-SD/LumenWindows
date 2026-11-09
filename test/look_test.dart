import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/ui/look.dart';

void main() {
  test('an accent is a preset, any hex color, or the default', () {
    expect(accentFrom('Green'), Color(accents['Green']!));
    expect(accentFrom('#123ABC').toARGB32() & 0xFFFFFF, 0x123ABC + 0);
    expect(accentFrom('Dusk'), Color(accents[defaultAccent]!), reason: 'a name from an older build');
    expect(accentFrom(null), Color(accents[defaultAccent]!));
    expect(accentFrom('#zzzzzz'), Color(accents[defaultAccent]!));
  });

  test('a color too dark to read on black is lifted', () {
    expect(HSVColor.fromColor(accentFrom('#100008')).value, closeTo(minAccentValue, 0.01));
  });

  test('typed colors work with or without the hash', () {
    expect(parseHex('0a84ff'), parseHex('#0A84FF'));
    expect(parseHex('#12'), isNull);
    expect(hexOf(const Color(0xFF0A84FF)), '#0A84FF');
  });
}
