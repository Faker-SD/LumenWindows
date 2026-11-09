import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/home_data.dart';

import 'demo_source.dart';
import 'quiet_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a channel leaves Continue watching with its copies, and Undo puts it back', () async {
    final dir = Directory.systemTemp.createTempSync('vcf');
    final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    addTearDown(() => s.dispose());
    expect(await s.addPlaylist(await s.demoPlaylist()), isNull);
    final ids = [for (final r in s.sql("SELECT id FROM item WHERE kind = 'live' ORDER BY id LIMIT 2")) r['id'] as String];
    for (final (i, id) in ids.indexed) {
      s.db.execute('INSERT INTO watched (item_id, at) VALUES (?, ?)', [id, 100 + i]);
    }
    List<String> shown() => [for (final t in s.continueWatching()) t.row['id'] as String];
    expect(shown(), containsAll(ids));
    final first = s.continueWatching().firstWhere((t) => t.row['id'] == ids.first);
    final undo = s.forgetContinue(first);
    expect(shown(), isNot(contains(ids.first)));
    expect(shown(), contains(ids.last), reason: 'only that tile goes');
    undo();
    expect(shown(), containsAll(ids));
  });
}
