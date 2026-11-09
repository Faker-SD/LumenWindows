import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:vesper/core/data/backup_data.dart';
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/home_data.dart';
import 'package:vesper/core/data/look_data.dart' show providerVodPref;
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/data/title_data.dart';
import 'package:vesper/core/data/watch_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/importer.dart';
import 'package:vesper/core/kids.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/profiles.dart';
import 'package:vesper/ui/look.dart';

/// A database as a v6 build left it, with hand-written rows.
void _oldDatabase(String path) {
  final db = sqlite3.open(path);
  db.execute('''
    CREATE TABLE source (id INTEGER PRIMARY KEY, name TEXT NOT NULL, type TEXT NOT NULL);
    CREATE TABLE category (id INTEGER PRIMARY KEY, source_id INTEGER NOT NULL, kind TEXT NOT NULL, name TEXT NOT NULL, pos INTEGER NOT NULL DEFAULT 0, remote_id TEXT, hidden INTEGER NOT NULL DEFAULT 0);
    CREATE TABLE item (id TEXT PRIMARY KEY, source_id INTEGER NOT NULL, kind TEXT NOT NULL, category_id INTEGER, number INTEGER, name TEXT NOT NULL, title TEXT NOT NULL, quality TEXT, feed TEXT, year INTEGER, rating REAL, added_at INTEGER, seen_at INTEGER NOT NULL, hidden INTEGER NOT NULL DEFAULT 0, custom_name TEXT) WITHOUT ROWID;
    CREATE TABLE star (item_id TEXT PRIMARY KEY, at INTEGER NOT NULL) WITHOUT ROWID;
    CREATE TABLE watched (item_id TEXT PRIMARY KEY, at INTEGER NOT NULL) WITHOUT ROWID;
    CREATE TABLE resume (item_id TEXT PRIMARY KEY, pos_ms INTEGER NOT NULL, len_ms INTEGER, at INTEGER NOT NULL) WITHOUT ROWID;
    CREATE TABLE follow (team TEXT PRIMARY KEY, at INTEGER NOT NULL, remind INTEGER NOT NULL DEFAULT 1, alerts INTEGER NOT NULL DEFAULT 1, record INTEGER NOT NULL DEFAULT 0) WITHOUT ROWID;
    CREATE TABLE feed_vote (team TEXT NOT NULL, item_id TEXT NOT NULL, vote INTEGER NOT NULL, at INTEGER NOT NULL, PRIMARY KEY (team, item_id)) WITHOUT ROWID;
    INSERT INTO source (id, name, type) VALUES (1, 'T', 'file');
    INSERT INTO category (id, source_id, kind, name) VALUES (1, 1, 'live', 'News'), (2, 1, 'live', 'XXX Channels');
    INSERT INTO item (id, source_id, kind, category_id, name, title, seen_at) VALUES ('s1:l1', 1, 'live', 1, 'One', 'One', 1), ('s1:l2', 1, 'live', 1, 'Late Adult Hour', 'Late Adult Hour', 1);
    INSERT INTO star (item_id, at) VALUES ('s1:l1', 11);
    INSERT INTO watched (item_id, at) VALUES ('s1:l1', 12);
    INSERT INTO resume (item_id, pos_ms, len_ms, at) VALUES ('s1:m1', 5000, 9000, 13);
    INSERT INTO follow (team, at, remind, alerts, record) VALUES ('NBA:GS', 14, 0, 1, 1);
    INSERT INTO feed_vote (team, item_id, vote, at) VALUES ('NBA:GS', 's1:l1', 2, 15);
    PRAGMA user_version = 6;
  ''');
  db.close();
}

int _count(Database db, String table) => db.select('SELECT count(*) n FROM $table').first['n'] as int;

/// A store with the score feed off, so nothing reaches for the network.
Store _offline(String path, String dir) {
  final db = openDb(path);
  db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [sportsEnabledPref, '0']);
  db.close();
  return Store(path, dir, dir);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vp');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('migration 7', () {
    late String path;
    setUp(() {
      path = p.join(dir.path, 'v.db');
      _oldDatabase(path);
    });

    test('keeps every row, in a first profile named Main', () {
      final db = openDb(path);
      expect(q(db, 'SELECT name, kids, active FROM profile'), [{'name': 'Main', 'kids': 0, 'active': 1}]);
      expect(q(db, 'SELECT * FROM star'), [{'item_id': 's1:l1', 'at': 11}]);
      expect(q(db, 'SELECT * FROM watched'), [{'item_id': 's1:l1', 'at': 12}]);
      expect(q(db, 'SELECT * FROM resume'), [{'item_id': 's1:m1', 'pos_ms': 5000, 'len_ms': 9000, 'at': 13}]);
      expect(q(db, 'SELECT * FROM follow'), [{'team': 'NBA:GS', 'at': 14, 'remind': 0, 'alerts': 1, 'record': 1}]);
      expect(q(db, 'SELECT * FROM feed_vote'), [{'team': 'NBA:GS', 'item_id': 's1:l1', 'vote': 2, 'at': 15}]);
      db.close();
    });

    test('leaves none of the five tables in the main file, however often it opens', () {
      for (var i = 0; i < 3; i++) {
        openDb(path, profile: i == 1).close();
      }
      final db = sqlite3.open(path);
      final left = db.select('SELECT name FROM sqlite_master').map((r) => r['name']);
      for (final t in personTables) {
        expect(left, isNot(contains(t)));
      }
      db.close();
    });

    test('a crash after the copy repeats it safely', () {
      // Rows already in the profile's file, and still in main, as a crash leaves them.
      final file = profileFile(path, 1);
      Directory(p.dirname(file)).createSync();
      final half = sqlite3.open(file);
      half.execute('CREATE TABLE star (item_id TEXT PRIMARY KEY, at INTEGER NOT NULL) WITHOUT ROWID');
      half.execute("INSERT INTO star VALUES ('s1:l1', 11)");
      half.close();
      final db = openDb(path);
      expect(_count(db, 'star'), 1);
      expect(_count(db, 'watched'), 1);
      db.close();
    });

    test('a brand new database works too', () {
      final db = openDb(p.join(dir.path, 'new.db'));
      expect(db.select('PRAGMA user_version').first.values.first, greaterThanOrEqualTo(7));
      expect(_count(db, 'profile'), 1);
      db.execute("INSERT INTO follow (team, at) VALUES ('NBA:GS', 1)");
      expect(q(db, 'SELECT remind, alerts, record FROM follow'), [{'remind': 1, 'alerts': 1, 'record': 0}]);
      db.close();
    });

    test('marks what is already in the library', () {
      final db = openDb(path);
      expect(q(db, 'SELECT id FROM item WHERE adult = 1').single['id'], 's1:l2');
      expect(q(db, 'SELECT id FROM category WHERE adult = 1').single['id'], 2);
      db.close();
    });
  });

  group('with a store', () {
    late Store s;
    setUp(() {
      s = _offline(p.join(dir.path, 'v.db'), dir.path);
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'T', 'file')");
      s.db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (1, 1, 'live', 'News'), (2, 1, 'live', 'Adult'), (3, 1, 'movie', 'Films'), (4, 1, 'movie', 'XXX'), (5, 1, 'live', 'Late Nights')");
      s.db.execute('''INSERT INTO item (id, source_id, kind, category_id, name, title, feed, number, year, seen_at) VALUES
        ('s1:l1', 1, 'live', 1, 'BBC News', 'BBC News', 'bbc news', 1, NULL, 1),
        ('s1:l2', 1, 'live', 2, 'Channel Nine', 'Channel Nine', 'channel nine', 2, NULL, 1),
        ('s1:l3', 1, 'live', 1, 'Red Light TV', 'Red Light TV', 'red light tv', 3, NULL, 1),
        ('s1:l4', 1, 'live', 5, 'Quiet Night', 'Quiet Night', 'quiet night', 4, NULL, 1),
        ('s1:m1', 1, 'movie', 3, 'Paper Moons', 'Paper Moons', NULL, NULL, NULL, 1),
        ('s1:m2', 1, 'movie', 4, 'After Dark', 'After Dark', NULL, NULL, NULL, 1),
        ('s1:t1', 1, 'series', 3, 'Open Water', 'Open Water', NULL, NULL, NULL, 1),
        ('s1:t2', 1, 'series', 4, 'Late Shift', 'Late Shift', NULL, NULL, NULL, 1)''');
      s.db.execute("INSERT INTO episode (id, show_id, season, number, title) VALUES ('s1:t2#1', 's1:t2', 1, 1, 'One'), ('s1:t1#1', 's1:t1', 1, 1, 'One')");
      s.db.execute("INSERT INTO find (kind, ref, text) SELECT kind, id, title FROM item");
      markAdult(s.db);
    });
    tearDown(() => s.dispose());

    int kidsProfile() {
      s.setPin('1234');
      return s.createProfile('Bea', kids: true)!;
    }

    group('switching', () {
      test('each profile keeps its own data, and what is shared stays shared', () {
        s.toggleStar('s1:l1');
        s.saveResume('s1:m1', 60000, 120000);
        s.toggleFollow('NBA:GS');
        s.voteFeed(['NBA:GS'], 's1:l1', 1);
        s.setPref('accent', 'Green');
        final other = s.createProfile('Sam')!;
        expect(s.switchProfile(other), isTrue);
        for (final t in personTables) {
          expect(_count(s.db, t), 0, reason: t);
        }
        expect(s.pref('accent'), 'Green');
        expect(s.channelTotal(const ChannelView()), greaterThan(0));
        s.toggleStar('s1:l3');
        final main = s.profiles().first.id;
        s.switchProfile(main);
        expect(s.sql('SELECT item_id FROM star').single['item_id'], 's1:l1');
        expect(s.resumeAt('s1:m1'), 60000);
        expect(s.followed, {'NBA:GS'});
      });

      test('tells open screens, and home forgets its rows', () {
        var told = 0;
        s.addListener(() => told++);
        final other = s.createProfile('Sam')!;
        told = 0;
        s.switchProfile(other);
        expect(told, greaterThan(0));
      });

      test('the choice survives a restart', () {
        final other = s.createProfile('Sam')!;
        s.switchProfile(other);
        s.toggleStar('s1:l1');
        final path = s.dbPath;
        s.dispose();
        s = _offline(path, dir.path);
        expect(s.openProfile.name, 'Sam');
        expect(_count(s.db, 'star'), 1);
      });

      test('refuses inside a transaction and stays where it was', () {
        final other = s.createProfile('Sam')!;
        s.db.execute('BEGIN');
        expect(s.switchProfile(other), isFalse);
        s.db.execute('ROLLBACK');
        expect(s.openProfile.name, 'Main');
        s.toggleStar('s1:l1');
      });
    });

    group('managing', () {
      test('rejects empty and repeated names', () {
        expect(s.createProfile('  '), isNull);
        expect(s.createProfile('main'), isNull);
        final id = s.createProfile('Sam')!;
        expect(s.renameProfile(id, 'MAIN'), isFalse);
        expect(s.renameProfile(id, 'Samuel'), isTrue);
      });

      test('deleting removes the data and the file, and never reuses the id', () {
        final id = s.createProfile('Sam')!;
        s.switchProfile(id);
        s.toggleStar('s1:l1');
        s.switchProfile(s.profiles().first.id);
        expect(File(profileFile(s.dbPath, id)).existsSync(), isTrue);
        expect(s.deleteProfile(id), isTrue);
        expect(File(profileFile(s.dbPath, id)).existsSync(), isFalse);
        expect(s.createProfile('Next'), greaterThan(id));
      });

      test('deleting the open profile moves to another', () {
        final id = s.createProfile('Sam')!;
        s.switchProfile(id);
        expect(s.deleteProfile(id), isTrue);
        expect(s.openProfile.name, 'Main');
        s.toggleStar('s1:l1');
      });

      test('the last profile cannot go', () => expect(s.deleteProfile(s.openProfile.id), isFalse));

      test('one ordinary profile always stays', () {
        final kid = kidsProfile();
        final main = s.profiles().first.id;
        expect(s.setProfileKids(main, true), isFalse);
        expect(s.deleteProfile(main), isFalse);
        expect(s.deleteProfile(kid), isTrue);
      });

      test('the launch picker needs more than one profile, and shows once', () {
        expect(s.needsProfilePick, isFalse);
        s.createProfile('Sam');
        expect(s.needsProfilePick, isFalse, reason: 'it is only for launch');
        final path = s.dbPath;
        s.dispose();
        s = _offline(path, dir.path);
        expect(s.needsProfilePick, isTrue);
        s.profilePicked();
        expect(s.needsProfilePick, isFalse);
      });
    });

    group('other parts of the app', () {
      test('removing a source clears it from every profile, not just the open one', () async {
        final other = s.createProfile('Sam')!;
        s.toggleStar('s1:l1');
        s.switchProfile(other);
        s.toggleStar('s1:l1');
        s.toggleStar('s1:l3');
        s.db.execute("INSERT INTO star (item_id, at) VALUES ('s11:l1', 1)");
        s.switchProfile(s.profiles().first.id);
        await s.forgetSource(1);
        expect(_count(s.db, 'star'), 0);
        s.switchProfile(other);
        expect(s.sql('SELECT item_id FROM star').single['item_id'], 's11:l1');
      });

      test('a backup carries the open profile, and no profile or PIN data', () {
        s.toggleStar('s1:l1');
        kidsProfile();
        final text = jsonEncode(buildBackup(s.db));
        final saved = s.sql('SELECT salt, hash FROM kids_lock').single;
        expect(text, isNot(contains(saved['hash'] as String)));
        expect(text, isNot(contains('Bea')));
        expect(jsonDecode(text)['stars'], hasLength(1));
      });

      test('a backup restores into the open profile', () {
        s.toggleStar('s1:l1');
        final text = jsonEncode(buildBackup(s.db));
        final other = s.createProfile('Sam')!;
        s.switchProfile(other);
        expect(applyBackup(s.db, text).error, isNull);
        expect(s.sql('SELECT item_id FROM star').single['item_id'], 's1:l1');
      });

      test('history clears for the open profile only', () {
        s.db.execute("INSERT INTO watched (item_id, at) VALUES ('s1:l1', 1)");
        final other = s.createProfile('Sam')!;
        s.switchProfile(other);
        s.db.execute("INSERT INTO watched (item_id, at) VALUES ('s1:l1', 1)");
        s.clearHistory(HistoryPart.all);
        s.switchProfile(s.profiles().first.id);
        expect(_count(s.db, 'watched'), 1);
      });

      test('the brain ranks with the open profile, also from a reader on another isolate', () {
        s.db.execute("INSERT INTO watched (item_id, at) VALUES ('s1:l1', 9)");
        final r = openReader(s.dbPath);
        expect(q(r, 'SELECT at FROM watched').single['at'], 9);
        expect(() => r.execute("INSERT INTO watched (item_id, at) VALUES ('x', 1)"), throwsA(isA<SqliteException>()));
        r.close();
      });

      test('the size on Storage counts the profile files', () {
        final before = s.databaseBytes;
        File(p.join(p.dirname(s.dbPath), 'profiles', 'extra.bin')).writeAsBytesSync(List.filled(4096, 0));
        expect(s.databaseBytes, greaterThanOrEqualTo(before + 4096));
      });

      test('compacting the guide works with a profile open and keeps its data', () async {
        s.toggleStar('s1:l1');
        await s.clearGuideData();
        expect(_count(s.db, 'star'), 1);
      });
    });

    group('importing', () {
      Future<void> import(String body) async {
        final f = File(p.join(dir.path, 'a.m3u'))..writeAsStringSync(body);
        await runImport(ImportJob(dbPath: s.dbPath, sourceId: 1, type: 'file', url: f.path)).last;
      }

      test('runs beside an attached profile, and does not recreate its tables', () async {
        s.toggleStar('s1:l1');
        await import('#EXTM3U\n#EXTINF:-1 group-title="News",Fresh One\nhttp://x/1.ts\n');
        expect(s.sql("SELECT 1 FROM item WHERE title = 'Fresh One'"), hasLength(1));
        expect(s.sql("SELECT 1 FROM source WHERE id = 1 AND last_error IS NULL"), hasLength(1));
        expect(_count(s.db, 'star'), 1, reason: 'a table recreated in main would hide this row');
        expect(s.db.select("SELECT 1 FROM main.sqlite_master WHERE name = 'star'"), isEmpty);
      });

      test('marks adult rows in the import itself, and new ones are hidden at once', () async {
        kidsProfile();
        final kid = s.profiles().firstWhere((x) => x.kids).id;
        s.switchProfile(kid);
        await import('#EXTM3U\n#EXTINF:-1 group-title="XXX Channels",Plain Name\nhttp://x/1.ts\n#EXTINF:-1 group-title="News",Hot Porn Now\nhttp://x/2.ts\n#EXTINF:-1 group-title="News",Essex Radio\nhttp://x/3.ts\n');
        final shown = s.channelPage(const ChannelView(), limit: 50).map((r) => r['title']);
        expect(shown, ['Essex Radio']);
        expect(s.searchKind('plain', 'live'), isEmpty);
      });

      test('a profile can be deleted during an import, which holds no profile file', () async {
        final id = s.createProfile('Sam')!;
        final going = import('#EXTM3U\n#EXTINF:-1 group-title="News",Fresh One\nhttp://x/1.ts\n');
        expect(s.deleteProfile(id), isTrue);
        await going;
        expect(File(profileFile(s.dbPath, id)).existsSync(), isFalse);
      });
    });

    group('kids filtering', () {
      setUp(() {
        s.setPin('1234');
        s.switchProfile(s.createProfile('Bea', kids: true)!);
      });

      test('an ordinary profile sees everything', () {
        s.relock();
        final kids = s.kidsMode;
        s.checkPin('1234');
        s.switchProfile(s.profiles().first.id);
        expect(kids, isTrue);
        expect(s.kidsMode, isFalse);
        expect(s.channelTotal(const ChannelView()), 4);
        expect(s.mediaTotal('movie'), 2);
      });

      test('Live and Guide lists drop adult names and adult groups', () {
        expect(s.channelTotal(const ChannelView()), 2);
        expect(s.channelPage(const ChannelView(), limit: 50).map((r) => r['id']), ['s1:l1', 's1:l4']);
        expect(s.channels().map((r) => r['id']), ['s1:l1', 's1:l4']);
        expect(s.channelCount(), 2);
        expect(s.isVisible('s1:l2'), isFalse);
      });

      test('group lists drop them too', () {
        expect(s.categories('live').map((r) => r['name']), ['News', 'Late Nights']);
        expect(s.categories('movie').map((r) => r['name']), ['Films']);
        expect(s.cleanupGroups().map((r) => r['name']), isNot(contains('Adult')));
        s.db.execute("UPDATE item SET name = 'Adult Late', title = 'Adult Late' WHERE id = 's1:l4'");
        markAdult(s.db);
        expect(s.categories('live').map((r) => r['name']), ['News'], reason: 'a group left with nothing to show goes too');
      });

      test('Movies and Series follow', () {
        expect(s.mediaPage('movie').map((r) => r['id']), ['s1:m1']);
        expect(s.mediaTotal('movie'), 1);
        expect(s.mediaPage('series').map((r) => r['id']), ['s1:t1']);
        expect(s.media('movie').map((r) => r['id']), ['s1:m1']);
      });

      test('search follows', () {
        expect(s.searchKind('after', 'movie'), isEmpty);
        expect(s.searchKind('paper', 'movie'), hasLength(1));
        expect(s.searchKind('red', 'live'), isEmpty);
        expect(s.search('after'), isEmpty);
        expect(s.searchChannels('channel'), isEmpty);
      });

      test('Home follows, including rows it kept from before', () {
        s.setPref(providerVodPref, '1');
        s.checkPin('1234');
        s.switchProfile(s.profiles().first.id);
        expect(s.recentMedia('movie').map((r) => r['id']), containsAll(['s1:m1', 's1:m2']));
        final grown = s.shelves();
        expect(grown.movies, hasLength(2));
        s.switchProfile(s.profiles().firstWhere((x) => x.kids).id);
        expect(s.shelves().movies.map((r) => r['id']), ['s1:m1']);
      });

      test('continue watching and saved titles follow, even if saved before', () {
        s.db.execute("INSERT INTO star (item_id, at) VALUES ('s1:m2', 1), ('s1:l2', 1)");
        s.db.execute("INSERT INTO watched (item_id, at) VALUES ('s1:l2', 1)");
        s.db.execute("INSERT INTO resume (item_id, pos_ms, len_ms, at) VALUES ('s1:m2', 60000, 100000, 1), ('s1:t2#1', 60000, 100000, 1), ('s1:t1#1', 60000, 100000, 1)");
        expect(s.starred('movie'), isEmpty);
        expect(s.starred('live'), isEmpty);
        expect(s.starredChannels(), isEmpty);
        expect(s.continueWatching().map((c) => c.row['id']), ['s1:t1#1']);
      });

      test('a page opened by id refuses', () {
        expect(s.kidsAllows('s1:m1'), isTrue);
        expect(s.kidsAllows('s1:m2'), isFalse);
      });

      test('the owner can mark any group, and it applies at once', () {
        expect(s.channelTotal(const ChannelView()), 2);
        s.checkPin('1234');
        s.setKidsGroup(5, true);
        s.relock();
        expect(s.channelPage(const ChannelView(), limit: 50).map((r) => r['id']), ['s1:l1']);
      });

      test('a child cannot mark or unmark groups', () {
        s.setKidsGroup(5, true);
        expect(s.sql('SELECT kids_block FROM category WHERE id = 5').single['kids_block'], 0);
      });

      test('restoring hidden channels is not on offer', () {
        s.db.execute("UPDATE item SET hidden = 1 WHERE id = 's1:l1'");
        s.db.execute('UPDATE category SET hidden = 1 WHERE id = 5');
        expect(s.hiddenChannelCount(), 0);
        expect(s.hiddenChannels(limit: 10), isEmpty);
        expect(s.hiddenGroups(), isEmpty);
      });

      test('other feeds and game channels follow', () {
        s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, feed, number, seen_at) VALUES ('s1:l5', 1, 'live', 1, 'BBC News Adult', 'BBC News Adult', 'bbc news', 9, 1)");
        markAdult(s.db);
        expect(s.feeds('s1:l1'), isEmpty);
        expect(s.channelsForGame({'networks': 'bbc news'}).map((r) => r['id']), ['s1:l1']);
      });

      test('the brain never suggests a hidden channel', () {
        final now = nowS();
        s.db.execute('''INSERT INTO game (id, league, home, away, home_short, away_short, state, start_at) VALUES ('g', 'NBA', 'Warriors', 'Lakers', 'GS', 'LAL', 'in', $now)''');
        s.db.execute("UPDATE item SET name = 'Warriors vs Lakers NBA' WHERE id IN ('s1:l1', 's1:l2')");
        final feeds = s.scout.feeds(s.sql("SELECT * FROM game WHERE id = 'g'").single, const []);
        expect(feeds.map((f) => f.id), ['s1:l1']);
      });

      test('clips from a blocked channel are hidden, and shared ones stay', () async {
        s.db.execute("INSERT INTO capture (id, item_id, title, start_at, state) VALUES (1, 's1:l1', 'Fine', 1, 'done'), (2, 's1:l2', 'Not fine', 1, 'done'), (3, 's9:l9', 'Unknown', 1, 'done')");
        s.db.execute("INSERT INTO capture (id, item_id, title, start_at, state) VALUES (4, 's1:l2', 'Soon', 1, 'scheduled'), (5, 's1:l1', 'Later', 1, 'scheduled')");
        expect((await s.clips()).map((c) => c.title), ['Fine']);
        expect(s.pendingCaptures().map((r) => r['title']), ['Later']);
      });
    });

    group('the PIN', () {
      test('is stored salted and hashed, never in plain text', () {
        s.setPin('1234');
        final r = s.sql('SELECT salt, hash FROM kids_lock').single;
        expect('$r', isNot(contains('1234')));
        expect(s.sql('SELECT value FROM pref').map((x) => x['value']), isNot(contains('1234')));
        final first = r['hash'];
        final salt = newPinSalt();
        expect(pinHash('1234', salt), isNot(first), reason: 'a different salt gives a different hash');
        expect(pinHash('1234', r['salt'] as String), first);
      });

      test('must be four digits', () {
        for (final bad in ['123', '12345', 'abcd', '12a4', '']) {
          expect(s.setPin(bad), isFalse, reason: bad);
        }
        expect(s.hasPin, isFalse);
      });

      test('a right PIN answers right', () {
        s.setPin('1234');
        expect(s.checkPin('1234'), PinCheck.right);
        expect(s.checkPin('0000'), PinCheck.wrong);
      });

      test('locks after five wrong tries, for a short while', () {
        s.setPin('1234');
        const t = 1000000;
        for (var i = 0; i < 5; i++) {
          expect(s.checkPin('0000', now: t), PinCheck.wrong);
        }
        expect(s.pinWait(now: t), pinLockS);
        expect(s.checkPin('1234', now: t + 1), PinCheck.locked, reason: 'even the right PIN waits');
        expect(s.checkPin('1234', now: t + pinLockS + 1), PinCheck.right);
        expect(s.pinTriesLeft, pinTries);
      });

      test('after a lockout each further miss locks it again', () {
        s.setPin('1234');
        const t = 1000000;
        for (var i = 0; i < 5; i++) {
          s.checkPin('0000', now: t);
        }
        expect(s.checkPin('0000', now: t + pinLockS + 1), PinCheck.wrong);
        expect(s.pinWait(now: t + pinLockS + 1), pinLockS);
      });

      test('the lockout survives a restart', () {
        s.setPin('1234');
        final t = nowS();
        for (var i = 0; i < 5; i++) {
          s.checkPin('0000', now: t);
        }
        final path = s.dbPath;
        s.dispose();
        s = _offline(path, dir.path);
        expect(s.pinWait(), greaterThan(0));
        expect(s.checkPin('1234'), PinCheck.locked);
      });

      test('a clock wound back cannot stretch the lockout', () {
        s.setPin('1234');
        for (var i = 0; i < 5; i++) {
          s.checkPin('0000', now: 2000000);
        }
        expect(s.pinWait(now: 1000000), pinLockS);
      });

      test('changing it needs the current one, and a wrong guess counts', () {
        s.setPin('1234');
        expect(s.setPin('5678'), isFalse);
        expect(s.setPin('5678', current: '0000'), isFalse);
        expect(s.pinTriesLeft, pinTries - 1);
        expect(s.setPin('5678', current: '1234'), isTrue);
        expect(s.checkPin('5678'), PinCheck.right);
      });

      test('goes when the last Kids profile goes, which is the way back if forgotten', () {
        final kid = kidsProfile();
        expect(s.hasPin, isTrue);
        s.deleteProfile(kid);
        expect(s.hasPin, isFalse);
      });
    });

    group('a locked Kids profile', () {
      late int kid;
      late int main;
      setUp(() {
        main = s.openProfile.id;
        kid = kidsProfile();
      });

      test('a Kids profile needs a PIN to exist', () {
        s.deleteProfile(kid);
        expect(s.hasPin, isFalse);
        expect(s.createProfile('Bea', kids: true), isNull);
        final id = s.createProfile('Bea')!;
        expect(s.setProfileKids(id, true), isFalse);
      });

      test('cannot leave, or change anything about profiles, without the PIN', () {
        s.switchProfile(kid);
        expect(s.kidsLocked, isTrue);
        expect(s.switchProfile(main), isFalse);
        expect(s.openProfile.id, kid);
        expect(s.createProfile('Sneaky'), isNull);
        expect(s.renameProfile(main, 'Sneaky'), isFalse);
        expect(s.deleteProfile(main), isFalse);
        expect(s.setProfileKids(kid, false), isFalse);
        expect(s.setPin('9999', current: '1234'), isFalse);
      });

      test('restarting does not get out', () {
        s.switchProfile(kid);
        final path = s.dbPath;
        s.dispose();
        s = _offline(path, dir.path);
        expect(s.kidsMode, isTrue);
        expect(s.kidsLocked, isTrue);
        expect(s.switchProfile(main), isFalse);
      });

      test('the PIN opens the way, and it shuts again', () {
        s.switchProfile(kid);
        expect(s.checkPin('1234'), PinCheck.right);
        expect(s.kidsLocked, isFalse);
        s.relock();
        expect(s.kidsLocked, isTrue);
        s.checkPin('1234');
        expect(s.switchProfile(main), isTrue);
        s.switchProfile(kid);
        expect(s.kidsLocked, isTrue, reason: 'coming back must not stay unlocked');
      });

      test('the opening runs out on its own', () {
        s.switchProfile(kid);
        expect(s.checkPin('1234', now: nowS() - 3600), PinCheck.right);
        expect(s.kidsLocked, isTrue);
      });
    });

    group('on screen', () {
      Future<void> show(WidgetTester t, Widget child) async {
        t.view.physicalSize = const Size(1200, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: child))));
        await t.pump();
      }

      Future<void> typePin(WidgetTester t, String pin) async {
        await t.enterText(find.byType(TextField).last, pin);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
      }

      testWidgets('one profile shows no profile control at all', (t) async {
        await show(t, const ProfileButton());
        expect(find.byType(Card0), findsNothing);
      });

      testWidgets('two profiles show a letter, which opens the picker', (t) async {
        s.createProfile('Sam');
        await show(t, const ProfileButton());
        expect(find.text('M'), findsOneWidget);
        await t.tap(find.text('Main'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(find.text('Profiles'), findsOneWidget);
        expect(find.text('Sam'), findsOneWidget);
        expect(find.text('New profile'), findsOneWidget);
      });

      testWidgets('Settings stays shut on a Kids profile until the PIN is right', (t) async {
        s.switchProfile(kidsProfile());
        await show(t, const PinGate(child: Text('Secret page')));
        expect(find.text('Secret page'), findsNothing);
        await t.tap(find.text('Enter PIN'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await typePin(t, '0000');
        expect(find.textContaining('4 tries left'), findsOneWidget);
        await typePin(t, '1234');
        await t.pump();
        expect(find.text('Secret page'), findsOneWidget);
      });

      testWidgets('the launch picker asks for the PIN when leaving a Kids profile', (t) async {
        final kid = kidsProfile();
        s.switchProfile(kid);
        await show(t, const ProfileGate());
        await t.tap(find.text('Main'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(find.text('Enter the PIN'), findsOneWidget);
        expect(s.openProfile.id, kid);
        await typePin(t, '1234');
        await t.pump();
        expect(s.openProfile.name, 'Main');
      });

      testWidgets('the launch picker lets a Kids profile carry on without one', (t) async {
        s.switchProfile(kidsProfile());
        expect(s.needsProfilePick, isTrue);
        await show(t, const ProfileGate());
        await t.tap(find.text('Bea'));
        await t.pump();
        expect(find.text('Enter the PIN'), findsNothing);
        expect(s.needsProfilePick, isFalse);
      });
    });

    test('the word list hides whole words and leaves innocent ones', () {
      for (final bad in ['XXX Movies', 'Adult', 'adults only', 'PORN HD', 'Movies 18+', '+18 Channels', 'EROTIC', 'For Adults', 'Sexy Time', 'NSFW', 'x-rated']) {
        expect(looksAdult(bad), isTrue, reason: bad);
      }
      for (final fine in ['Essex Radio', 'Sussex', 'Middlesex Cup', 'BBC News', 'Fox Sports 18', 'Kids Zone', 'Space 1999', 'Under 18s Football', 'Pornic Town', 'Adulting', 'Y18 Final', null]) {
        expect(looksAdult(fine), isFalse, reason: fine);
      }
    });

    test('a name that does not say what it is passes the word list', () {
      // Recorded so nobody reads the filter as more than it is.
      expect(looksAdult('After Dark'), isFalse);
      expect(looksAdult('Canal Privé'), isFalse);
    });
  });
}
