import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/live_arrange.dart';
import 'package:vesper/ui/look.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('va');
    s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'x', 'm3u')");
    var n = 0;
    for (final name in ['WORLD', 'ES| SPAIN VIP', 'ES| TDT', 'ES| CINE', 'FR| FRANCE HD', 'UK| SPORTS', 'MOVIES']) {
      s.db.execute("INSERT INTO category (source_id, kind, name, hidden) VALUES (1, 'live', ?, 0)", [name]);
      final id = s.db.lastInsertRowId;
      n++;
      s.db.execute("INSERT INTO item (id, source_id, kind, category_id, number, name, title, hidden, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, 0, 0)", ['c$n', id, n, name, name]);
    }
  });

  tearDownAll(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  List<String> order() => [for (final g in s.categories('live')) '${g['name']}'];

  testWidgets('moves stick, one after another, a whole country too', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 900));
    // Rebuilt from the store each time it changes, as the sidebar is.
    await t.pumpWidget(StoreScope(store: s, child: MaterialApp(home: Scaffold(body: Builder(builder: (c) => ArrangeGroups(groups: c.store.categories('live'), onDone: () {}))))));
    Future<void> drag(String label, double dy) async {
      final g = await t.startGesture(t.getCenter(find.text(label)));
      await t.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < 6; i++) {
        await g.moveBy(Offset(0, dy / 6));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await t.pumpAndSettle();
    }

    await drag('MOVIES', -44.0 * 4);
    expect(order(), ['WORLD', 'MOVIES', 'ES| SPAIN VIP', 'ES| TDT', 'ES| CINE', 'FR| FRANCE HD', 'UK| SPORTS']);
    await drag('WORLD', 44.0 * 3);
    expect(order(), ['MOVIES', 'ES| SPAIN VIP', 'ES| TDT', 'ES| CINE', 'FR| FRANCE HD', 'WORLD', 'UK| SPORTS']);
    await drag('SPAIN', 44.0 * 3);
    expect(order(), ['MOVIES', 'FR| FRANCE HD', 'WORLD', 'UK| SPORTS', 'ES| SPAIN VIP', 'ES| TDT', 'ES| CINE']);
    await t.tap(find.text('SPAIN'));
    await t.pumpAndSettle();
    await drag('CINE', -44.0 * 2);
    expect(order(), ['MOVIES', 'FR| FRANCE HD', 'WORLD', 'UK| SPORTS', 'ES| CINE', 'ES| SPAIN VIP', 'ES| TDT']);
  });
}
