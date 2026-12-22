import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/live_share_data.dart';
import 'package:vesper/core/store.dart';

// Live TV shared with the TV and the phone, thing by thing (the owner, 2026-12-21).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('ve');
    s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
    s.db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (7, 1, 'live', 'UK Sports')");
    for (final (id, name) in [('a', 'Sky Sports F1'), ('b', 'Sky  Sports F1'), ('c', 'ESPN')]) {
      s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, seen_at) VALUES (?, 1, 'live', 7, ?, ?, 0)", [id, name, name]);
    }
  });

  tearDownAll(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('what this PC hides and stars is shared by name, every copy put back by name', () {
    expect(s.liveShareHere().keys.where((k) => k != 'order'), isEmpty);
    s.liveSharePut({'hid:n:sky sports f1', 'fav:n:espn', 'grp:UK Sports'}, {});
    final now = s.liveShareHere();
    expect(now.keys, containsAll(['hid:n:sky sports f1', 'fav:n:espn', 'grp:UK Sports']));
    // both copies of the channel hidden, whatever their spacing
    expect(s.hiddenChannelCount(), 2);
    s.liveSharePut({}, {'hid:n:sky sports f1', 'fav:n:espn', 'grp:UK Sports'});
    expect(s.liveShareHere().keys.where((k) => k != 'order'), isEmpty);
    expect(s.hiddenChannelCount(), 0);
  });

  test('the countries go in the side\'s order, and come back in the phone\'s', () {
    for (final (id, name) in [(11, 'FR| SPORTS'), (12, 'ES| CINE'), (13, 'FR| NEWS'), (14, 'MX| FUTBOL')]) {
      s.db.execute("INSERT INTO category (id, source_id, kind, name, pos) VALUES (?, 1, 'live', ?, ?)", [id, name, id]);
      s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, seen_at) VALUES (?, 1, 'live', ?, ?, ?, 0)", ['c$id', id, 'Ch $id', 'Ch $id']);
    }
    // UK Sports is the UK's, as the TV reads it
    expect(s.liveShareOrder(), ['UK', 'FR', 'ES', 'MX']);
    s.liveSharePutOrder(['MX', 'FR']);
    expect(s.liveShareOrder(), ['MX', 'FR', 'UK', 'ES']);
  });

  test("the TV's country order is read with its own codes: its US is this PC's USA", () {
    s.db.execute("INSERT INTO category (id, source_id, kind, name, pos) VALUES (21, 1, 'live', 'USA| NEWS', 1), (22, 1, 'live', 'MX| DEPORTES', 2)");
    s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, seen_at) VALUES ('u1', 1, 'live', 21, 'CNN', 'CNN', 0), ('m1', 1, 'live', 22, 'TUDN', 'TUDN', 0)");
    s.liveSharePutOrder(['MX', 'US']);
    // the phone's USA lands the same as the TV's US
    final o = s.liveShareOrder();
    expect(o, isNot(contains('USA')));
    expect(o.indexOf('MX'), lessThan(o.indexOf('US')));
    s.liveSharePutOrder(['US', 'MX']);
    final o2 = s.liveShareOrder();
    expect(o2.indexOf('US'), lessThan(o2.indexOf('MX')));
  });
}
