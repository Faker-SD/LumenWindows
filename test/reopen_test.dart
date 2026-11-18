import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/screens/settings_device.dart';

// After Sign out clears the device, a new copy of Vesper takes over from the
// one before, which waits on screen until the new window shows (2026-11-17).
void main() {
  test('a reopened copy knows which copy it takes over from', () {
    expect(reopenedFrom(['--reopened=4321']), 4321);
    expect(reopenedFrom(['--record']), isNull);
    expect(reopenedFrom([]), isNull);
    expect(reopenMark(4321).path, endsWith('vesper-reopened-4321'));
  });
}
