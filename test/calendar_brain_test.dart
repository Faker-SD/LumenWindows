import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/calendar.dart';

AirEp ep(int s, int e, String at) => AirEp('x:$s:$e', s, e, 'Part $e', '', at);
AirShow show(String name, List<AirEp> eps, {String type = 'series'}) => AirShow(name, type, name, 'p', 'b', eps, 0);

void main() {
  test('a date alone stays that date; one with its hour is this place\'s day', () {
    expect(airDay('2027-01-16T00:00:00.000Z'), DateTime(2027, 1, 16));
    expect(airDay('2027-01-16'), DateTime(2027, 1, 16));
    final l = DateTime.utc(2027, 1, 16, 2).toLocal();
    expect(airDay('2027-01-16T02:00:00.000Z'), DateTime(l.year, l.month, l.day));
    expect(airDay(''), null);
    expect(airDay('soon'), null);
  });

  test('several episodes out together are one title that day; specials are left out', () {
    final m = airings([
      show('B', [ep(2, 3, '2027-01-16'), ep(2, 1, '2027-01-16'), ep(2, 2, '2027-01-16'), ep(0, 9, '2027-01-16')]),
      show('A', [ep(1, 5, '2027-01-16')]),
      show('C', [ep(1, 1, '2027-01-17')]),
      show('F', [ep(0, 0, '2027-01-17')], type: 'movie'),
    ]);
    final d = m[DateTime(2027, 1, 16)]!;
    expect([for (final a in d) a.show.name], ['B', 'A'], reason: 'the new season first');
    expect(d.first.code, 'S2 E1–E3');
    expect(d.first.tag, AirTag.season);
    expect(d.last.code, 'S1 E5');
    expect(d.last.tag, AirTag.none);
    expect([for (final a in m[DateTime(2027, 1, 17)]!) a.tag], [AirTag.premiere, AirTag.film]);
  });

  test('a month is whole weeks', () {
    final jan = monthDays(2027, 1);
    expect(jan.length % 7, 0);
    expect(jan.first, DateTime(2026, 12, 27));
    expect(jan.first.weekday, DateTime.sunday);
    expect(monthDays(2027, 1, firstWeekday: 1).first.weekday, DateTime.monday);
    // the days stay days across the clocks' change
    final march = monthDays(2027, 3);
    for (var i = 1; i < march.length; i++) {
      expect(daysTo(march[i], march[i - 1]), 1);
    }
  });

  test('how far a day is, in words', () {
    final t = DateTime(2027, 1, 1, 23, 50);
    expect(airWhen(DateTime(2027, 1, 1), t), 'Today');
    expect(airWhen(DateTime(2027, 1, 2), t), 'Tomorrow');
    expect(airWhen(DateTime(2026, 12, 31), t), 'Yesterday');
    expect(airWhen(DateTime(2027, 1, 4), t), 'In 3 days');
    expect(airWhen(DateTime(2026, 12, 29), t), '3 days ago');
  });

  test('kept and read back the same; one long over is asked less', () {
    final now = DateTime(2027, 1, 1);
    final s = show('A', [ep(1, 5, '2027-01-16')]);
    final b = AirShow.of(s.toJson());
    expect(b.eps.single.released, '2027-01-16');
    expect(askAgainMs(b, now), 86400000);
    expect(askAgainMs(show('O', [ep(1, 1, '2001-01-16')]), now), 7 * 86400000);
    expect(worthKeeping('2001-01-16', now), false);
    expect(worthKeeping('2028-01-16', now), true);
  });
}
