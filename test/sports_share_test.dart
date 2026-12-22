import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/teams.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/data/sports_layout_data.dart';
import 'package:vesper/core/data/sports_share_data.dart';
import 'package:vesper/core/store.dart';

// A sport or competition taken off on the phone is off here, and the other way (the owner, 2026-12-22).

void main() {
  late Directory dir;
  late Store s;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('share');
    s = Store(p.join(dir.path, 'v.db'), dir.path, p.join(dir.path, 'rec'));
  });
  tearDown(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('the phone\'s names come in as this PC\'s, and a sport with every competition off is off', () {
    final hockey = [for (final l in leagueList) if (l.sport == 'Hockey') l.name];
    s.takeHidden(['LaLiga', ...hockey]);
    expect(s.hiddenLeagues, ['La Liga']);
    expect(s.hiddenSports, ['Hockey']);
    expect(s.sharedHidden, containsAll(['LaLiga', ...hockey]));
  });

  test('the order goes out by the phone\'s names, sport by sport', () {
    s.setSportTabOrder(['Soccer']);
    expect(s.sharedOrder.first, isNot('NBA'));
    expect(s.sharedOrder, contains('LaLiga'));
  });
}
