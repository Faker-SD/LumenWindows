import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/sync/lumen_src.dart';

void main() {
  test('a source goes to the account by name only and comes back as the same release', () {
    const pick = StreamPick(addonId: 3, addonName: 'Torrentio', firstLine: 'Show S01E05 1080p WEB-QxR', filename: 'Show.S01E05.1080p.mkv', release: 'qxr');
    final src = srcOfPick(pick)!;
    expect(src, 'Torrentio\n\nqxr');
    expect(src.contains('http'), isFalse);
    final back = pickOfSrc(src)!;
    expect(back.addonName, 'Torrentio');
    expect(back.release, 'qxr');
    expect(back.firstLine, isNull);
  });

  test('a binge group and a season pack travel as b: and t:', () {
    expect(srcOfPick(const StreamPick(addonId: 1, addonName: 'A', bingeGroup: 'g1')), 'A\nb:g1\n');
    expect(srcOfPick(const StreamPick(addonId: 1, addonName: 'A', firstLine: 'Show Season 1 Pack', filename: 'e5.mkv')), 'A\nt:Show Season 1 Pack\n');
    expect(pickOfSrc('A\nb:g1\n')!.bingeGroup, 'g1');
    expect(pickOfSrc('A\nt:Show Season 1 Pack\n')!.firstLine, 'Show Season 1 Pack');
    expect(pickOfSrc(''), isNull);
  });

  test('a release group is the word after the last dash, as the phone and the TV read it', () {
    expect(dashRelease('Show S01E06 1080p WEB H265-QxR'), 'qxr');
    expect(dashRelease('Show.S01E06.mkv [Erai-raws]'), 'erai-raws');
    expect(dashRelease('Plain name'), isNull);
  });
}
