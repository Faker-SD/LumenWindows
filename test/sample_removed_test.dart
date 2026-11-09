import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (_) async => null);

  test('the old sample source leaves a library and nothing else does', () async {
    final dir = Directory.systemTemp.createTempSync('vsample');
    final path = p.join(dir.path, 'v.db');
    final old = p.join(dir.path, 'demo', 'demo.m3u');
    await Directory(p.dirname(old)).create();
    await File(old).writeAsString('#EXTM3U');
    var s = Store(path, dir.path, dir.path);
    s.db.execute("INSERT INTO source (id, name, type, url) VALUES (1, 'Demo', 'file', ?), (2, 'Mine', 'm3u', 'http://example.test/list.m3u')", [old]);
    s.db.execute("INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES ('s1:a', 1, 'live', 'Daily News FHD', 'Daily News FHD', 0), ('s2:b', 2, 'live', 'Real Channel', 'Real Channel', 0)");
    await Future<void>.delayed(const Duration(milliseconds: 100));
    s.dispose();

    s = Store(path, dir.path, dir.path);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(s.sql('SELECT name FROM source').map((r) => r['name']), ['Mine']);
    expect(s.sql('SELECT title FROM item').map((r) => r['title']), ['Real Channel']);
    expect(Directory(p.dirname(old)).existsSync(), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    s.dispose();
    dir.deleteSync(recursive: true);
  });
}
