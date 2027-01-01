import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/calendar.dart';
import 'package:vesper/core/brain/shelf.dart';

// The Library's lists: which one a title is on, by itself and by hand.

AirEp ep(int s, int e, String d) => AirEp('x:$s:$e', s, e, '', '', d);
ShelfMark mark(String l, int at) => ShelfMark(l, at, 'series', 'X', '');

void main() {
  final today = DateTime(2027, 1, 14);

  test('sorted by itself: saved, begun, finished', () {
    expect(shelfOf(at: 0, saved: true, started: false, done: false), Shelf.plan);
    expect(shelfOf(at: 5, saved: true, started: true, done: false), Shelf.watching);
    expect(shelfOf(at: 5, saved: true, started: true, done: true), Shelf.completed);
    expect(shelfOf(at: 0, saved: false, started: false, done: false), null);
  });

  test('by hand it stays, till it is watched again', () {
    expect(shelfOf(mark: mark('hold', 10), at: 5, saved: true, started: true, done: false), Shelf.hold);
    expect(shelfOf(mark: mark('dropped', 10), at: 11, saved: true, started: true, done: false), Shelf.watching);
    expect(shelfOf(mark: mark('', 10), at: 5, saved: true, started: false, done: false), Shelf.plan);
    expect(shelfOf(mark: mark('off', 10), at: 5, saved: false, started: true, done: true), null);
    expect(shelfOf(mark: mark('a list of later', 10), at: 5, saved: true, started: false, done: false), Shelf.plan);
  });

  test('a series is finished at its last episode out, with none to come', () {
    final over = [ep(0, 9, '2026-12-01'), ep(1, 1, '2001-01-01'), ep(1, 2, '2001-01-08')];
    expect(lastOut(over, today)!.id, 'x:1:2');
    expect(seenToTheEnd(over, today, (id) => id == 'x:1:2'), true);
    expect(seenToTheEnd(over, today, (id) => id == 'x:1:1'), false);
    expect(seenToTheEnd([...over, ep(2, 1, '2027-03-01')], today, (id) => id == 'x:1:2'), false, reason: 'a new season has its date');
    expect(seenToTheEnd([ep(1, 1, '2027-03-01')], today, (_) => true), false);
    expect(seenToTheEnd([], today, (_) => true), false);
  });

  test('two devices: the later word wins, and it survives the trip', () {
    final a = {'x': mark('hold', 10), 'y': mark('plan', 3)}, b = {'x': mark('dropped', 12), 'z': mark('completed', 1)};
    final j = joinMarks(a, b);
    expect(j['x']!.list, 'dropped');
    expect(j.keys.toSet(), {'x', 'y', 'z'});
    expect(sameMarks(ShelfMark.read(ShelfMark.write(j)), j), true);
    expect(sameMarks(j, b), false);
    expect(joinMarks(a, b, most: 2).keys.toSet(), {'x', 'y'});
    expect(ShelfMark.read({'x': 'broken', 'y': [1]}), isEmpty);
  });
}
