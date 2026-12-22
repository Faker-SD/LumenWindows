import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/sync/vesper_account.dart';

// The Live TV lists' key from the account's password, the same on the PC, the phone and the TV (2026-12-22).

void main() {
  test('the same key as the phone and the TV make', () {
    expect(listCodeFor('Faker@users.lumentv.app ', 'secret1'), '86498ab32264c3712c55a2872b637bd1ef98f57dffa42df23e32c9a1884f36d9');
  });
}
