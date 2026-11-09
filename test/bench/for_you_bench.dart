import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/for_you_data.dart';
import 'package:vesper/core/store.dart';

// How long reading and making For You take on a big account. Run by name:
// flutter test test/bench/for_you_bench.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('35,000 channels', () async {
    final dir = Directory.systemTemp.createTempSync('vfyb');
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'one', 'm3u')");
    const kinds = ['US: ESPN', 'US: NBC Bay Area', 'KGO HD', 'CBS 13', 'UK: Sky Sports', 'Movie Channel', 'ABC 7 Los Angeles', 'NBC Sacramento', 'FOX News', 'History'];
    s.db.execute('BEGIN');
    for (var i = 0; i < 35000; i++) {
      final name = '${kinds[i % kinds.length]} ${i ~/ kinds.length % 5 == 0 ? 'HD' : 'SD'}';
      s.db.execute("INSERT INTO item (id, source_id, kind, number, name, title, feed, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, 0)", ['c$i', i, name, name, 'f$i']);
    }
    s.db.execute('COMMIT');
    final w = Stopwatch()..start();
    markStations(s.db);
    final marked = w.elapsedMilliseconds;
    w.reset();
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    final made = w.elapsedMilliseconds;
    // ignore: avoid_print
    print('marking ${marked}ms, making ${made}ms, rows ${s.channelTotal(const ChannelView(myGroup: forYouGroup))}');
    expect(made, lessThan(1500));
    s.dispose();
    dir.deleteSync(recursive: true);
  });
}
