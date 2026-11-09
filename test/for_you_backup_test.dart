import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/backup_data.dart';
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/for_you_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  var n = 0;

  void channel(String id, String name, {String? quality}) {
    s.db.execute(
      "INSERT INTO item (id, source_id, kind, number, name, title, quality, feed, hidden, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, ?, 0, 0)",
      [id, ++n, name, name, quality, '$id feed'],
    );
  }

  List<String> list() => s.channelPage(const ChannelView(myGroup: forYouGroup), limit: 400).map((r) => r['id'] as String).toList();
  List<String> picks() => [for (final r in q(s.db, 'SELECT item_id FROM for_you_pick')) r['item_id'] as String];

  void clearForYou() => s.db.execute('''
    DELETE FROM person_pref; DELETE FROM for_you_pick; DELETE FROM for_you_drop; DELETE FROM for_you_part;
    DELETE FROM my_group_item WHERE group_id = -1;
  ''');

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('vfyb');
    s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });

  tearDownAll(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  setUp(() {
    n = 0;
    s.db.execute('''
      DELETE FROM item; DELETE FROM category; DELETE FROM source; DELETE FROM station_mark;
      DELETE FROM star; DELETE FROM follow; DELETE FROM pref WHERE name = 'accent';
      UPDATE profile SET kids = 0;
      INSERT INTO source (id, name, type) VALUES (1, 'one', 'm3u');
    ''');
    clearForYou();
    channel('kgo-hd', 'KGO HD', quality: 'HD');
    channel('kgo-fhd', 'ABC 7 San Francisco FHD', quality: 'FHD');
    channel('nbc-bay', 'US: NBC BAY AREA');
    channel('ktvu', 'KTVU FOX 2');
    channel('cnn', 'CNN');
    channel('own', 'My Favourite Channel');
    markStations(s.db);
  });

  /// A place, a pick and a drop.
  void useForYou() {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    s.addToForYou('own');
    s.removeFromForYou('kgo-fhd');
    expect(s.forYouDropped().single['station'], 'l:KGO');
  }

  test('a place, a pick and a drop come back after a restore', () {
    useForYou();
    final text = jsonEncode(buildBackup(s.db));
    final data = jsonDecode(text) as Map<String, Object?>;
    expect(data['person_prefs'], isNot(contains('fy.made')), reason: 'worked out again, never carried');
    expect(peekBackup(text)!.forYou, 3);

    clearForYou();
    expect(s.forYouPlace, isNull);
    expect(picks(), isEmpty);
    expect(s.forYouDropped(), isEmpty);

    final r = applyBackup(s.db, text);
    expect(r.error, isNull);
    expect((r.forYou, r.missing), (3, 0));
    expect(r.summary, contains('3 For You choices'));
    expect(s.forYouPlace?.label, 'San Francisco, CA');
    expect(picks(), ['own']);
    expect(s.forYouDropped().single['station'], 'l:KGO');
  });

  test('importing a file makes For You again from what came back', () async {
    useForYou();
    final path = p.join(dir.path, 'fy-backup.json');
    File(path).writeAsStringSync(jsonEncode(buildBackup(s.db)));
    clearForYou();
    expect(list(), isEmpty);

    final r = await s.importBackup(path);
    expect(r.error, isNull);
    final ids = list();
    expect(ids, contains('own'));
    expect(ids, contains('nbc-bay'));
    expect(ids, isNot(anyOf(contains('kgo-fhd'), contains('kgo-hd'))), reason: 'the removed station stays out');
  });

  test('a backup from before For You restores and leaves For You as it is', () {
    useForYou();
    final r = applyBackup(s.db, jsonEncode({
      'app': 'vesper',
      'version': 1,
      'prefs': {'accent': 'Sky'},
      'stars': [],
      'follows': [],
      'sports': [],
      'matches': [],
    }));
    expect(r.error, isNull);
    expect(r.prefs, 1);
    expect(r.forYou, 0);
    expect(r.summary, isNot(contains('For You')));
    expect(s.forYouPlace?.label, 'San Francisco, CA');
    expect(picks(), ['own']);
    expect(s.forYouDropped().single['station'], 'l:KGO');
  });

  test('a backup with no For You leaves out its parts', () {
    final b = buildBackup(s.db);
    expect(b.keys, isNot(anyOf(contains('person_prefs'), contains('for_you_picks'), contains('for_you_drops'))));
    expect(peekBackup(jsonEncode(b))!.summary, isNot(contains('For You')));
  });

  test('a pick for a channel this PC lacks is counted missing, and a tampered drop is refused', () {
    final r = applyBackup(s.db, jsonEncode({
      'app': 'vesper',
      'version': 1,
      'for_you_picks': [
        {'id': 's9:l1', 'kind': 'live', 'title': 'Not here', 'at': 1},
        {'id': 's2:l7', 'kind': 'live', 'title': 'My Favourite Channel', 'at': 2},
      ],
      'for_you_drops': [
        {'station': 'l:KTVU', 'label': 'KTVU FOX 2', 'at': 3},
        {'station': 'http://fixture.test/live/a/b/1.ts', 'label': null, 'at': 4},
        {'station': 'p:s1:cnn', 'label': 'CNN', 'at': 5},
      ],
    }));
    expect(r.error, isNull);
    expect((r.forYou, r.missing), (2, 1));
    expect(picks(), ['own'], reason: 'found by title when the source number differs');
    expect([for (final d in s.forYouDropped()) d['station']], ['l:KTVU']);
  });
}
