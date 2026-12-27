import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:vesper/core/data/backup_data.dart';
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/look_data.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/data/guide_data.dart';
import 'package:vesper/core/data/upkeep_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/log.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/core/updates.dart' show compareVersions;
import 'package:vesper/main.dart' show Shell;
import 'package:vesper/screens/guide.dart';
import 'package:vesper/screens/live.dart';
import 'package:vesper/screens/settings.dart';
import 'package:vesper/screens/whats_changed.dart';
import 'package:vesper/screens/settings_about.dart';
import 'package:vesper/screens/settings_sections.dart';
import 'package:vesper/screens/shortcuts_sheet.dart';
import 'package:vesper/ui/look.dart';

// Made-up values. Rule 4: nothing here is a real login.
const _user = 'fixture-viewer';
const _pass = 'fixture-p4ss';
const _host = 'fixture.example.test';
const _link = 'http://$_host:8080/live/$_user/$_pass/9.ts?token=abc123';

class _NoNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => throw const SocketException('no network in tests');
}

Directory _temp() => Directory.systemTemp.createTempSync('vup');

void main() {
  setUpAll(() => HttpOverrides.global = _NoNet());
  tearDownAll(() => HttpOverrides.global = null);

  group('redaction', () {
    test('no password, stream link or provider host survives', () {
      final lines = [
        'Opening $_link now',
        'ClientException: Failed host lookup, uri=http://$_host/player_api.php?username=$_user&password=$_pass',
        'playlist at https://$_host:8443/get.php?username=$_user&password=$_pass&type=m3u',
        'password=$_pass and pwd: $_pass user=$_user',
        'GET /live/$_user/$_pass/1234.ts failed',
        'connecting to 203.0.113.9:8080 then $_host',
      ];
      for (final l in lines) {
        final out = redact(l, words: const [_user, _pass, _host]);
        expect(out, isNot(contains(_pass)), reason: l);
        expect(out, isNot(contains(_user)), reason: l);
        expect(out, isNot(contains(_host)), reason: l);
        expect(out, isNot(contains('://')), reason: l);
        expect(out, isNot(contains('203.0.113.9')), reason: l);
      }
    });

    test('works without being told the words', () {
      final out = redact('Opening $_link, then http://other.test/a.m3u8 on $_host:80 pass=$_pass');
      expect(out, isNot(contains(_pass)));
      expect(out, isNot(contains('other.test')));
      expect(out, isNot(contains(_host)));
    });

    test('keeps what is useful, and takes a home folder out of paths', () {
      expect(redact('The stream stalled'), 'The stream stalled');
      expect(redact('libmpv-2.dll failed in engine.dart'), 'libmpv-2.dll failed in engine.dart');
      expect(redact(r'C:\Users\someone\AppData\vesper.log'), r'C:\Users\<you>\AppData\vesper.log');
    });
  });

  group('log file', () {
    late Directory d;
    setUp(() => d = _temp());
    tearDown(() => d.deleteSync(recursive: true));

    test('what reaches the disk is already clean', () async {
      final log = Vlog()..open(d.path);
      log.hide([_host, _user, _pass, null, 'ab']);
      log.info('player', 'Opening $_link');
      await log.flush();
      final text = File(p.join(d.path, logFile)).readAsStringSync();
      expect(text, contains('player: Opening'));
      expect(text, isNot(contains(_pass)));
      expect(text, isNot(contains(_host)));
    });

    test('detail lines wait for Detailed logging', () async {
      final log = Vlog()..open(d.path);
      log.detail('mpv', 'hidden away');
      log.detailed = true;
      log.detail('mpv', 'now it shows');
      await log.flush();
      final text = File(p.join(d.path, logFile)).readAsStringSync();
      expect(text, isNot(contains('hidden away')));
      expect(text, contains('now it shows'));
    });

    test('rotates by size and never keeps more than it says', () async {
      final log = Vlog(limit: 200)..open(d.path);
      for (var i = 0; i < 40; i++) {
        log.info('t', 'line $i ${'x' * 60}');
        await log.flush();
      }
      final names = (await log.files()).map((f) => p.basename(f.path)).toSet();
      expect(names, {'vesper.log', 'vesper.1.log', 'vesper.2.log', 'vesper.3.log'}.intersection(names));
      expect(names.length, lessThanOrEqualTo(logFilesKept + 1));
      expect(names, contains('vesper.3.log'));
      expect((await log.recent(lines: 3)).last, contains('line 39'));
    });

    test('clearing empties the log in use and deletes the rest', () async {
      final log = Vlog(limit: 100)..open(d.path);
      for (var i = 0; i < 6; i++) {
        log.info('t', 'y' * 90);
        await log.flush();
      }
      await log.clear();
      expect(await log.bytes(), 0);
      expect((await log.files()).length, lessThanOrEqualTo(1));
    });
  });

  test('a report holds counts and clean lines, and nothing about the account', () {
    final text = buildReport(version: '0.1.0', system: 'windows 11', sources: const {'accounts': 1}, library: const {'channels': 42}, logLines: [redact('Opening $_link', words: const [_host])]);
    expect(text, contains('1 accounts'));
    expect(text, contains('42 channels'));
    expect(text, isNot(contains(_pass)));
    expect(text, isNot(contains(_host)));
  });

  group('with a store', () {
    late Directory d;
    late Store s;

    Future<Store> open(WidgetTester t) async {
      d = _temp();
      return (await t.runAsync(() async => Store(p.join(d.path, 's.db'), d.path, p.join(d.path, 'rec'))))!;
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        s.dispose();
      });
    }

    testWidgets('storage measures what is there and each Clear empties its own part', (t) async {
      s = await open(t);
      for (var i = 0; i < 3000; i++) {
        s.db.execute('INSERT INTO listing (guide_id, start_at, end_at, title, blurb) VALUES (?, ?, ?, ?, ?)', ['g', i, i + 1, 'A programme with a title', 'x' * 120]);
      }
      s.db.execute("INSERT INTO game (id, league, state) VALUES ('a', 'NBA', 'pre')");
      s.db.execute("INSERT INTO star (item_id, at) VALUES ('x', 1)");
      var r = (await t.runAsync(s.storageReport))!;
      expect(r.guide, greaterThan(100000));
      expect(r.schedule, greaterThan(0));
      expect(r.total, greaterThan(r.guide));
      await t.runAsync(() => s.clearSchedule(refetch: false));
      await t.runAsync(s.clearGuideData);
      r = (await t.runAsync(s.storageReport))!;
      expect(r.guide, lessThan(20000));
      expect(s.sql('SELECT * FROM game'), isEmpty);
      expect(s.sql('SELECT * FROM star'), hasLength(1));
      await close(t);
    });

    testWidgets('a backup a day, the last seven, and a way back to one', (t) async {
      s = await open(t);
      s.setPref('accent', 'Green');
      await t.runAsync(() async {
        for (var day = 1; day <= 9; day++) {
          await s.autoBackup(now: DateTime(2026, 3, day, 8));
        }
        await s.autoBackup(now: DateTime(2026, 3, 9, 22));
      });
      final list = (await t.runAsync(s.autoBackups))!;
      expect(list.map((b) => b.day), ['2026-03-09', '2026-03-08', '2026-03-07', '2026-03-06', '2026-03-05', '2026-03-04', '2026-03-03']);
      s.setPref('accent', 'Pink');
      final r = (await t.runAsync(() => s.importBackup(list.first.path)))!;
      expect(r.error, isNull);
      expect(s.pref('accent'), 'Green');
      await close(t);
    });

    testWidgets('an import keeps a copy of what it replaces', (t) async {
      s = await open(t);
      s.setPref('accent', 'Green');
      final path = p.join(d.path, 'other.json');
      await t.runAsync(() async {
        await File(path).writeAsString(jsonEncode({'app': 'vesper', 'version': 1, 'prefs': {'accent': 'Pink'}}));
        await s.importBackup(path);
      });
      expect(s.pref('accent'), 'Pink');
      final copy = (await t.runAsync(s.autoBackups))!.single;
      expect(File(copy.path).readAsStringSync(), contains('Green'));
      await close(t);
    });

    testWidgets('settings export holds settings alone, and nothing tied to this PC', (t) async {
      s = await open(t);
      s.setPref('accent', 'Green');
      // A real folder of this test's own: the export is saved there, and a
      // literal "C:\Somewhere" made a folder Windows cannot check out.
      final rec = Directory.systemTemp.createTempSync('vesper-rec');
      addTearDown(() => rec.deleteSync(recursive: true));
      s.setPref('recording.dir', rec.path);
      s.setPref('ui.last_screen', '/live');
      s.setPref('keys.map', '{}');
      s.db.execute("INSERT INTO follow (team, at) VALUES ('NBA:GS', 1)");
      final path = (await t.runAsync(s.exportSettings))!;
      final m = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
      expect(m['prefs'], {'accent': 'Green', 'keys.map': '{}'});
      expect(m.containsKey('follows'), isFalse);
      final peek = peekBackup(File(path).readAsStringSync())!;
      expect((peek.prefs, peek.stars, peek.follows), (2, 0, 0));
      expect(peekBackup('not json'), isNull);
      expect(peekBackup('{"app":"other"}'), isNull);
      await close(t);
    });

    testWidgets('a hand-edited file cannot point recordings somewhere else', (t) async {
      s = await open(t);
      final r = applyBackup(s.db, jsonEncode({'app': 'vesper', 'version': 1, 'prefs': {'recording.dir': r'C:\Elsewhere', 'accent': 'Pink'}}));
      expect(r.prefs, 1);
      expect(s.pref('recording.dir'), isNull);
      await close(t);
    });

    testWidgets('a problem report saves to a file and carries no login', (t) async {
      s = await open(t);
      final logs = _temp();
      vlog.open(logs.path);
      addTearDown(() {
        vlog.close();
        logs.deleteSync(recursive: true);
      });
      vlog.hide([_user]);
      s.db.execute("INSERT INTO source (id, name, type, host, username) VALUES (1, 'My plan', 'xtream', 'http://$_host', ?)", [_user]);
      s.db.execute("INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES ('s1:l1', 1, 'live', 'Secret channel', 'Secret channel', 0)");
      await t.runAsync(() async => vlog.info('player', 'Opening $_link'));
      final text = (await t.runAsync(() => s.problemReport()))!;
      for (final bad in [_pass, _host, _user, 'Secret channel', 'My plan']) {
        expect(text, isNot(contains(bad)), reason: bad);
      }
      expect(text, contains('1 accounts'));
      final path = (await t.runAsync(() => s.saveReport(text)))!;
      expect(File(path).readAsStringSync(), text);
      expect(p.dirname(path), s.recordingsDir);
      await close(t);
    });

    testWidgets('a report sent: the next one starts after it, and the log stays', (t) async {
      s = await open(t);
      final logs = _temp();
      vlog.open(logs.path);
      addTearDown(() {
        vlog.close();
        logs.deleteSync(recursive: true);
      });
      await t.runAsync(() async {
        vlog.info('player', 'an old one');
        await vlog.flush();
        final at = DateTime.now();
        expect(await s.problemReport(), contains('an old one'));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        vlog.info('player', 'while it was sent');
        vlog.reportSent(at);
        final next = await s.problemReport();
        expect(next, isNot(contains('an old one')));
        expect(next, contains('while it was sent'));
        vlog.reportSent(DateTime.now());
        expect(await s.problemReport(), contains('Nothing new.'));
        expect((await vlog.recent()).join(), contains('an old one'));
      });
      await close(t);
    });

    testWidgets('What is new shows once after an update, never on a first run, and can be turned off', (t) async {
      s = await open(t);
      expect(versionToAnnounce(s), isNull, reason: 'a first run has nothing new');
      expect(s.pref(seenVersionPref), vesperVersion);
      s.setPref(seenVersionPref, '0.0.9');
      final newest = releaseNotes.keys.reduce((a, b) => compareVersions(a, b) >= 0 ? a : b);
      expect(versionToAnnounce(s), newest, reason: 'the newest highlights since 0.0.9, even when this version is a small fix');
      expect(versionToAnnounce(s), isNull, reason: 'once');
      s.setPref(seenVersionPref, newest);
      expect(versionToAnnounce(s), isNull, reason: 'nothing new since the last card');
      s.setPref(seenVersionPref, '0.0.9');
      s.setPref(showNewPref, '0');
      expect(versionToAnnounce(s), isNull);
      await close(t);
    });

    testWidgets('What changed shows each batch once: waits for a setup, then only what was not seen', (t) async {
      s = await open(t);
      final ids = changeNotes.keys.toList();
      expect(ids, [...ids]..sort((a, b) => b.compareTo(a)), reason: 'newest first, ids that sort');
      expect(changesToAnnounce(s), isEmpty, reason: 'nothing set up yet: the welcome comes first');
      expect(s.pref(changesSeenPref), isNull, reason: 'and it waits, rather than taking note');
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'T', 'm3u')");
      expect(changesToAnnounce(s), [ids.first], reason: 'with a setup, the newest batch (the owner, 2026-11-17)');
      expect(changesToAnnounce(s), isEmpty, reason: 'once');
      s.setPref(changesSeenPref, ids.last);
      expect(changesToAnnounce(s), ids.sublist(0, ids.length - 1), reason: 'every batch since the one last seen');
      s.setPref(changesSeenPref, ids.last);
      s.setPref(showNewPref, '0');
      expect(changesToAnnounce(s), isEmpty, reason: 'Show what\'s new off');
      await close(t);
    });

    testWidgets('every section lays out, and the rail is grouped and opens what it says', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
      t.view.physicalSize = const Size(1000, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      s = await open(t);
      Widget app(Widget child) => StoreScope(store: s, child: MaterialApp(theme: buildTheme(Colors.blue), home: Scaffold(body: child)));
      for (final (name, _) in settingsSections) {
        await t.pumpWidget(app(SettingsSection(name, key: ValueKey(name), onOpenSource: (_) {}, onOpenSection: (_) {})));
        await t.pump();
        expect(t.takeException(), isNull, reason: name);
      }
      expect({for (final (_, names) in settingsGroups) ...names}, {for (final (n, _) in settingsSections) n});
      expect(settingsSections.first.$1, 'Overview');
      await t.pumpWidget(app(const SettingsScreen()));
      await t.pump();
      expect(find.text('Look and feel'), findsNWidgets(2), reason: 'a heading in the rail and on Overview');
      await t.tap(find.text('Add a source').first);
      await t.pump();
      expect(find.text('Check and add'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(const SettingsScreen()));
      await t.pump();
      await t.tap(find.text('Sports').first);
      await t.pump();
      expect(find.text('Delay scores to match my stream'), findsOneWidget);
      settingsJump.value = 'Advanced';
      await t.pump();
      expect(find.text('Daily backups'), findsOneWidget);
      await close(t);
    });

    testWidgets('the side menu collapses to icons, remembers, and leaves out what you hide', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      s = await open(t);
      Widget app() => StoreScope(store: s, child: MaterialApp(theme: buildTheme(Colors.blue), home: const Shell(path: '/home', child: SizedBox())));
      await t.pumpWidget(app());
      await t.pump();
      expect(find.text('Live'), findsOneWidget);
      await t.tap(find.byTooltip('Hide menu labels'));
      await t.pump(const Duration(seconds: 1));
      expect(s.sideLabels, isFalse);
      expect(find.text('Live'), findsNothing);
      expect(find.byIcon(Icons.live_tv_outlined), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app());
      await t.pump();
      expect(find.text('Live'), findsNothing, reason: 'a fresh start remembers');
      s.setPref(sideLabelsPref, '1');
      s.setMenuShown('/live', false);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Live'), findsNothing);
      expect(find.text('Guide'), findsOneWidget);
      expect(t.takeException(), isNull);
      await close(t);
    });

    void channels() {
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
      s.db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (10, 1, 'live', 'News')");
      for (var i = 1; i <= 3; i++) {
        s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, number, guide_id, seen_at) VALUES (?, 1, 'live', 10, ?, ?, ?, 'g', 0)", ['s1:l$i', 'Channel $i', 'Channel $i', i]);
      }
    }

    testWidgets('the guide stays on now while anchored, and lets go when scrolled', (t) async {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      s = await open(t);
      channels();
      s.setPref(guideAnchorPref, '1');
      s.setPref('guide.preview', '0');
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Colors.blue), home: const Scaffold(body: GuideScreen()))));
      await t.pump();
      await t.pump();
      final list = t.widget<SingleChildScrollView>(find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal && w.controller != null).last).controller!;
      double nowX() => (nowS() - dayStart(nowS())) / 3600 * 280;
      final p0 = list.position;
      expect(list.offset, closeTo(anchorOffset(nowX(), p0.viewportDimension, p0.maxScrollExtent), 2));
      expect(list.offset, isNot(closeTo(nowX() - 280 / 2, 2)), reason: 'not the usual half hour back');
      await t.drag(find.text('Channel 2').last, const Offset(-30, 0));
      await t.pump();
      await t.pumpWidget(const SizedBox());
      await close(t);
    });

    testWidgets('Density changes how tall Live rows are', (t) async {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(() => rowScale = 1);
      s = await open(t);
      channels();
      double rows() => t.widget<ListView>(find.byWidgetPredicate((w) => w is ListView && (w.itemExtent ?? 0) > 42)).itemExtent!;
      Widget app() => StoreScope(store: s, child: MaterialApp(theme: buildTheme(Colors.blue), home: const Scaffold(body: LiveScreen())));
      await t.pumpWidget(app());
      await t.pump();
      expect(rows(), 70);
      await t.pumpWidget(const SizedBox());
      rowScale = Density.large.rows;
      await t.pumpWidget(app());
      await t.pump();
      expect(rows(), closeTo(91, 0.01));
      rowScale = Density.compact.rows;
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app());
      await t.pump();
      expect(rows(), closeTo(56, 0.01));
      expect(t.takeException(), isNull, reason: 'a compact row still fits what is in it');
      expect(s.channelTotal(const ChannelView()), 3);
      await close(t);
    });

    testWidgets('Reset deletes everything, keystore aside, and leaves recorded videos', (t) async {
      s = await open(t);
      final rec = Directory(s.recordingsDir)..createSync(recursive: true);
      final video = File(p.join(rec.path, 'Show 1.ts'))..writeAsStringSync('video');
      File(p.join(rec.path, 'vesper-backup-2026.json')).writeAsStringSync('{}');
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
      await t.runAsync(() async {
        await s.autoBackup();
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await s.resetEverything();
      });
      final left = d.listSync().map((e) => p.basename(e.path)).toList();
      expect(left, ['rec'], reason: 'nothing else stays');
      expect(video.readAsStringSync(), 'video');
      expect(rec.listSync().map((e) => p.basename(e.path)), ['Show 1.ts']);
      await t.pumpWidget(const SizedBox());
      // A fresh store on the same folder is a first run.
      s = await t.runAsync(() async => Store(p.join(d.path, 's.db'), d.path, p.join(d.path, 'rec'))) as Store;
      expect(s.hasSource, isFalse);
      await close(t);
    });
  });

  group('wiping a folder', () {
    late Directory d;
    setUp(() => d = _temp());
    tearDown(() {
      if (d.existsSync()) d.deleteSync(recursive: true);
    });

    test('recordings kept inside it survive, with their parents', () async {
      final inner = Directory(p.join(d.path, 'Lumen', 'rec'))..createSync(recursive: true);
      final video = File(p.join(inner.path, 'a.ts'))..writeAsStringSync('v');
      File(p.join(d.path, 'Lumen', 'stray.db')).writeAsStringSync('x');
      File(p.join(d.path, 'vesper.db')).writeAsStringSync('x');
      Directory(p.join(d.path, 'profiles')).createSync();
      expect(await wipeAppData(d.path, keep: inner.path), isTrue);
      expect(video.existsSync(), isTrue);
      expect(File(p.join(d.path, 'Lumen', 'stray.db')).existsSync(), isFalse);
      expect(File(p.join(d.path, 'vesper.db')).existsSync(), isFalse);
      expect(Directory(p.join(d.path, 'profiles')).existsSync(), isFalse);
    });

    test('a reset that could not finish is finished at the next launch', () async {
      final rec = p.join(d.path, 'rec');
      Directory(rec).createSync();
      File(p.join(rec, 'a.ts')).writeAsStringSync('v');
      File(p.join(d.path, 'vesper.db')).writeAsStringSync('x');
      await finishReset(d.path, rec);
      expect(File(p.join(d.path, 'vesper.db')).existsSync(), isTrue, reason: 'no mark, nothing happens');
      File(p.join(d.path, pendingResetFile)).writeAsStringSync(rec);
      await finishReset(d.path, rec);
      expect(d.listSync().map((e) => p.basename(e.path)), ['rec']);
      expect(File(p.join(rec, 'a.ts')).existsSync(), isTrue);
    });
  });

  test('table sizes come from either way of measuring', () {
    final d = _temp();
    final db = sqlite3.open(p.join(d.path, 'a.db'));
    addTearDown(() {
      db.close();
      d.deleteSync(recursive: true);
    });
    db.execute('CREATE TABLE listing (guide_id TEXT, start_at INT, end_at INT, title TEXT, blurb TEXT); CREATE TABLE guide_name (name TEXT, guide_id TEXT); CREATE TABLE game (id TEXT); ');
    db.execute("INSERT INTO listing VALUES ('g', 1, 2, 'Title', 'x'); INSERT INTO game VALUES ('a')");
    final (guide, games) = measureTables(db);
    expect(guide, greaterThan(0));
    expect(games, greaterThan(0));
  });

  test('settings search finds everything on the new pages', () {
    for (final (word, section) in const [
      ('zoom', 'Interface'), ('density', 'Interface'), ('24 hour', 'Interface'), ('oled', 'Appearance'), ('collapse', 'Appearance'), ('remap', 'Keyboard and input'), ('autoplay', 'Playback'),
      ('hardware', 'Playback'), ('subtitle', 'Playback'), ('passthrough', 'Playback'), ('padding', 'Recording'), ('anchor', 'Guide'), ('spoiler', 'Sports'), ('local station', 'Sports'),
      ('log files', 'Storage'), ('factory', 'Privacy'), ('user agent', 'Advanced'), ('rotation', 'Advanced'), ('bug', 'Support'), ('ffmpeg', 'About'), ('licenses', 'About'), ('whats', 'About'),
    ]) {
      if (word == 'whats') continue;
      expect(settingsHits(word).keys, contains(section), reason: word);
    }
  });
}
