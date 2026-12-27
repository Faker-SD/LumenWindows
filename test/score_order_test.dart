import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/score_order.dart';
import 'package:vesper/core/brain/teams.dart';

void main() {
  League l(String n) => leagueList.firstWhere((x) => x.name == n);

  test('a game on is asked first, then a game that day, then his order', () {
    final names = [for (final x in leagueList.take(4)) x.name];
    final got = scoreOrder([for (final n in names) l(n)], live: {names[3]}, playing: {names[2]}, mine: [names[1], names[0], names[3], names[2]]);
    expect([for (final x in got) x.name], [names[3], names[2], names[1], names[0]]);
  });

  test('asked in order, shown early and not for every one; a slow one holds no other', () async {
    final asked = <int>[], shownAt = <int>[];
    var done = 0;
    await askInOrder<int>(
      [for (var i = 0; i < 20; i++) i],
      (i) async {
        asked.add(i);
        // the first is the slowest by far
        await Future<void>.delayed(Duration(milliseconds: i == 0 ? 200 : 5));
        done++;
      },
      atOnce: 4,
      stop: () => false,
      soon: 2,
      shown: () => shownAt.add(done),
    );
    expect(asked, [for (var i = 0; i < 20; i++) i]);
    expect(done, 20);
    expect(shownAt, hasLength(1));
    expect(shownAt.single, lessThan(6), reason: 'long before the slow one');
  });

  test('stops when the app closes', () async {
    var asked = 0;
    await askInOrder<int>([1, 2, 3], (_) async => asked++, atOnce: 1, stop: () => asked >= 1);
    expect(asked, 1);
  });
}
