import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/later_data.dart';
import 'package:vesper/core/data/look_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';

// The owner, 2027-01-01: Movies black and frozen while his channels were being filed.
void main() {
  late Directory dir;
  late Store s;
  late dynamic other;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('later');
    s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    other = openDb(p.join(dir.path, 'v.db'), profile: false);
  });

  String? landed(String name) => (other.select('SELECT value FROM pref WHERE name = ?', [name]) as Iterable).firstOrNull?['value'] as String?;

  test('a write while an import holds the database never waits, reads back at once, and lands after', () async {
    other.execute('BEGIN IMMEDIATE');
    final t = Stopwatch()..start();
    s.noteScreen('/watch');
    s.setPref('ui.test', 'a');
    s.setPref('ui.test', 'b');
    s.later.put((db) => db.execute("INSERT INTO tmdb_imdb (kind, tmdb_id, imdb_id, checked_at) VALUES ('movie', 1, 'tt1', 1)"));
    var told = false;
    s.later.put((_) {}, after: () => told = true);
    expect(t.elapsedMilliseconds, lessThan(1000), reason: 'it used to wait 8 seconds for each');
    expect(s.pref('ui.test'), 'b');
    expect(s.pref(lastScreenPref), '/watch');
    expect(s.later.waiting, 4);
    expect(s.later.busy, true);
    expect(told, false);
    other.execute('COMMIT');
    await Future<void>.delayed(LaterWrites.every * 2);
    expect(s.later.waiting, 0);
    expect(told, true);
    expect(landed('ui.test'), 'b');
    expect(landed(lastScreenPref), '/watch');
    expect((other.select('SELECT 1 FROM tmdb_imdb') as Iterable).length, 1);
    s.dispose();
    other.close();
  });

  test('closing with something waiting writes it if it can, and never hangs', () {
    other.execute('BEGIN IMMEDIATE');
    s.setPref('ui.test', 'a');
    final t = Stopwatch()..start();
    s.dispose();
    expect(t.elapsed, lessThan(const Duration(seconds: 4)));
    other.execute('ROLLBACK');
    other.close();
  });

  test('a setting taken away while it waited stays away', () async {
    other.execute('BEGIN IMMEDIATE');
    s.setPref('ui.test', 'a');
    s.later.dropPref('ui.test');
    other.execute('COMMIT');
    await Future<void>.delayed(LaterWrites.every * 2);
    expect(s.pref('ui.test'), null);
    s.dispose();
    other.close();
  });

  test('Library, Calendar and Sagas start off the left menu; one put there is kept', () {
    expect(s.railMine, isEmpty);
    s.setRailMine('/watch/calendar', true);
    expect(s.railMine, {'/watch/calendar'});
    s.setRailMine('/watch/calendar', false);
    expect(s.railMine, isEmpty);
    s.dispose();
    other.close();
  });
}
