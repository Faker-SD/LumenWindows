import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/data/stream_badges.dart';

void main() {
  test('Nuvio badge sets read with their pictures, in place of Vesper\'s own', () {
    final j = '''{"filters": [
      {"id": "r-4k", "groupId": "gr", "name": "4K", "pattern": "(?i)^(?=.*(?:2160[pi]?|4k|uhd))(?!.*(?:1080[pi]?|720[pi]?))", "imageURL": "https://x.test/4k.png", "tagColor": "#00000000", "textColor": "#FFFFFF", "borderColor": "#FF858283", "isEnabled": true},
      {"id": "off", "name": "Off", "pattern": "x", "isEnabled": false},
      {"id": "bad", "name": "Bad", "pattern": "(?<=x"}
    ], "groups": []}''';
    final got = readBadgeRules(j);
    expect(got.builtIn, isFalse);
    expect(got.rules.map((r) => r.label), ['4K']);
    final r = got.rules.single;
    expect(r.image, 'https://x.test/4k.png');
    expect(r.color, isNull, reason: 'a see-through fill is no fill');
    expect(r.pattern.hasMatch('Movie.2160p.WEB'), isTrue);
    expect(r.pattern.hasMatch('Movie 4K 1080p'), isFalse);
  });

  test('real sets from Badger read whole', () {
    for (final f in ['nard', 'elite', 'minw', 'bf']) {
      final file = File('/tmp/ext/bj/$f.json');
      if (!file.existsSync()) continue;
      final got = readBadgeRules(file.readAsStringSync());
      expect(got.rules.length, greaterThan(20), reason: f);
    }
  });
}
