import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:vesper/core/data/backup_data.dart';
import 'package:vesper/core/data/play_data.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/sources/failure.dart';
import 'package:vesper/core/data/title_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/settings.dart';
import 'package:vesper/screens/settings_sections.dart';
import 'package:vesper/screens/source_page.dart';
import 'package:vesper/ui/look.dart';

// Made-up values. Rule 4: nothing here is a real login.
const _fakeUser = 'fixture-viewer';
const _fakePass = 'fixture-p4ss';
const _fakeLink = 'http://fixture.test:8080/get.php?username=$_fakeUser&password=$_fakePass&type=m3u_plus';

void main() {
  late Directory dir;
  late Database db;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('vsd');
    db = openDb(p.join(dir.path, 'a.db'));
  });
  tearDown(() {
    db.close();
    dir.deleteSync(recursive: true);
  });

  void addItem(String id, String kind, String title, {String? url, String? guide, String? how}) {
    db.execute("INSERT OR IGNORE INTO source (id, name, type) VALUES (1, 'T', 'm3u')");
    db.execute('INSERT INTO item (id, source_id, kind, name, title, url, guide_id, guide_how, seen_at) VALUES (?, 1, ?, ?, ?, ?, ?, ?, 0)', [id, kind, title, title, url, guide, how]);
  }

  group('pasting a source', () {
    test('an Xtream link is split up so its password never becomes a stored link', () {
      final g = guessSource(_fakeLink);
      expect(g.kind, GuessKind.account);
      expect(g.host, 'http://fixture.test:8080');
      expect(g.username, _fakeUser);
      expect(g.password, _fakePass);
      expect(g.url, isNull);
    });

    test('reads links however they were pasted', () {
      expect(guessSource('  "$_fakeLink"\n').kind, GuessKind.account);
      expect(guessSource(_fakeLink.replaceAll('&', '&amp;')).password, _fakePass);
      expect(guessSource('fixture.test/get.php?USERNAME=a&PASSWORD=b').host, 'http://fixture.test');
      expect(guessSource('http://fixture.test/panel/get.php?username=a&password=b').host, 'http://fixture.test/panel');
      expect(guessSource('https://a:b@fixture.test').kind, GuessKind.account);
      expect(guessSource('https://a:b@fixture.test').host, 'https://fixture.test');
    });

    test('tells playlists, servers and files apart', () {
      expect(guessSource('http://fixture.test/list.m3u').kind, GuessKind.playlist);
      expect(guessSource('fixture.test/list.m3u8').url, 'http://fixture.test/list.m3u8');
      expect(guessSource('http://fixture.test:8080').kind, GuessKind.server);
      expect(guessSource('http://fixture.test:8080/').host, 'http://fixture.test:8080');
      expect(guessSource('fixture.test:8080').kind, GuessKind.server);
      expect(guessSource('192.168.1.20:25461').kind, GuessKind.server);
      expect(guessSource(r'C:\Users\me\My Lists\list.m3u').kind, GuessKind.file);
      expect(guessSource('list.m3u').kind, GuessKind.file);
      expect(guessSource('').kind, GuessKind.empty);
    });

    test('rejects what it cannot use, in plain words', () {
      expect(guessSource('hello there').kind, GuessKind.unknown);
      expect(guessSource('justaword').kind, GuessKind.unknown);
      expect(guessSource('rtmp://fixture.test/live').kind, GuessKind.unknown);
    });

    test('a link with a password and no username is refused, not stored', () {
      final g = guessSource('http://fixture.test/list.m3u?password=$_fakePass');
      expect(g.kind, GuessKind.unknown);
      expect(g.url, isNull);
    });

    test('a server address takes a login afterwards', () {
      final g = guessSource('fixture.test:8080').withLogin(' $_fakeUser ', _fakePass);
      expect(g.kind, GuessKind.account);
      expect(g.username, _fakeUser);
    });
  });

  group('checking a source', () {
    http.Client answer(int code, String body) => MockClient((_) async => http.Response(body, code));

    test('an account reports its expiry and stream limit', () async {
      final at = nowS() + 86400 * 30;
      final c = await checkAccount('http://fixture.test', _fakeUser, _fakePass, client: answer(200, jsonEncode({'user_info': {'auth': 1, 'status': 'Active', 'exp_date': '$at', 'max_connections': '2'}})));
      expect(c.ok, isTrue);
      expect(c.expiresAt, at);
      expect(c.maxStreams, 2);
    });

    test('a wrong password, an expired plan and a dead server read plainly', () async {
      final wrong = await checkAccount('http://fixture.test', _fakeUser, _fakePass, client: answer(200, jsonEncode({'user_info': {'auth': 0}})));
      expect(wrong.message, wrongLogin);
      final old = await checkAccount('http://fixture.test', _fakeUser, _fakePass, client: answer(200, jsonEncode({'user_info': {'auth': 1, 'status': 'Expired', 'exp_date': '1000'}})));
      expect(old.ok, isFalse);
      expect(old.message, contains('expired'));
      final dead = await checkAccount('http://fixture.test', _fakeUser, _fakePass, client: MockClient((r) async => throw http.ClientException('Connection refused', r.url)));
      expect(dead.ok, isFalse);
      expect(dead.message, isNot(contains(_fakePass)));
      expect(dead.message, anyOf(contains('could not reach'), contains('turned the connection away')));
    });

    test('a playlist must look like one', () async {
      expect((await checkPlaylist('http://fixture.test/a.m3u', client: answer(200, '#EXTM3U\n#EXTINF:-1,A\nhttp://x/1.ts'))).ok, isTrue);
      expect((await checkPlaylist('http://fixture.test/a.m3u', client: answer(200, '<html><body>Sign in</body></html>'))).message, contains('web page'));
      expect((await checkPlaylist('http://fixture.test/a.m3u', client: answer(404, ''))).message, contains('Nothing was found'));
      expect((await checkPlaylist('http://fixture.test/a.m3u', client: answer(403, ''))).message, contains('blocked'));
    });

    test('a file must exist and hold a playlist', () async {
      final f = File(p.join(dir.path, 'l.m3u'))..writeAsStringSync('#EXTM3U\n');
      expect((await checkFile(f.path)).ok, isTrue);
      expect((await checkFile(p.join(dir.path, 'gone.m3u'))).ok, isFalse);
    });

    test('error text never carries the URL it failed on', () {
      final raw = 'ClientException with SocketException: Failed host lookup, uri=$_fakeLink';
      expect(plainErrorText(raw), isNot(contains(_fakePass)));
      expect(plainErrorText(raw), isNot(contains('http')));
      expect(plainErrorText('Exception: $_fakeLink'), isNot(contains(_fakePass)));
      expect(plainErrorText('The username or password is wrong.'), 'The username or password is wrong.');
      expect(plainErrorText(replyProblem(503)), replyProblem(503));
    });
  });

  group('backup', () {
    void seedSecrets() {
      db.execute("INSERT INTO source (id, name, type, host, username, url, last_error) VALUES (1, 'T', 'xtream', 'http://fixture.test', ?, ?, ?)", [_fakeUser, _fakeLink, 'failed, uri=$_fakeLink']);
      db.execute('INSERT INTO source_guide (source_id, url) VALUES (1, ?)', [_fakeLink]);
      for (final (name, value) in [
        ('accent', 'Mint'),
        ('source_password', _fakePass),
        ('api_token', _fakePass),
        ('last_link', _fakeLink),
        ('resume_stream', 'http://fixture.test/live/$_fakeUser/$_fakePass/9.ts'),
        ('notes', 'stream at /movie/$_fakeUser/$_fakePass/9.mp4'),
        ('who', _fakeUser),
      ]) {
        db.execute('INSERT INTO pref (name, value) VALUES (?, ?)', [name, value]);
      }
      db.execute("INSERT INTO item (id, source_id, kind, name, title, url, seen_at) VALUES ('s1:l1', 1, 'live', 'One', 'One', ?, 0)", ['http://fixture.test/live/$_fakeUser/$_fakePass/1.ts']);
      db.execute("INSERT INTO star (item_id, at) VALUES ('s1:l1', 5)");
      db.execute("INSERT INTO follow (team, at) VALUES ('NBA:GS', 6)");
    }

    test('no secret can reach the file, whatever the tables hold', () {
      seedSecrets();
      final out = jsonEncode(buildBackup(db));
      expect(out, isNot(contains(_fakePass)));
      expect(out, isNot(contains(_fakeUser)));
      expect(out, isNot(contains('fixture.test')));
      expect(out, isNot(contains('password')));
      expect(out, isNot(contains('://')));
    });

    test('holds only the agreed parts', () {
      seedSecrets();
      final b = buildBackup(db);
      expect(b.keys.toSet(), {'app', 'version', 'exported_at', 'prefs', 'stars', 'follows', 'sports', 'matches'});
      expect(b['prefs'], {'accent': 'Mint'});
      expect((b['stars']! as List).single, {'id': 's1:l1', 'kind': 'live', 'title': 'One', 'at': 5});
      expect((b['follows']! as List).single, {'team': 'NBA:GS', 'at': 6});
    });

    test('a plain title that merely contains a username is kept', () {
      db.execute("INSERT INTO source (id, name, type, username) VALUES (1, 'T', 'xtream', 'sports')");
      db.execute("INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES ('s1:l1', 1, 'live', 'x', 'All sports HD', 0)");
      db.execute("INSERT INTO star (item_id, at) VALUES ('s1:l1', 5)");
      expect(buildBackup(db)['stars'], hasLength(1));
    });

    test('a round trip restores everything', () {
      addItem('s1:l1', 'live', 'One', guide: 'one.tv', how: 'manual');
      addItem('s1:l2', 'live', 'Two', how: 'manual'); // Cleared by hand: stays with no guide.
      addItem('s1:m1', 'movie', 'Film');
      db.execute("INSERT INTO star (item_id, at) VALUES ('s1:m1', 5)");
      db.execute("INSERT INTO follow (team, at) VALUES ('NBA:GS', 6)");
      db.execute("INSERT INTO pref (name, value) VALUES ('accent', 'Mint')");
      final text = jsonEncode(buildBackup(db));
      db.execute('DELETE FROM star');
      db.execute('DELETE FROM follow');
      db.execute('DELETE FROM pref');
      db.execute('UPDATE item SET guide_id = NULL, guide_how = NULL');
      final r = applyBackup(db, text);
      expect(r.error, isNull);
      expect((r.prefs, r.stars, r.follows, r.matches, r.missing), (1, 1, 1, 2, 0));
      expect(q(db, "SELECT guide_id, guide_how FROM item WHERE id = 's1:l1'").first, {'guide_id': 'one.tv', 'guide_how': 'manual'});
      expect(q(db, "SELECT guide_id, guide_how FROM item WHERE id = 's1:l2'").first, {'guide_id': null, 'guide_how': 'manual'});
      expect(q(db, 'SELECT count(*) n FROM star').first['n'], 1);
    });

    test('finds a star by title when the source number differs, and never mis-stars a reused id', () {
      addItem('s1:l9', 'live', 'Other channel');
      addItem('s1:m7', 'movie', 'Film');
      final r = applyBackup(db, jsonEncode({
        'app': 'vesper',
        'version': 1,
        'stars': [
          {'id': 's2:m3', 'kind': 'movie', 'title': 'Film', 'at': 1},
          {'id': 's1:l9', 'kind': 'live', 'title': 'Channel that moved', 'at': 1},
        ],
      }));
      expect(r.stars, 1);
      expect(r.missing, 1);
      expect(q(db, 'SELECT item_id FROM star').single['item_id'], 's1:m7');
    });

    test('a tampered file cannot plant a login', () {
      final r = applyBackup(db, jsonEncode({
        'app': 'vesper',
        'version': 1,
        'prefs': {'accent': 'Sky', 'source_password': _fakePass, 'home': _fakeLink, 'count': 3},
      }));
      expect(r.prefs, 1);
      expect(q(db, 'SELECT name FROM pref').single['name'], 'accent');
    });

    test('refuses other files with a plain message and changes nothing', () {
      expect(applyBackup(db, 'not json').error, contains('not a Vesper backup'));
      expect(applyBackup(db, '{"app":"other","version":1}').error, contains('not a Vesper backup'));
      expect(applyBackup(db, '[1,2]').error, contains('not a Vesper backup'));
      expect(applyBackup(db, '{"app":"vesper","version":99}').error, contains('newer Vesper'));
      expect(q(db, 'SELECT * FROM pref'), isEmpty);
    });
  });

  group('resume and next up', () {
    Row0 ep(int number, {int? pos, int? len, int? at, int done = 0}) => {'id': 'e$number', 'season': 1, 'number': number, 'pos_ms': pos, 'len_ms': len, 'at': at, 'done': done};

    test('credits count as finished, and a few seconds do not count as started', () {
      expect(const Progress(93000, 100000).finished, isTrue);
      expect(const Progress(90000, 100000).finished, isFalse);
      expect(const Progress(0, 0, done: true).finished, isTrue);
      expect(const Progress(5000, 3600000).started, isFalse);
      expect(const Progress(600000, 3600000).started, isTrue);
      expect(const Progress(600000, 3600000).secondsLeft, 3000);
      expect(const Progress(600000, 0).finished, isFalse);
      expect(const Progress(600000, 0).fraction, 0);
    });

    test('no history starts at the first episode', () {
      final up = pickNextUp([ep(1), ep(2)])!;
      expect(up.kind, NextKind.first);
      expect(up.episode['id'], 'e1');
    });

    test('resumes an unfinished episode', () {
      final up = pickNextUp([ep(1, pos: 100000, len: 100000, at: 5), ep(2, pos: 40000, len: 100000, at: 9), ep(3)])!;
      expect(up.kind, NextKind.resume);
      expect(up.episode['id'], 'e2');
      expect(up.progress!.posMs, 40000);
    });

    test('moves on after a finished episode', () {
      final up = pickNextUp([ep(1, pos: 99000, len: 100000, at: 9), ep(2)])!;
      expect(up.kind, NextKind.next);
      expect(up.episode['id'], 'e2');
    });

    test('moves on when finishing left only a watched stamp, as the player does', () {
      final up = pickNextUp([ep(1, at: 9, done: 1), ep(2)])!;
      expect(up.kind, NextKind.next);
      expect(up.episode['id'], 'e2');
    });

    test('the last episode opened decides, not the furthest one', () {
      final up = pickNextUp([ep(1, pos: 20000, len: 100000, at: 9), ep(2, pos: 99000, len: 100000, at: 5), ep(3)])!;
      expect(up.kind, NextKind.resume);
      expect(up.episode['id'], 'e1');
    });

    test('the end of the show offers to start again', () {
      final up = pickNextUp([ep(1, pos: 99000, len: 100000, at: 1), ep(2, pos: 99000, len: 100000, at: 9)])!;
      expect(up.kind, NextKind.again);
      expect(up.episode['id'], 'e1');
    });

    test('an empty show has nothing to pick', () => expect(pickNextUp(const []), isNull));
  });

  group('the keyboard list', () {
    test('matches the shortcuts in the code exactly', () {
      final inCode = <String>{};
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        inCode.addAll(RegExp(r'LogicalKeyboardKey\.(\w+)').allMatches(f.readAsStringSync()).map((m) => m[1]!));
      }
      final listed = {for (final (_, keys) in [...shortcutGroups, ...remoteGroups]) ...keys.expand((k) => k.codes.split(' ').where((c) => c.isNotEmpty))};
      expect(listed, inCode);
    });
  });

  test('the version shown matches pubspec.yaml', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $vesperVersion+'));
  });

  test('settings search finds sections by what is inside them', () {
    expect(settingsHits('telemetry').keys, ['Privacy']);
    expect(settingsHits('stream limit').keys, ['Sources']);
    expect(settingsHits('json').keys, ['Advanced']);
    expect(settingsHits('zzzz'), isEmpty);
    expect(settingsHits('zzzz').length, 0);
    for (final (name, _) in settingsSections) {
      expect(settingsHits(name.toLowerCase()).keys, contains(name));
    }
  });

  group('with a store', () {
    Future<Store> open(WidgetTester t, Directory d) async {
      final s = (await t.runAsync(() async => Store(p.join(d.path, 's.db'), d.path, p.join(d.path, 'rec'))))!;
      s.db.execute("INSERT INTO source (id, name, type, url) VALUES (1, 'Test', 'm3u', 'http://fixture.test/a.m3u')");
      s.db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (10, 1, 'live', 'News'), (11, 1, 'live', 'Sport'), (12, 1, 'movie', 'Films')");
      void item(String id, String kind, String title, {int? cat, int? year, double? rating, int? added, int hidden = 0}) => s.db.execute(
        'INSERT INTO item (id, source_id, kind, category_id, name, title, year, rating, added_at, hidden, seen_at) VALUES (?, 1, ?, ?, ?, ?, ?, ?, ?, ?, 0)',
        [id, kind, cat, title, title, year, rating, added, hidden],
      );
      item('s1:l1', 'live', 'Harbor News', cat: 10);
      item('s1:l2', 'live', 'Harbor Sport', cat: 11);
      item('s1:l3', 'live', 'Harbor Hidden', cat: 10, hidden: 1);
      item('s1:m1', 'movie', 'apple', cat: 12, year: 2001, rating: 0, added: 5);
      item('s1:m2', 'movie', 'Banana', cat: 12, year: 2020, rating: 3, added: 9);
      item('s1:m3', 'movie', 'Cherry', cat: 12, rating: 8, added: 1);
      s.db.execute("INSERT INTO find (kind, ref, text) SELECT kind, id, title FROM item WHERE source_id = 1");
      return s;
    }

    Future<void> close(WidgetTester t, Store s) async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        // The store starts a score refresh when it opens. Let it finish first.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        s.dispose();
      });
    }

    testWidgets('sorts titles, and rating 0 means unrated', (t) async {
      final d = Directory.systemTemp.createTempSync('vss');
      final s = await open(t, d);
      List<Object?> order(String sort) => [for (final r in s.mediaPage('movie', sort: sort)) r['title']];
      expect(order('added'), ['Banana', 'apple', 'Cherry']);
      expect(order('title'), ['apple', 'Banana', 'Cherry']);
      expect(order('year'), ['Banana', 'apple', 'Cherry']);
      expect(order('rating'), ['Cherry', 'Banana', 'apple']);
      await close(t, s);
    });

    testWidgets('hidden groups leave Movies and Search, and come back', (t) async {
      final d = Directory.systemTemp.createTempSync('vss');
      final s = await open(t, d);
      expect(s.searchKind('harbor', 'live').map((r) => r['id']), containsAll(['s1:l1', 's1:l2']));
      expect(s.searchKind('harbor', 'live').map((r) => r['id']), isNot(contains('s1:l3')));
      s.setGroupHidden(11, true);
      expect(s.searchKind('harbor', 'live').map((r) => r['id']), isNot(contains('s1:l2')));
      s.setAllGroupsHidden(1, 'movie', true);
      expect(s.mediaTotal('movie'), 0);
      s.setAllGroupsHidden(1, 'movie', false);
      expect(s.mediaTotal('movie'), 3);
      expect(s.sourceGroups(1, 'live').map((g) => g['n']), [2, 1]);
      await close(t, s);
    });

    testWidgets('title state follows what the player records', (t) async {
      final d = Directory.systemTemp.createTempSync('vss');
      final s = await open(t, d);
      expect(s.progressOf('s1:m1'), isNull);
      s.noteProgress('s1:m1', 600000, 3600000);
      expect(s.progressOf('s1:m1')!.started, isTrue);
      s.noteProgress('s1:m1', 3500000, 3600000);
      expect(s.sql('SELECT * FROM resume'), isEmpty);
      expect(s.progressOf('s1:m1')!.finished, isTrue);

      s.db.execute("INSERT INTO episode (id, show_id, season, number) VALUES ('s1:m2#1', 's1:m2', 1, 1), ('s1:m2#2', 's1:m2', 1, 2)");
      s.noteProgress('s1:m2#1', 95000, 100000);
      var up = pickNextUp(s.episodeRows('s1:m2'))!;
      expect(up.kind, NextKind.next);
      expect(up.episode['id'], 's1:m2#2');
      // A later rewatch of the first episode outranks the old watched stamp.
      s.db.execute("INSERT INTO resume (item_id, pos_ms, len_ms, at) VALUES ('s1:m2#1', 40000, 100000, ?)", [nowS() + 5]);
      up = pickNextUp(s.episodeRows('s1:m2'))!;
      expect(up.kind, NextKind.resume);
      expect(up.episode['id'], 's1:m2#1');
      await close(t, s);
    });

    testWidgets('history clears by kind', (t) async {
      final d = Directory.systemTemp.createTempSync('vss');
      final s = await open(t, d);
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('s1:l1', 1), ('s1:l2', 2)");
      s.db.execute("INSERT INTO resume (item_id, pos_ms, len_ms, at) VALUES ('s1:m1', 1, 2, 3), ('s1:t4#55', 1, 2, 3), ('s1:t4#1x2', 1, 2, 3)");
      expect(s.historyCounts(), {HistoryPart.channels: 2, HistoryPart.movies: 1, HistoryPart.episodes: 2, HistoryPart.all: 5});
      s.clearHistory(HistoryPart.episodes);
      expect(s.historyCounts()[HistoryPart.episodes], 0);
      expect(s.historyCounts()[HistoryPart.movies], 1);
      s.clearHistory(HistoryPart.channels);
      expect(s.historyCounts()[HistoryPart.channels], 0);
      expect(s.historyCounts()[HistoryPart.movies], 1);
      s.clearHistory(HistoryPart.all);
      expect(s.historyCounts()[HistoryPart.all], 0);
      await close(t, s);
    });

    testWidgets('removing a source takes its stars and history with it', (t) async {
      final d = Directory.systemTemp.createTempSync('vss');
      final s = await open(t, d);
      s.db.execute("INSERT INTO star (item_id, at) VALUES ('s1:l1', 1), ('s11:l1', 1)");
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('s1:l1', 1)");
      await t.runAsync(() async {
        // The keystore has no plugin under test, and the rows are gone by then.
        await s.forgetSource(1).catchError((_) {});
      });
      expect(s.sql('SELECT item_id FROM star').single['item_id'], 's11:l1');
      expect(s.sql('SELECT * FROM watched'), isEmpty);
      await close(t, s);
    });

    testWidgets('a check keeps a limit the user set, and fills an empty one', (t) async {
      final d = Directory.systemTemp.createTempSync('vss');
      final s = await open(t, d);
      s.db.execute("INSERT INTO source (id, name, type, host, username) VALUES (2, 'A', 'xtream', 'http://fixture.test', ?)", [_fakeUser]);
      final reply = jsonEncode({'user_info': {'auth': 1, 'status': 'Active', 'exp_date': '${nowS() + 900}', 'max_connections': '3'}});
      http.Client mock() => MockClient((_) async => http.Response(reply, 200));
      await t.runAsync(() => s.checkSource(2, password: _fakePass, client: mock()));
      expect(s.sourceRow(2)!['stream_limit'], 3);
      s.setStreamLimit(2, 1);
      await t.runAsync(() => s.checkSource(2, password: _fakePass, client: mock()));
      expect(s.sourceRow(2)!['stream_limit'], 1);
      expect(s.sourceRow(2)!['expires_at'], isNotNull);
      await close(t, s);
    });

    testWidgets('clearing the guide compacts the file and keeps the rest', (t) async {
      final d = Directory.systemTemp.createTempSync('vss');
      final s = await open(t, d);
      s.db.execute("INSERT INTO listing (guide_id, start_at, end_at, title) VALUES ('a', 1, 2, 'Show')");
      s.db.execute("INSERT INTO star (item_id, at) VALUES ('s1:l1', 1)");
      await t.runAsync(() => s.clearGuideData());
      expect(s.sql('SELECT * FROM listing'), isEmpty);
      expect(s.sql('SELECT * FROM star'), hasLength(1));
      expect(s.sql('SELECT * FROM item'), isNotEmpty);
      expect(s.databaseBytes, greaterThan(0));
      await close(t, s);
    });

    testWidgets('first run survives Home replacing the welcome widget mid-way', (t) async {
      t.view.physicalSize = const Size(916, 816);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final d = Directory.systemTemp.createTempSync('vss');
      final s = await open(t, d);
      await t.runAsync(() async {
        s.db.execute('DELETE FROM source');
        File(p.join(d.path, 'mine.m3u')).writeAsStringSync('#EXTM3U\n#EXTINF:-1 group-title="News",Alpha\nhttp://fixture.test/1.ts\n');
      });
      // Exactly what home.dart does: the welcome goes as soon as a source exists.
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: Builder(builder: (c) => c.store.hasSource ? const Text('Home proper') : const WelcomeFlow())))));
      await t.pump();
      expect(t.takeException(), isNull);
      await t.enterText(find.byType(TextField).first, p.join(d.path, 'mine.m3u'));
      await t.pump();
      expect(find.text('Playlist file on this PC.'), findsOneWidget);
      await t.tap(find.text('Check and add'));
      for (var i = 0; i < 40 && !find.text('Start watching').evaluate().isNotEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump();
      }
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.text('Start watching'), findsOneWidget);
      expect(find.text('Clean up channels'), findsOneWidget);
      expect(s.sourceList().single['name'], 'mine');
      await t.tap(find.text('Start watching'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Home proper'), findsOneWidget);
      await close(t, s);
    });

    testWidgets('a pasted account link shows its login masked and asks nothing more', (t) async {
      final d = Directory.systemTemp.createTempSync('vss');
      final s = await open(t, d);
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: AddSourceForm(onAdded: (_) {})))));
      await t.enterText(find.byType(TextField).first, _fakeLink);
      await t.pump();
      final hint = t.widget<Text>(find.textContaining('Account link: $_fakeUser on fixture.test'));
      expect(hint.data, isNot(contains(_fakePass)));
      expect(t.widget<TextField>(find.byType(TextField).first).obscureText, isTrue);
      expect(find.text('Password'), findsNothing);
      await t.enterText(find.byType(TextField).first, 'fixture.test:8080');
      await t.pump();
      expect(find.text('Password'), findsOneWidget);
      await close(t, s);
    });

    testWidgets('a backup file round-trips through disk, and every section and the source page lay out', (t) async {
      // The smallest window, less the 84 pixel rail. Tall, because lists build lazily.
      t.view.physicalSize = const Size(916, 1700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final d = Directory.systemTemp.createTempSync('vss');
      final s = await open(t, d);
      s.db.execute("INSERT INTO star (item_id, at) VALUES ('s1:m1', 1)");
      final path = (await t.runAsync(() => s.exportBackup()))!;
      expect(File(path).readAsStringSync(), contains('"stars"'));
      expect(p.dirname(path), s.recordingsDir);
      s.db.execute('DELETE FROM star');
      final r = (await t.runAsync(() => s.importBackup(path)))!;
      expect(r.stars, 1);

      Widget app(Widget child) => StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: child)));
      for (final (name, _) in settingsSections) {
        await t.pumpWidget(app(SettingsSection(name, key: ValueKey(name), onOpenSource: (_) {})));
        await t.pump();
        expect(t.takeException(), isNull, reason: name);
      }
      await t.pumpWidget(app(const SettingsScreen()));
      await t.pump();
      expect(find.text('Rename, refresh and remove'), findsNothing);
      await t.enterText(find.byType(TextField).first, 'limit');
      await t.pump();
      expect(find.text('Rename, refresh and remove'), findsOneWidget);
      await t.pumpWidget(app(SourcePage(id: 1, onBack: () {})));
      await t.pump();
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text('Choose groups'));
      await t.tap(find.text('Choose groups'));
      await t.pumpAndSettle();
      expect(find.text('News'), findsOneWidget);
      await close(t, s);
    });
  });
}
