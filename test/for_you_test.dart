import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/channel_edit_data.dart';
import 'package:vesper/core/data/for_you_data.dart';
import 'package:vesper/core/data/my_group_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  var n = 0;

  void channel(String id, String name, {String? quality, String? group}) {
    int? cat;
    if (group != null) {
      s.db.execute("INSERT INTO category (source_id, kind, name) VALUES (1, 'live', ?)", [group]);
      cat = s.db.lastInsertRowId;
    }
    s.db.execute(
      "INSERT INTO item (id, source_id, kind, category_id, number, name, title, quality, feed, hidden, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, ?, ?, 0, 0)",
      [id, cat, ++n, name, name, quality, '$id feed'],
    );
  }

  List<String> list() => s.channelPage(const ChannelView(myGroup: forYouGroup), limit: 400).map((r) => r['id'] as String).toList();
  String? label(String id) => s.forYouParts()[id]?.label;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('vfy');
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
      DELETE FROM for_you_pick; DELETE FROM for_you_drop; DELETE FROM for_you_part; DELETE FROM person_pref; DELETE FROM follow;
      DELETE FROM my_group_item WHERE group_id = -1;
      UPDATE profile SET kids = 0;
      INSERT INTO source (id, name, type) VALUES (1, 'one', 'm3u');
    ''');
    channel('kgo-hd', 'KGO HD', quality: 'HD');
    channel('kgo-fhd', 'ABC 7 San Francisco FHD', quality: 'FHD');
    channel('nbc-bay', 'US: NBC BAY AREA');
    channel('ktvu', 'KTVU FOX 2');
    channel('nbc-sac', 'NBC Sacramento');
    channel('kabc', 'ABC 7 Los Angeles');
    channel('wabc', 'WABC New York');
    channel('espn-e', 'ESPN East', quality: 'FHD');
    channel('espn-w', 'ESPN West', quality: 'HD');
    channel('cnn', 'CNN');
    channel('history', 'History HD');
    channel('abc-feed', 'ABC East');
    channel('cbs-feed', 'CBS East');
    channel('rsn', 'NBC Sports Bay Area');
    channel('far-rsn', 'MSG');
    channel('cbs13', 'CBS 13');
    channel('uk-nbc', 'UK: NBC');
    markStations(s.db);
  });

  test('a San Francisco person gets home first, then what is near and what is national', () {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    final ids = list();
    expect(ids.take(3), ['kgo-fhd', 'nbc-bay', 'ktvu']);
    expect(label('kgo-fhd'), 'San Francisco');
    expect(ids, isNot(contains('kgo-hd')));
    expect(ids.indexOf('rsn'), 3);
    expect(label('rsn'), 'Your sports channels');
    expect(ids, contains('espn-w'));
    expect(ids, isNot(contains('espn-e')));
    expect(label('cnn'), 'News');
    expect(label('history'), 'Entertainment');
    expect(ids, isNot(contains('abc-feed')), reason: 'KGO is home, so the ABC feed is not needed');
    expect(label('cbs-feed'), 'Networks');
    expect(label('nbc-sac'), startsWith('Sacramento · '));
    expect(label('kabc'), startsWith('Los Angeles · '));
    expect(ids.indexOf('nbc-sac'), lessThan(ids.indexOf('kabc')));
    expect(ids, isNot(contains('wabc')));
    expect(ids, isNot(contains('far-rsn')));
    expect(ids, isNot(contains('uk-nbc')));
    expect(ids, isNot(contains('cbs13')));
    expect([for (final r in s.forYouMaybe()) r['id']], ['cbs13']);
  });

  test('For You is not one of My groups', () {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    expect(s.myGroups().map((g) => g['id']), isNot(contains(forYouGroup)));
  });

  test('nearby cities can be turned off', () {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    s.forYouNearby = false;
    expect(list(), isNot(contains('nbc-sac')));
    s.forYouNearby = true;
    expect(list(), contains('nbc-sac'));
  });

  test('a removed station stays out, even a new copy of it', () {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    s.removeFromForYou('kgo-fhd');
    expect(list(), isNot(anyOf(contains('kgo-fhd'), contains('kgo-hd'))));
    channel('kgo-dt', 'KGO-DT');
    markStations(s.db);
    s.composeForYou();
    expect(list(), isNot(contains('kgo-dt')));
    expect(s.forYouDropped().single['station'], 'l:KGO');
    s.restoreToForYou('l:KGO');
    expect(list(), contains('kgo-fhd'));
  });

  test('an added channel comes last, and a moved row keeps its place', () {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    channel('own', 'My Favourite Channel');
    s.addToForYou('own');
    expect(list().last, 'own');
    expect(label('own'), 'Added by you');
    s.moveChannelsToTop(['history'], const ChannelView(myGroup: forYouGroup));
    expect(list().first, 'history');
    s.composeForYou();
    expect(list().first, 'history');
    s.startForYouOver();
    expect(list().first, 'kgo-fhd');
    expect(list(), isNot(contains('own')));
  });

  test('with no place, national channels and network feeds only', () {
    s.composeForYou();
    final ids = list();
    expect(ids, containsAll(['cnn', 'history', 'abc-feed', 'cbs-feed']));
    expect(ids.where((i) => i.startsWith('espn')).length, 1);
    expect(ids, isNot(anyOf(contains('kgo-fhd'), contains('nbc-sac'), contains('rsn'))));
  });

  test('a followed team brings its regional channel from anywhere', () {
    s.db.execute("INSERT INTO follow (team, at) VALUES ('NBA:NY', 0)");
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    expect(list(), contains('far-rsn'));
  });

  test('a Kids profile has no For You', () {
    s.db.execute('UPDATE profile SET kids = 1 WHERE active = 1');
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    expect(s.hasForYou, isFalse);
    expect(list(), isEmpty);
    expect(s.forYouMaybe(), isEmpty);
  });

  test('ensureForYou only makes the list again when something moved', () async {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    s.db.execute('DELETE FROM my_group_item WHERE group_id = -1');
    await s.ensureForYou();
    expect(list(), isEmpty, reason: 'nothing it is made from changed');
    s.db.execute("INSERT INTO follow (team, at) VALUES ('NBA:GS', 1)");
    await s.ensureForYou();
    expect(list(), isNotEmpty);
  });

  test('moving to another city puts its stations first and keeps sections together', () {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    s.setForYouPlace(const ForYouPlace('US', city: 'Los Angeles', state: 'CA'));
    final ids = list();
    expect(ids.first, 'kabc');
    expect(label('kabc'), 'Los Angeles');
    expect(label('kgo-fhd'), startsWith('San Francisco · '));
    expect(ids.indexOf('kgo-fhd'), greaterThan(ids.indexOf('cnn')));
    final runs = <String>[];
    for (final id in ids) {
      final l = label(id)!;
      if (runs.isEmpty || runs.last != l) runs.add(l);
    }
    expect(runs.toSet().length, runs.length, reason: 'each heading once: $runs');
  });

  test('outside the US For You holds only what the person adds', () {
    s.setForYouPlace(const ForYouPlace('CA'));
    expect(list(), isEmpty);
    s.addToForYou('cnn');
    expect(list(), ['cnn']);
  });

  test('another copy of a shown station counts as in For You, and removing it removes the station', () {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    expect(s.inForYou('kgo-hd'), isTrue);
    s.removeFromForYou('kgo-hd');
    expect(list(), isNot(contains('kgo-fhd')));
    s.addToForYou('kgo-hd');
    expect(list().where((i) => i.startsWith('kgo')).length, 1);
  });

  test('several channels, or a whole group, go in at once and in order', () {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    channel('a1', 'Cooking One', group: 'Food');
    final food = s.sql("SELECT id FROM category WHERE name = 'Food'").first['id'] as int;
    s.db.execute('INSERT INTO item (id, source_id, kind, category_id, number, name, title, feed, hidden, seen_at) VALUES (?, 1, ?, ?, ?, ?, ?, ?, 0, 0)', ['a2', 'live', food, 900, 'Cooking Two', 'Cooking Two', 'a2 feed']);
    expect(s.addManyToForYou(['cnn', 'a2', 'a1']), 2, reason: 'CNN is already in For You');
    expect(list().skip(list().length - 2), ['a2', 'a1']);
    channel('b1', 'Garden Hour', group: 'Home');
    final home = s.sql("SELECT id FROM category WHERE name = 'Home'").first['id'] as int;
    expect(s.addViewToForYou(ChannelView(group: home)), 1);
    expect(list().last, 'b1');
    expect(label('b1'), 'Added by you');
  });

  test('a group the person names For You is their own group', () {
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    expect(s.newMyGroup('For You'), isNot(forYouGroup));
  });

  test('the setup counts home stations for a place', () {
    expect(s.homeStationsFor(const ForYouPlace('US', city: 'San Jose', state: 'CA')), 3);
    expect(s.homeStationNames(const ForYouPlace('US', city: 'San Francisco', state: 'CA')), hasLength(3));
    expect(s.homeStationsFor(const ForYouPlace('US', city: 'Boise', state: 'ID')), 0);
  });

  test('place is saved per person and fills an empty sports home area', () {
    s.setForYouPlace(const ForYouPlace('US', city: 'Sacramento', state: 'CA'));
    expect(s.forYouPlace?.label, 'Sacramento, CA');
    expect(s.pref('sports.home_area'), isNotNull);
    expect(q(s.db, 'SELECT value FROM me.person_pref WHERE name = ?', ['fy.place']), isNotEmpty);
  });
}
