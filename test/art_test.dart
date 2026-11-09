import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/ui/art.dart';

void main() {
  const logo = 'https://a.espncdn.com/i/teamlogos/nba/500/scoreboard/gs.png';

  test('a logo that failed rests, then gets another go', () {
    const url = 'https://img.fixture.test/a.png';
    final at = DateTime(2026, 11, 1, 12);
    expect(artUrl(url, now: at), url);
    artFailed(url, now: at);
    expect(artUrl(url, now: at.add(const Duration(seconds: 10))), isNull, reason: 'not on every rebuild');
    expect(artUrl(url, now: at.add(const Duration(minutes: 2))), url, reason: 'one bad moment does not cost it for the session');
  });

  test('anything that is not a web address is left out', () {
    expect(artUrl(null), isNull);
    expect(artUrl('  '), isNull);
    expect(artUrl('file:///c/a.png'), isNull);
  });

  test('a score feed logo is asked for at the size it shows', () {
    expect(sizedLogo(logo, 160), 'https://a.espncdn.com/combiner/i?img=/i/teamlogos/nba/500/scoreboard/gs.png&h=160&w=160');
  });

  test('other addresses are left alone', () {
    expect(sizedLogo('https://img.fixture.test/a.png', 160), 'https://img.fixture.test/a.png');
    expect(sizedLogo(null, 160), isNull);
    final sized = sizedLogo(logo, 160)!;
    expect(sizedLogo(sized, 160), sized, reason: 'never sized twice');
  });
}
