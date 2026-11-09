import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/channel_edit_data.dart';
import 'package:vesper/core/data/explore_data.dart';
import 'package:vesper/core/data/live_sections_data.dart';
import 'package:vesper/core/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vr');
    s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });

  tearDownAll(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  test('All channels follows each new group order, move after move', () {
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'x', 'm3u')");
    final cats = <String, int>{};
    var n = 0;
    for (final name in ['ES| SPAIN VIP', 'FR| FRANCE HD', 'WORLD', 'ES| TDT']) {
      s.db.execute("INSERT INTO category (source_id, kind, name, hidden) VALUES (1, 'live', ?, 0)", [name]);
      cats[name] = s.db.lastInsertRowId;
      for (var i = 0; i < 2; i++) {
        n++;
        s.db.execute("INSERT INTO item (id, source_id, kind, category_id, number, name, title, hidden, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, 0, 0)", ['c$n', cats[name], n, '$name $i', '$name $i']);
      }
    }
    List<String> groupsOfList() {
      final rows = s.channelPage(const ChannelView(), limit: 50);
      final out = <String>[];
      for (final r in rows) {
        final g = '${r['group_name']}';
        if (out.isEmpty || out.last != g) out.add(g);
      }
      return out;
    }

    s.rankGroups(s.categories('live'));
    expect(groupsOfList(), ['ES| SPAIN VIP', 'ES| TDT', 'FR| FRANCE HD', 'WORLD']);
    // France first.
    s.setGroupOrder([cats['FR| FRANCE HD']!, cats['ES| SPAIN VIP']!, cats['ES| TDT']!, cats['WORLD']!]);
    expect(groupsOfList(), ['FR| FRANCE HD', 'ES| SPAIN VIP', 'ES| TDT', 'WORLD']);
    // Then World first: the second move must show too.
    s.setGroupOrder([cats['WORLD']!, cats['FR| FRANCE HD']!, cats['ES| SPAIN VIP']!, cats['ES| TDT']!]);
    expect(groupsOfList(), ['WORLD', 'FR| FRANCE HD', 'ES| SPAIN VIP', 'ES| TDT']);
    // Inside Spain: TDT before VIP.
    s.setGroupOrder([cats['WORLD']!, cats['FR| FRANCE HD']!, cats['ES| TDT']!, cats['ES| SPAIN VIP']!]);
    expect(groupsOfList(), ['WORLD', 'FR| FRANCE HD', 'ES| TDT', 'ES| SPAIN VIP']);
  });

  test('Marking channels split All channels too, each part ending with its group', () {
    final world = s.categories('live').firstWhere((g) => g['name'] == 'WORLD')['id'];
    s.db.execute("INSERT INTO item (id, source_id, kind, category_id, number, name, title, hidden, seen_at) VALUES ('m1', 1, 'live', ?, 0, '###### UK ######', '###### UK ######', 0, 0)", [world]);
    s.db.execute("INSERT INTO item (id, source_id, kind, category_id, number, name, title, hidden, seen_at) VALUES ('m2', 1, 'live', ?, 5, '###### NL ######', '###### NL ######', 0, 0)", [world]);
    s.rankGroups(s.categories('live'));
    final sec = s.sectionsOf(const ChannelView())!;
    // WORLD comes first: m1, c5, m2, c6, then the other groups.
    expect([for (final p in sec.list) '${p.name} ${p.at}-${p.end}'], ['UK 0-2', 'NL 2-4']);
    expect(sec.list.first.country?.code, 'UK');
    // A country's list made from the sidebar has no marks of its own here.
    final spain = foldGroups(s.categories('live')).firstWhere((u) => u.$1?.key == 'ES');
    final v = ChannelView(where: foldWhere(spain.$1!, spain.$2));
    expect(foldKeyOf(v.where), 'ES');
    expect(s.channelTotal(v), 4);
    expect(s.sectionsOf(v), isNull);
  });
}

