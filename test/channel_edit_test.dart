import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/channel_edit_data.dart';
import 'package:vesper/core/data/guide_data.dart';
import 'package:vesper/core/data/my_group_data.dart';
import 'package:vesper/core/data/play_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/data/title_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/guide_kind.dart';
import 'package:vesper/core/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;

  int addCat(String name, {int source = 1, int hidden = 0}) {
    s.db.execute("INSERT INTO category (source_id, kind, name, hidden) VALUES (?, 'live', ?, ?)", [source, name, hidden]);
    return s.db.lastInsertRowId;
  }

  void channel(String id, String title, {int? number, int? cat, String? guide, int source = 1, int hidden = 0, int catchup = 0, String? remote}) => s.db.execute(
    "INSERT INTO item (id, source_id, kind, category_id, number, name, title, guide_id, feed, hidden, catchup_days, remote_id, seen_at) VALUES (?, ?, 'live', ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)",
    [id, source, cat, number, title, title, guide, title.toLowerCase(), hidden, catchup, remote],
  );

  void show(String guide, int start, int end, String title) => s.db.execute('INSERT INTO listing (guide_id, start_at, end_at, title) VALUES (?, ?, ?, ?)', [guide, start, end, title]);

  List<String> list(ChannelView v, {int limit = 50}) => [for (final r in s.channelPage(v, limit: limit)) r['id'] as String];

  void row(int n) {
    for (var i = 1; i <= n; i++) {
      channel('c$i', 'Channel $i', number: i);
    }
  }

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('ve');
    s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });

  tearDownAll(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  setUp(() {
    s.db.execute('''
      DELETE FROM item; DELETE FROM category; DELETE FROM source; DELETE FROM listing; DELETE FROM reminder; DELETE FROM capture;
      DELETE FROM star; DELETE FROM watched; DELETE FROM my_group; DELETE FROM my_group_item;
      INSERT INTO source (id, name, type) VALUES (1, 'one', 'm3u'), (2, 'two', 'm3u');
    ''');
    s.setGuideShift(0);
  });

  group('migration', () {
    // Today's file with the new step taken out again, one version back.
    void old(String path, int version, {bool leaveOne = false}) {
      final db = openDb(path, profile: false);
      db.execute('''
        DROP INDEX item_place;
        ${leaveOne ? '' : 'ALTER TABLE item DROP COLUMN custom_number;'}
        ALTER TABLE item DROP COLUMN place;
        ALTER TABLE item DROP COLUMN shift_s;
        ALTER TABLE item DROP COLUMN catchup_days;
        ALTER TABLE category DROP COLUMN my_pos;
        ALTER TABLE source DROP COLUMN clock_s;
        ALTER TABLE listing DROP COLUMN kind;
        INSERT INTO source (id, name, type) VALUES (1, 'one', 'm3u');
        INSERT INTO item (id, source_id, kind, number, name, title, seen_at) VALUES ('a', 1, 'live', 7, 'Alpha', 'Alpha', 0);
        INSERT INTO listing (guide_id, start_at, end_at, title, blurb) VALUES ('g', 1, 2, 'Show', NULL);
        PRAGMA user_version = $version;
      ''');
      db.close();
    }

    bool hasColumn(Database db, String table, String column) => db.select('PRAGMA table_info($table)').any((r) => r['name'] == column);

    for (final version in const [7, 8]) {
      test('runs from v$version and keeps every row', () {
        final path = p.join(dir.path, 'm$version.db');
        old(path, version);
        final db = openDb(path, profile: false);
        expect(db.select('PRAGMA user_version').first.values.first, greaterThanOrEqualTo(9));
        expect(hasColumn(db, 'item', 'custom_number'), isTrue);
        expect(hasColumn(db, 'listing', 'kind'), isTrue);
        expect(hasColumn(db, 'category', 'my_pos'), isTrue);
        expect(q(db, 'SELECT number, title FROM item'), [
          {'number': 7, 'title': 'Alpha'},
        ]);
        expect(q(db, 'SELECT count(*) n FROM listing').first['n'], 1);
        db.close();
      });
    }

    test('can run again after a crash left columns behind', () {
      final path = p.join(dir.path, 'again.db');
      old(path, 7, leaveOne: true);
      final done = openDb(path, profile: false);
      expect(done.select('PRAGMA user_version').first.values.first, greaterThanOrEqualTo(9));
      done.close();
    });

    test('my group tables stay out of the main file', () {
      expect(s.db.select("SELECT 1 FROM main.sqlite_master WHERE name LIKE 'my_group%'"), isEmpty);
      expect(s.db.select("SELECT 1 FROM me.sqlite_master WHERE name = 'my_group'"), isNotEmpty);
    });
  });

  group('my groups', () {
    test('new, rename and delete', () {
      final id = s.newMyGroup('  Game day ')!;
      expect(s.myGroups().single['name'], 'Game day');
      expect(s.newMyGroup('game DAY'), id, reason: 'a name in use is that group');
      expect(s.newMyGroup('   '), isNull);
      s.renameMyGroup(id, 'Match day');
      expect(s.myGroups().single['name'], 'Match day');
      s.deleteMyGroup(id);
      expect(s.myGroups(), isEmpty);
      expect(s.sql('SELECT * FROM my_group_item'), isEmpty);
    });

    test('a channel sits in one or several, and the list shows only those', () {
      row(3);
      final a = s.newMyGroup('A')!;
      final b = s.newMyGroup('B')!;
      s.setChannelGroups('c2', {a, b});
      s.setChannelGroups('c3', {b});
      expect(list(ChannelView(myGroup: a)), ['c2']);
      expect(list(ChannelView(myGroup: b)), ['c2', 'c3']);
      expect(s.groupsOf('c2'), {a, b});
      s.setChannelGroups('c2', {b});
      expect(list(ChannelView(myGroup: a)), isEmpty);
      expect(s.channelTotal(ChannelView(myGroup: b)), 2);
    });

    test('counts leave out what is hidden', () {
      row(2);
      final a = s.newMyGroup('A')!;
      s.addToGroups(['c1', 'c2'], {a});
      s.hideChannel('c1');
      expect(s.myGroups().single['n'], 1);
    });

    test('belong to one profile, like stars', () {
      row(1);
      final a = s.newMyGroup('Mine')!;
      s.setChannelGroups('c1', {a});
      final other = s.createProfile('Other')!;
      expect(s.switchProfile(other), isTrue);
      expect(s.myGroups(), isEmpty);
      s.newMyGroup('Theirs');
      expect(s.switchProfile(1), isTrue);
      expect([for (final g in s.myGroups()) g['name']], ['Mine']);
      expect(list(ChannelView(myGroup: a)), ['c1']);
      expect(s.deleteProfile(other), isTrue);
    });

    test('a whole list goes in without loading it, in its order', () {
      row(3);
      s.setChannelNumber('c3', 0);
      final a = s.newMyGroup('A')!;
      s.addViewToGroups(const ChannelView(), {a});
      expect(list(ChannelView(myGroup: a)), ['c3', 'c1', 'c2']);
    });

    test('have their own order, which leaves the main list alone', () {
      row(4);
      final a = s.newMyGroup('A')!;
      s.addToGroups(['c1', 'c2', 'c3'], {a});
      final v = ChannelView(myGroup: a);
      s.moveChannelsToTop(['c3'], v);
      expect(list(v), ['c3', 'c1', 'c2']);
      s.moveChannels(['c3'], v, 1);
      expect(list(v), ['c1', 'c3', 'c2']);
      expect(list(const ChannelView()), ['c1', 'c2', 'c3', 'c4']);
      s.resetOrder(v);
      expect(list(v), ['c1', 'c2', 'c3']);
    });

    test('a removed source leaves nothing behind for its reused id', () async {
      row(1);
      final a = s.newMyGroup('A')!;
      s.setChannelGroups('c1', {a});
      s.addToGroups(['s2:lx'], {a});
      await s.forgetSource(2);
      expect(s.sql("SELECT * FROM my_group_item WHERE item_id = 's2:lx'"), isEmpty);
      s.db.execute("INSERT INTO source (id, name, type) VALUES (2, 'two', 'm3u')");
    });
  });

  group('channel numbers', () {
    test('typing, lists and channel up and down all honour a set number', () {
      row(3);
      expect(s.setChannelNumber('c1', 50), isNull);
      expect(s.channelRow('c1')!['number'], 50);
      expect(s.channelRow('c1')!['provider_number'], 1);
      expect(list(const ChannelView()), ['c2', 'c3', 'c1']);
      expect(s.channelJump(50, const ChannelView())!.id, 'c1');
      expect(s.channelJump(1, const ChannelView()), isNull);
      expect(s.neighbourChannel('c3', 1), 'c1');
      expect(s.neighbourChannel('c2', 1), 'c3');
      expect(s.neighbourChannel('c1', -1), 'c3');
      expect(s.pickChannels('50').first['id'], 'c1');
    });

    test('a clash swaps, so nobody is left out of reach', () {
      row(3);
      expect(s.numberHolder('c1', 3)!['id'], 'c3');
      final swap = s.setChannelNumber('c1', 3)!;
      expect(swap.name, 'Channel 3');
      expect(swap.number, 1);
      expect(s.channelJump(3, const ChannelView())!.id, 'c1');
      expect(s.channelJump(1, const ChannelView())!.id, 'c3');
      expect(s.numberHolder('c2', 2), isNull);
    });

    test('yours wins over another source, and a provider number there stays put', () {
      channel('a', 'Alpha', number: 5);
      channel('b', 'Bravo', number: 9, source: 2);
      expect(s.numberHolder('b', 5), isNull);
      expect(s.setChannelNumber('b', 5), isNull);
      expect(s.channelJump(5, const ChannelView())!.id, 'b');
      expect(s.channelRow('a')!['number'], 5);
    });

    test('a hidden channel does not hold a number', () {
      channel('a', 'Alpha', number: 5, hidden: 1);
      channel('b', 'Bravo', number: 6);
      expect(s.numberHolder('b', 5), isNull);
    });

    test('empty goes back to the provider', () {
      row(2);
      s.setChannelNumber('c1', 8);
      s.setChannelNumber('c1', null);
      expect(s.channelRow('c1')!['number'], 1);
      expect(list(const ChannelView()), ['c1', 'c2']);
    });

    test('jumping counts the rows before it however the list is sorted', () {
      row(5);
      s.moveChannelsToTop(['c5'], const ChannelView());
      final hit = s.channelJump(2, const ChannelView())!;
      expect(hit.id, 'c2');
      expect(hit.index, 2);
      expect(s.channelIndex('c5', const ChannelView()), 0);
      final a = s.newMyGroup('A')!;
      s.addToGroups(['c4', 'c2'], {a});
      expect(s.channelJump(2, ChannelView(myGroup: a))!.index, 1);
    });
  });

  group('moving channels', () {
    const all = ChannelView();

    test('Top, Up and Down change what the lists and channel up and down show', () {
      row(4);
      s.moveChannelsToTop(['c3'], all);
      expect(list(all), ['c3', 'c1', 'c2', 'c4']);
      s.moveChannels(['c4'], all, -1);
      expect(list(all), ['c3', 'c1', 'c4', 'c2']);
      s.moveChannels(['c3'], all, 1);
      expect(list(all), ['c1', 'c3', 'c4', 'c2']);
      expect(s.neighbourChannel('c3', 1), 'c4');
      expect(s.neighbourChannel('c4', -1), 'c3');
      expect(s.overlayPage(0, 0, 9).map((r) => r['id']), ['c1', 'c3', 'c4', 'c2']);
      expect(s.overlayIndex('c4'), 2);
      expect(s.channels().map((r) => r['id']), ['c1', 'c3', 'c4', 'c2']);
    });

    test('a move keeps the number you type', () {
      row(3);
      s.moveChannelsToTop(['c3'], all);
      expect(s.channelRow('c3')!['number'], 3);
      expect(s.channelJump(3, all), (id: 'c3', index: 0));
    });

    test('several ticked channels move as a block', () {
      row(5);
      s.moveChannels(['c3', 'c4'], all, -1);
      expect(list(all), ['c1', 'c3', 'c4', 'c2', 'c5']);
      s.moveChannels(['c3', 'c4'], all, 1);
      expect(list(all), ['c1', 'c2', 'c3', 'c4', 'c5']);
      s.moveChannelsToTop(['c4', 'c5'], all);
      expect(list(all), ['c4', 'c5', 'c1', 'c2', 'c3']);
    });

    test('at an end nothing moves', () {
      row(3);
      s.moveChannels(['c1'], all, -1);
      s.moveChannels(['c3'], all, 1);
      s.moveChannels(['c1', 'c2'], all, -1);
      expect(list(all), ['c1', 'c2', 'c3']);
    });

    test('a drag lands between its neighbours, or at either end', () {
      row(5);
      s.dropChannel('c5', all, after: 'c1', before: 'c2');
      expect(list(all), ['c1', 'c5', 'c2', 'c3', 'c4']);
      s.dropChannel('c4', all, before: 'c1');
      expect(list(all), ['c4', 'c1', 'c5', 'c2', 'c3']);
      s.dropChannel('c1', all, after: 'c3');
      expect(list(all), ['c4', 'c5', 'c2', 'c3', 'c1']);
    });

    test('moving inside a group shows in that group and in All channels', () {
      final g = addCat('News');
      channel('a', 'A', number: 1, cat: g);
      channel('x', 'X', number: 2);
      channel('b', 'B', number: 3, cat: g);
      s.moveChannels(['b'], ChannelView(group: g), -1);
      expect(list(ChannelView(group: g)), ['b', 'a']);
      expect(list(all).indexOf('b'), lessThan(list(all).indexOf('a')));
    });

    test('a channel stays in its source block', () {
      channel('a', 'A', number: 1);
      channel('b', 'B', number: 2);
      channel('x', 'X', number: 1, source: 2);
      channel('y', 'Y', number: 2, source: 2);
      s.moveChannelsToTop(['y'], all);
      expect(list(all), ['a', 'b', 'y', 'x']);
      expect(s.dropChannel('y', all, after: 'a', before: 'b'), isFalse);
      expect(list(all), ['a', 'b', 'y', 'x']);
      expect(s.dropChannel('x', all, after: 'b', before: 'y'), isTrue, reason: 'the top of its own block');
      expect(list(all), ['a', 'b', 'x', 'y']);
    });

    test('lists not sorted by place cannot be reordered', () {
      row(2);
      s.playChannel('c1');
      expect(const ChannelView(recent: true).canMove, isFalse);
      expect(const ChannelView(starsFirst: true).canMove, isFalse);
      s.moveChannels(['c2'], const ChannelView(recent: true), -1);
      expect(s.dropChannel('c2', const ChannelView(starsFirst: true), before: 'c1'), isFalse);
      expect(list(all), ['c1', 'c2']);
    });

    test('hundreds of moves into one gap never lose the order', () {
      row(3);
      // Halving a gap runs out of bits after about fifty.
      for (var i = 0; i < 200; i++) {
        final id = i.isEven ? 'c2' : 'c3';
        s.dropChannel(id, all, after: 'c1', before: i == 0 ? 'c2' : (id == 'c2' ? 'c3' : 'c2'));
      }
      expect(list(all).first, 'c1');
      expect(list(all).toSet().length, 3);
      channel('c9', 'Nine', number: 9);
      for (var i = 0; i < 80; i++) {
        final before = list(all)[1];
        s.dropChannel('c9', all, after: 'c1', before: before);
        expect(list(all)[1], 'c9', reason: 'try $i');
        s.dropChannel('c9', all, after: list(all).last);
      }
    });

    test('channels sharing a number can still be told apart and moved', () {
      channel('a', 'A', number: 5);
      channel('b', 'B', number: 5);
      channel('c', 'C', number: 5);
      s.dropChannel('c', all, after: 'a', before: 'b');
      expect(list(all), ['a', 'c', 'b']);
      s.moveChannels(['b'], all, -1);
      expect(list(all), ['a', 'b', 'c']);
    });

    test('Reset order goes back for the view it is pressed in', () {
      final g = addCat('News');
      channel('a', 'A', number: 1, cat: g);
      channel('b', 'B', number: 2, cat: g);
      channel('x', 'X', number: 3);
      s.moveChannelsToTop(['x'], all);
      s.moveChannelsToTop(['b'], ChannelView(group: g));
      s.setChannelNumber('a', 40);
      s.resetOrder(ChannelView(group: g));
      expect(s.channelRow('a')!['number'], 1);
      expect(list(all), ['x', 'a', 'b'], reason: 'x was outside the view');
      s.resetOrder(all);
      expect(list(all), ['a', 'b', 'x']);
    });

    test('60,000 channels: a page, a move and a jump stay quick and use the index', () {
      s.db.execute('BEGIN');
      final add = s.db.prepare("INSERT INTO item (id, source_id, kind, number, name, title, feed, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, 0)");
      for (var i = 1; i <= 60000; i++) {
        add.execute(['c$i', i, 'C$i', 'C$i', 'c$i']);
      }
      add.close();
      s.db.execute('COMMIT');
      final plan = s.sql("EXPLAIN QUERY PLAN SELECT i.id FROM item i INDEXED BY item_place WHERE $liveVisible ORDER BY $chanOrder LIMIT 200").map((r) => r['detail']).join(' ');
      expect(plan, contains('item_place'));
      expect(plan, isNot(contains('TEMP B-TREE')), reason: 'a sort would read all 60,000');
      final clock = Stopwatch()..start();
      expect(s.channelPage(all, limit: 200, offset: 59800).last['id'], 'c60000');
      s.moveChannelsToTop(['c60000'], all);
      s.moveChannels(['c30000'], all, -1);
      expect(s.channelJump(45000, all)!.index, 45000);
      s.dropChannel('c5', all, after: 'c50000', before: 'c50001');
      expect(clock.elapsedMilliseconds, lessThan(4000));
      expect(s.channelPage(all, limit: 2).map((r) => r['id']), ['c60000', 'c1']);
      // A drag writes one row, however long the list is.
      expect(s.sql('SELECT count(*) n FROM item WHERE place IS NOT NULL').first['n'], 3);
    });
  });

  group('group order', () {
    test('Live and the Guide read the same order, and new groups go last', () {
      final a = addCat('A');
      final b = addCat('B');
      final c = addCat('C');
      for (final (i, g) in [a, b, c].indexed) {
        channel('c$i', 'Channel $i', number: i, cat: g);
      }
      s.setGroupOrder([c, a, b]);
      expect([for (final g in s.categories('live')) g['name']], ['C', 'A', 'B']);
      final d = addCat('D');
      channel('d', 'D', number: 9, cat: d);
      expect([for (final g in s.categories('live')) g['name']], ['C', 'A', 'B', 'D']);
      s.setGroupOrder(null);
      expect([for (final g in s.categories('live')) g['name']], ['A', 'B', 'C', 'D']);
    });
  });

  group('show everything', () {
    test('brings back channels and groups, and does nothing for a Kids profile', () {
      final g = addCat('Gone', hidden: 1);
      channel('a', 'A', number: 1, hidden: 1);
      channel('b', 'B', number: 2, cat: g);
      s.db.execute("INSERT OR REPLACE INTO kids_lock (id, salt, hash) VALUES (1, 's', 'h')");
      s.db.execute("INSERT INTO profile (id, name, kids) VALUES (77, 'Kid', 1)");
      expect(s.switchProfile(77), isTrue);
      s.showEverything();
      expect(s.sql('SELECT hidden FROM item WHERE id = ?', ['a']).first['hidden'], 1);
      s.db.execute('UPDATE profile SET active = CASE id WHEN 1 THEN 1 ELSE 0 END');
      s.db.execute('DETACH DATABASE me');
      attachProfile(s.db, s.dbPath, 1);
      s.db.execute('DELETE FROM profile WHERE id = 77; DELETE FROM kids_lock');
      s.showEverything();
      expect(s.hiddenChannelCount(), 0);
      expect(s.hiddenGroups(), isEmpty);
      expect(s.channelTotal(const ChannelView()), 2);
    });
  });

  group('guide options', () {
    test('hide channels with no guide leaves them out', () {
      channel('a', 'A', number: 1, guide: 'g');
      channel('b', 'B', number: 2);
      show('g', 100, 200, 'Show');
      expect(list(const ChannelView(guidedOnly: true)), ['a']);
    });

    test('favorites first changes the order and keeps the rest', () {
      row(3);
      s.toggleStar('c3');
      expect(list(const ChannelView(starsFirst: true)), ['c3', 'c1', 'c2']);
      expect(list(const ChannelView()), ['c1', 'c2', 'c3']);
    });
  });

  group('one channel\'s guide time', () {
    test('moves that channel and not the one sharing its listings', () {
      final now = nowS();
      channel('late', 'Late', number: 1, guide: 'g');
      channel('same', 'Same', number: 2, guide: 'g');
      show('g', now - 600, now + 600, 'First');
      show('g', now + 600, now + 1800, 'Second');
      s.setChannelShift('late', 30);
      expect(s.channelShift('late'), 30);
      expect(s.channelRow('same')!['now_title'], 'First');
      expect(s.channelRow('late')!['now_title'], isNull, reason: 'First starts 20 minutes from now here');
      s.setChannelShift('late', -15);
      expect(s.channelRow('late')!['now_title'], 'Second');
      expect(s.channelRow('late')!['now_start'], now - 300);
      expect(s.listings('g', now - 3000, now + 9000, shiftS: -900).first['start_at'], now - 1500);
      expect(s.programme('g', now - 300, shiftS: -900)!['title'], 'Second');
    });

    test('stacks on the whole guide', () {
      final now = nowS();
      channel('a', 'A', number: 1, guide: 'g');
      show('g', now - 7200, now - 3600, 'Old');
      s.setGuideShift(30);
      s.setChannelShift('a', 60);
      expect(s.channelRow('a')!['now_title'], 'Old');
      expect(s.channelRow('a')!['now_start'], now - 1800, reason: 'an hour and a half later than listed');
      s.setGuideShift(0);
    });

    test('takes its reminders and recordings along, and leaves other channels', () {
      channel('a', 'A', number: 1, guide: 'g');
      channel('b', 'B', number: 2, guide: 'h');
      final at = nowS() + 7200;
      show('g', at, at + 600, 'Show');
      show('h', at, at + 600, 'Show');
      s.toggleProgrammeReminderFor('a', 'g', at, 'Show');
      s.toggleProgrammeReminderFor('b', 'h', at, 'Show');
      s.db.execute("INSERT INTO capture (item_id, title, start_at, end_at, state) VALUES ('a', 'Show', ?, ?, 'scheduled'), ('b', 'Show', ?, ?, 'scheduled')", [at, at + 600, at, at + 600]);
      s.setChannelShift('a', 60);
      expect(s.sql("SELECT start_at FROM capture WHERE item_id = 'a'").first['start_at'], at + 3600);
      expect(s.sql("SELECT start_at FROM capture WHERE item_id = 'b'").first['start_at'], at);
      expect(s.sql("SELECT ref FROM reminder WHERE item_id = 'a'").first['ref'], 'g|${at + 3600}');
      expect(s.sql("SELECT ref FROM reminder WHERE item_id = 'b'").first['ref'], 'h|$at');
    });

    test('a change to the whole guide still finds a recording on a shifted channel', () {
      channel('a', 'A', number: 1, guide: 'g');
      final at = nowS() + 7200;
      show('g', at, at + 600, 'Show');
      s.setChannelShift('a', 30);
      s.db.execute("INSERT INTO capture (item_id, title, start_at, end_at, state) VALUES ('a', 'Show', ?, ?, 'scheduled')", [at + 1800, at + 2400]);
      s.setGuideShift(15);
      expect(s.sql('SELECT start_at FROM capture').first['start_at'], at + 2700);
      s.setGuideShift(0);
    });

    test('moves in steps and stops at twelve hours', () {
      channel('a', 'A', number: 1);
      s.setChannelShift('a', 22);
      expect(s.channelShift('a'), 15);
      s.setChannelShift('a', 9000);
      expect(s.channelShift('a'), 720);
    });
  });

  group('programme kinds', () {
    test('read a guide\'s own words', () {
      expect(programmeKind('Sports event'), 'sports');
      expect(programmeKind('Movie / Drama'), 'movies');
      expect(programmeKind("Children's"), 'kids');
      expect(programmeKind('Animation film'), 'kids');
      expect(programmeKind('Nachrichten'), 'news');
      expect(programmeKind('Documentary'), 'docs');
      expect(programmeKind('Comedy'), 'shows');
      expect(programmeKind('Music'), 'music');
      expect(programmeKind('Misc'), isNull);
      expect(programmeKind(null), isNull);
    });

    test('hours of the day land on the clock, even across daylight saving', () {
      final day = dayStart(DateTime(2026, 3, 8, 12).millisecondsSinceEpoch ~/ 1000);
      final at = DateTime.fromMillisecondsSinceEpoch(hourOf(day, 14) * 1000);
      expect(at.hour, 14);
      expect(at.day, 8);
    });
  });

  group('refresh', () {
    late String file;
    void playlist(List<String> lines) => File(file).writeAsStringSync('#EXTM3U\n${lines.join('\n')}\n');

    test('keeps numbers, order, groups, group order and channel guide time', () async {
      s.db.execute('DELETE FROM source');
      file = p.join(dir.path, 'list.m3u');
      final guide = p.join(dir.path, 'guide.xml').replaceAll(r'\', '/');
      final now = DateTime.now().toUtc();
      String t(DateTime d) => '${d.year}${'${d.month}'.padLeft(2, '0')}${'${d.day}'.padLeft(2, '0')}${'${d.hour}'.padLeft(2, '0')}${'${d.minute}'.padLeft(2, '0')}00 +0000';
      File(guide).writeAsStringSync(
        '<tv><channel id="a"><display-name>Alpha</display-name></channel>'
        '<programme start="${t(now.subtract(const Duration(hours: 1)))}" stop="${t(now.add(const Duration(hours: 1)))}" channel="a"><title>Match</title><category>Sports</category></programme>'
        '<programme start="${t(now.add(const Duration(hours: 1)))}" stop="${t(now.add(const Duration(hours: 2)))}" channel="a"><title>Nothing much</title></programme></tv>',
      );
      playlist([
        '#EXTINF:-1 tvg-id="a" tvg-chno="1" group-title="News",Alpha\nhttp://x/a',
        '#EXTINF:-1 tvg-id="b" tvg-chno="2" group-title="News",Bravo\nhttp://x/b',
        '#EXTINF:-1 tvg-id="c" tvg-chno="3" group-title="Film",Charlie\nhttp://x/c',
      ]);
      await s.addPlaylist(file, guideUrl: guide);
      final id = {for (final r in s.channelPage(const ChannelView(), limit: 9)) r['label']: r['id'] as String};
      final (a, b, c) = (id['Alpha']!, id['Bravo']!, id['Charlie']!);
      expect(s.sql("SELECT kind FROM listing WHERE title = 'Match'").first['kind'], 'sports');
      expect(s.sql("SELECT kind FROM listing WHERE title = 'Nothing much'").first['kind'], isNull);
      expect(s.pref(guideKindsPref), '1');

      final mine = s.newMyGroup('Mine')!;
      s.addToGroups([c, a], {mine});
      s.setChannelNumber(b, 70);
      s.moveChannelsToTop([c], const ChannelView());
      s.setChannelShift(a, 45);
      final groups = [for (final g in s.categories('live')) g['id'] as int];
      s.setGroupOrder(groups.reversed.toList());
      final order = list(const ChannelView());

      // The provider renumbers everything and the file comes in again.
      playlist([
        '#EXTINF:-1 tvg-id="a" tvg-chno="1" group-title="News",Alpha\nhttp://y/a',
        '#EXTINF:-1 tvg-id="b" tvg-chno="2" group-title="News",Bravo\nhttp://y/b',
        '#EXTINF:-1 tvg-id="c" tvg-chno="3" group-title="Film",Charlie\nhttp://y/c',
      ]);
      await s.refresh(s.sql('SELECT id FROM source').first['id'] as int);
      expect(list(const ChannelView()), order);
      expect(s.channelRow(b)!['number'], 70);
      expect(s.channelRow(c)!['number'], 3);
      expect(s.channelJump(70, const ChannelView())!.id, b);
      expect(list(ChannelView(myGroup: mine)), [c, a]);
      expect(s.channelShift(a), 45);
      expect([for (final g in s.categories('live')) g['id']], groups.reversed.toList());
    });

    test('a channel that is gone for one refresh comes back to its group', () async {
      s.db.execute('DELETE FROM source');
      file = p.join(dir.path, 'gone.m3u');
      playlist(['#EXTINF:-1 tvg-id="a" tvg-chno="1",Alpha\nhttp://x/a', '#EXTINF:-1 tvg-id="b" tvg-chno="2",Bravo\nhttp://x/b']);
      await s.addPlaylist(file);
      final b = list(const ChannelView())[1];
      final mine = s.newMyGroup('Mine')!;
      s.setChannelGroups(b, {mine});
      final source = s.sql('SELECT id FROM source').first['id'] as int;
      // A sweep goes by the clock, and this all lands inside one second.
      s.db.execute('UPDATE item SET seen_at = 0');
      playlist(['#EXTINF:-1 tvg-id="a" tvg-chno="1",Alpha\nhttp://x/a']);
      await s.refresh(source);
      expect(s.channelTotal(ChannelView(myGroup: mine)), 0);
      playlist(['#EXTINF:-1 tvg-id="a" tvg-chno="1",Alpha\nhttp://x/a', '#EXTINF:-1 tvg-id="b" tvg-chno="2",Bravo\nhttp://x/b']);
      await s.refresh(source);
      expect(s.channelTotal(ChannelView(myGroup: mine)), 1);
    });
  });

  group('search', () {
    test('a new name is found at once, and a hidden channel is not', () {
      channel('c1', 'Plain Name', number: 1);
      s.db.execute("INSERT INTO find (kind, ref, text) VALUES ('live', 'c1', 'plain name')");
      s.renameChannel('c1', 'Sunday Football');
      expect(s.searchChannels('sunday').single['title'], 'Sunday Football');
      s.setChannelNumber('c1', 42);
      expect(s.searchChannels('sunday').single['number'], 42);
      s.hideChannel('c1');
      expect(s.searchChannels('sunday'), isEmpty);
      s.db.execute('DELETE FROM find');
    });
  });

  group('catch-up', () {
    late HttpServer server;
    final seen = <String>[];

    setUp(() async {
      seen.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        seen.add(r.uri.path);
        Object? body = 'ok';
        if (r.uri.path == '/player_api.php') {
          body = switch (r.uri.queryParameters['action']) {
            null => {
              'user_info': {'auth': 1, 'status': 'Active'},
              'server_info': {'timestamp_now': DateTime.utc(2026, 11, 1, 12).millisecondsSinceEpoch ~/ 1000, 'time_now': '2026-11-01 13:00:00'},
            },
            'get_live_categories' => [
              {'category_id': '1', 'category_name': 'News'},
            ],
            'get_live_streams' => [
              {'stream_id': 11, 'num': 1, 'name': 'Archive One', 'category_id': '1', 'tv_archive': 1, 'tv_archive_duration': 3},
              {'stream_id': 12, 'num': 2, 'name': 'Plain Two', 'category_id': '1', 'tv_archive': 0, 'tv_archive_duration': 0},
              {'stream_id': 13, 'num': 3, 'name': 'String Flag', 'category_id': '1', 'tv_archive': '1', 'tv_archive_duration': '2'},
            ],
            _ => <Object>[],
          };
        }
        r.response.write(body is String ? body : jsonEncode(body));
        await r.response.close();
      });
    });

    tearDown(() => server.close(force: true));

    test('reads the flag and the clock, and plays through the fake server from the start', () async {
      await s.addXtream('http://127.0.0.1:${server.port}', 'name', 'secretword');
      final source = s.sql("SELECT id FROM source WHERE type = 'xtream'").first['id'] as int;
      expect(s.sql('SELECT catchup_days, remote_id FROM item WHERE source_id = ? ORDER BY number', [source]).map((r) => r['catchup_days']), [3, 0, 2]);
      expect(s.sql('SELECT clock_s FROM source WHERE id = ?', [source]).first['clock_s'], 3600);
      final c = s.channelRow('s$source:l11')!;
      final now = nowS();
      expect(s.canCatchUp(c, now - 3600, now: now), isTrue);
      expect(s.canCatchUp(c, now + 60, now: now), isFalse, reason: 'has not started');
      expect(s.canCatchUp(c, now - 4 * 86400, now: now), isFalse, reason: 'older than the provider keeps');
      expect(s.canCatchUp(s.channelRow('s$source:l12')!, now - 3600, now: now), isFalse);

      // 2026-11-01 12:00 UTC is 13:00 on this provider's clock.
      final start = DateTime.utc(2026, 11, 1, 12).millisecondsSinceEpoch ~/ 1000;
      final pl = await s.playCatchup('s$source:l11', start, start + 5400, 'The Long Road');
      expect(pl!.url, 'http://127.0.0.1:${server.port}/timeshift/name/secretword/90/2026-11-01:13-00/11.ts');
      expect(pl.live, isFalse);
      expect(pl.itemId, isNull, reason: 'a programme keeps no resume point');
      expect(await s.playCatchup('s$source:l12', start, start + 5400, 'Plain'), isNull);
      // Its own isolate, because the test binding fakes every client on this one.
      final url = pl.url;
      expect(await _statusAway(url), 200);
      expect(seen.last, '/timeshift/name/secretword/90/2026-11-01:13-00/11.ts');

      // Nothing built here reaches the database.
      final file = File(s.dbPath).readAsBytesSync();
      final wal = File('${s.dbPath}-wal');
      final all = [...file, if (wal.existsSync()) ...wal.readAsBytesSync()];
      expect(latin1.decode(all).contains('secretword'), isFalse);
      expect(latin1.decode(all).contains('timeshift/'), isFalse);
      await s.forgetSource(source);
    });

    test('a refresh that drops the flag takes the mark away', () async {
      await s.addXtream('http://127.0.0.1:${server.port}', 'name', 'pw');
      final source = s.sql("SELECT id FROM source WHERE type = 'xtream'").first['id'] as int;
      s.db.execute('UPDATE item SET catchup_days = 9 WHERE id = ?', ['s$source:l12']);
      await s.refresh(source);
      expect(s.sql('SELECT catchup_days FROM item WHERE id = ?', ['s$source:l12']).first['catchup_days'], 0);
      await s.forgetSource(source);
    });
  });
}

Future<int> _statusAway(String url) => Isolate.run(() async => (await (await HttpClient().getUrl(Uri.parse(url))).close()).statusCode);

extension on Store {
  void toggleProgrammeReminderFor(String id, String guide, int start, String title) => db.execute(
    "INSERT INTO reminder (kind, ref, item_id, title, at) VALUES ('programme', ?, ?, ?, ?)",
    ['$guide|$start', id, title, start - 300],
  );
}
