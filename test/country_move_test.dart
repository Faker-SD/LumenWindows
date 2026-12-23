import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/live_share_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/live_country_menu.dart';

// Move on a country carries it anywhere, its groups with it (the owner, 2026-12-22).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('cm');
    s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
    for (final (id, name) in [(1, 'FR| SPORTS'), (2, 'ES| CINE'), (3, 'FR| NEWS'), (4, 'MX| FUTBOL'), (5, 'US| NEWS')]) {
      s.db.execute("INSERT INTO category (id, source_id, kind, name, pos) VALUES (?, 1, 'live', ?, ?)", [id, name, id]);
      s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, seen_at) VALUES (?, 1, 'live', ?, ?, ?, 0)", ['c$id', id, 'Ch $id', 'Ch $id']);
    }
  });
  tearDown(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('a country put first, last and back in the middle, its groups with it', () {
    expect(s.liveShareOrder(), ['FR', 'ES', 'MX', 'US']);
    moveCountry(s, 'US', 0);
    expect(s.liveShareOrder(), ['US', 'FR', 'ES', 'MX']);
    moveCountry(s, 'FR', 3);
    expect(s.liveShareOrder(), ['US', 'ES', 'MX', 'FR']);
    moveCountry(s, 'FR', 1);
    expect(s.liveShareOrder(), ['US', 'FR', 'ES', 'MX']);
  });
}
