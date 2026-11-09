import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/data/home_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/title_data.dart';
import 'package:vesper/core/data/version_data.dart';
import 'package:vesper/core/library.dart';
import 'package:vesper/core/sources/titles.dart';
import 'package:vesper/core/store.dart';

const _movies = 186000;
const _titles = 80000;
const _groups = 400;

// What providers put around a name. Every thirteenth copy has no year at all.
const _marks = ['EN - %', '% 4K', 'NF - % FHD', '|FR| %', '% [HDR]', 'AMZ - %', '% 720p'];

String _name(int i, int title) {
  final year = i % 13 == 0 ? '' : ' (${1950 + title % 75})';
  return _marks[i % _marks.length].replaceFirst('%', 'Long Film Title $title$year');
}

void _fill(Store s, {required bool sameDay}) {
  s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'T', 'm3u')");
  s.db.execute('BEGIN');
  for (var g = 0; g < _groups; g++) {
    s.db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (?, 1, 'movie', ?)", [1000 + g, 'Group $g']);
  }
  final add = s.db.prepare('INSERT INTO item (id, source_id, kind, category_id, name, title, quality, hdr, lang, year, rating, added_at, seen_at, title_key) VALUES (?, 1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)');
  for (var i = 0; i < _movies; i++) {
    final title = i % _titles;
    final name = _name(i, title);
    final t = readTitle(name);
    // Every category gets about 900 rows, and group 0 takes a sixth of the catalog.
    final group = i % 6 == 0 ? 0 : 1 + i % (_groups - 1);
    add.execute(['m$i', 'movie', 1000 + group, name, t.label, t.quality, t.hdr ? 1 : 0, t.lang, t.year, i % 90 == 0 ? 0 : (i % 100) / 10, sameDay ? 1700000000 : 1700000000 + i, t.key]);
  }
  add.close();
  s.db.execute('COMMIT');
  s.db.execute("INSERT INTO find (kind, ref, text) SELECT kind, id, title || ' ' || name FROM item");
}

int _ms(void Function() f) {
  final w = Stopwatch()..start();
  f();
  return w.elapsedMilliseconds;
}

Map<String, int> _timings(Store s) => {
  for (final sort in mediaSorts.keys) 'first page, $sort': _ms(() => s.mediaPage('movie', sort: sort, limit: 400)),
  'page 50': _ms(() => s.mediaPage('movie', limit: 400, offset: 20000)),
  'small category': _ms(() => s.mediaPage('movie', category: 1005, limit: 400)),
  'small category by rating': _ms(() => s.mediaPage('movie', category: 1005, sort: 'rating', limit: 400)),
  'big category': _ms(() => s.mediaPage('movie', category: 1000, limit: 400)),
  'big category by title': _ms(() => s.mediaPage('movie', category: 1000, sort: 'title', limit: 400)),
  'total': _ms(() => s.mediaTotal('movie')),
  'category total': _ms(() => s.mediaTotal('movie', category: 1000)),
  'sidebar counts': _ms(() => s.categories('movie')),
  'search': _ms(() => s.searchKind('long film', 'movie', limit: 60)),
  'home row': _ms(() => s.recentMedia('movie')),
  'versions': _ms(() => s.versions('m7')),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final was = Directory.current;
  late Directory dir;

  // ":memory:" keeps the catalog in memory. The profile file lands in this folder.
  setUp(() {
    dir = Directory.systemTemp.createTempSync('vspeed');
    Directory.current = dir;
  });

  tearDown(() {
    Directory.current = was;
    dir.deleteSync(recursive: true);
  });

  for (final sameDay in [false, true]) {
    test('Movies stays quick at 186,000 movies${sameDay ? ', all added at once' : ''}', () async {
      final s = Store(':memory:', dir.path, dir.path);
      await s.refreshScores(days: 8);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      addTearDown(s.dispose);
      _fill(s, sameDay: sameDay);
      final settle = _ms(() => settleTitles(s.db));
      final plain = _timings(s);
      s.db.execute("UPDATE category SET adult = 1 WHERE id = 1003");
      s.setPin('1234');
      s.switchProfile(s.createProfile('Bea', kids: true)!);
      final kids = _timings(s);
      // ignore: avoid_print
      print({'settle': settle, ...plain});
      // ignore: avoid_print
      print({'kids': true, ...kids});
      for (final (who, times) in [('plain', plain), ('kids', kids)]) {
        for (final e in times.entries) {
          final page = e.key.startsWith('first') || e.key.contains('category') && !e.key.contains('total');
          expect(e.value, lessThan(page ? 150 : 1000), reason: '$who: ${e.key}');
        }
      }
      expect(s.mediaPage('movie', limit: 400), hasLength(400));
      expect(s.mediaTotal('movie'), lessThanOrEqualTo(_titles * 2));
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
