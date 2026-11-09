import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/alert_data.dart';
import 'package:vesper/core/data/capture_data.dart';
import 'package:vesper/core/data/follow_action.dart';
import 'package:vesper/core/data/guide_data.dart';
import 'package:vesper/core/data/play_data.dart';
import 'package:vesper/core/data/watch_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/engine.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/browse.dart';
import 'package:vesper/screens/guide.dart';
import 'package:vesper/ui/look.dart';

const _hour = 3600;

Row0 _game(String id, {int home = 0, int away = 0, String state = 'in', String kind = 'team'}) => {
  'id': id,
  'league': 'NBA',
  'sport': 'Basketball',
  'kind': kind,
  'home': 'Home $id',
  'away': 'Away $id',
  'home_short': 'H$id',
  'away_short': 'A$id',
  'home_score': '$home',
  'away_score': '$away',
  'state': state,
  'start_at': 0,
};

void main() {
  // Answers every HTTP request locally, so Store never reaches the score feed.
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;

  void channel(String id, int number, {String? guide, String feed = 'one', String? quality, int hidden = 0}) {
    s.db.execute(
      "INSERT INTO item (id, source_id, kind, number, name, title, guide_id, feed, quality, hidden, url, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, ?, ?, ?, ?, 0)",
      [id, number, 'Name $id', 'Title $id', guide, feed, quality, hidden, 'http://example.test/$id.ts'],
    );
  }

  void listing(String guide, int start, int end, String title) => s.db.execute('INSERT INTO main.listing (guide_id, start_at, end_at, title) VALUES (?, ?, ?, ?)', [guide, start, end, title]);
  List<Row0> stored() => s.sql('SELECT start_at, end_at FROM main.listing ORDER BY start_at');

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('vw');
    s = Store(p.join(dir.path, 'v.db'), dir.path, p.join(dir.path, 'rec'));
  });

  setUp(() {
    for (final t in ['capture', 'reminder', 'resume', 'watched', 'star', 'item', 'source', 'game', 'main.listing']) {
      s.db.execute('DELETE FROM $t');
    }
    s.db.execute('DELETE FROM pref');
    s.changed();
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'Test', 'm3u')");
  });

  tearDownAll(() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  group('guide time maths', () {
    test('reads like a clock offset', () {
      expect(guideShiftLabel(0), '+00:00');
      expect(guideShiftLabel(90), '+01:30');
      expect(guideShiftLabel(-15), '-00:15');
      expect(guideShiftLabel(720), '+12:00');
      expect(guideShiftLabel(-720), '-12:00');
    });

    test('keeps to whole steps within twelve hours', () {
      expect(snapGuideShift(14), 15);
      expect(snapGuideShift(-22), -15);
      expect(snapGuideShift(9000), 720);
      expect(snapGuideShift(-9000), -720);
    });

    test('a damaged preference reads as no shift or the limit', () {
      expect(guideShiftFrom(null), 0);
      expect(guideShiftFrom('abc'), 0);
      expect(guideShiftFrom('99999'), 720);
    });
  });

  group('guide time everywhere', () {
    late int now;

    // A programme on air now, and the next one, in stored times.
    setUp(() {
      now = nowS();
      channel('s1:la', 1, guide: 'g');
      listing('g', now - _hour, now + _hour, 'First');
      listing('g', now + _hour, now + 2 * _hour, 'Second');
    });

    test('moves listings, details and now and next, and leaves stored rows alone', () {
      final before = stored();
      s.setGuideShift(120);
      expect(s.listings('g', now, now + 5 * _hour).first['start_at'], now + _hour);
      expect(s.programme('g', now + _hour)?['title'], 'First');
      expect(s.programme('g', now - _hour), isNull);
      // Moved two hours later, First has not begun and nothing is on.
      final c = s.channel('s1:la')!;
      expect(c['now_title'], isNull);
      expect(s.onNowTitle('g'), isNull);
      expect(stored(), before);
    });

    test('channel rows agree with the listings they came from', () {
      s.setGuideShift(-30);
      final c = s.channel('s1:la')!;
      expect(c['now_title'], 'First');
      expect(c['now_start'], now - _hour - 1800);
      expect(c['now_end'], now + _hour - 1800);
      expect(c['next_title'], 'Second');
      expect(c['next_start'], now + _hour - 1800);
    });

    test('channel lists see the shift the same way', () {
      s.setGuideShift(-90);
      // First ended half an hour ago, so Second is on.
      expect(s.channels().single['now_title'], 'Second');
    });

    test('repeated changes cannot drift, and the view goes at zero', () {
      final before = stored();
      for (final m in [15, 720, -720, 45, -15, 0]) {
        s.setGuideShift(m);
        expect(s.guideShift, m);
        expect(s.listings('g', 0, now * 2).first['start_at'], now - _hour + m * 60);
      }
      expect(stored(), before);
      expect(s.sql("SELECT 1 FROM sqlite_temp_master WHERE name = 'listing'"), isEmpty);
    });

    test('the day bar follows the shift', () {
      final today = dayStart(now);
      s.db.execute('DELETE FROM main.listing');
      listing('g', today - 3 * _hour, today - 2 * _hour, 'Late show');
      expect(s.guideDays(now).first, dayAfter(today, -1));
      s.setGuideShift(180);
      expect(s.guideDays(now).first, today);
    });

    test('the brain reads guide evidence at the shifted time', () {
      s.db.execute('DELETE FROM main.listing');
      // Stored as over before the game starts, so it counts only once shifted.
      listing('g', now - 3 * _hour, now - _hour, 'Hawks at Heat');
      final g = {..._game('x'), 'home': 'Miami Heat', 'away': 'Atlanta Hawks', 'start_at': now, 'networks': ''};
      expect(s.scout.feeds(g), isEmpty);
      s.setGuideShift(180);
      expect(s.scout.feeds(g).single.why, 'The guide lists this game');
    });

    test('search shows the shifted time', () {
      s.db.execute("INSERT INTO find (kind, ref, text) VALUES ('show', 'Second', 'Second')");
      s.setGuideShift(60);
      final shows = s.scout.ask('second').shows;
      s.db.execute("DELETE FROM find WHERE kind = 'show'");
      expect(shows.single['start_at'], now + 2 * _hour);
    });

    test('a scheduled recording moves with its programme and comes back', () {
      final id = scheduleCapture(s, 's1:la', 'Second', now + _hour, now + 2 * _hour);
      for (final m in [60, 75, -45]) {
        s.setGuideShift(m);
        expect(s.sql('SELECT start_at FROM capture WHERE id = ?', [id]).single['start_at'], now + _hour + m * 60);
      }
      s.setGuideShift(0);
      final r = s.sql('SELECT start_at, end_at FROM capture WHERE id = ?', [id]).single;
      expect(r['start_at'], now + _hour);
      expect(r['end_at'], now + 2 * _hour);
    });

    test('a recording set from a game keeps its time', () {
      final id = scheduleCapture(s, 's1:la', 'Away at Home', now + _hour, now + 3 * _hour);
      s.setGuideShift(60);
      expect(s.sql('SELECT start_at FROM capture WHERE id = ?', [id]).single['start_at'], now + _hour);
    });

    test('programme reminders move, adjacent ones included, and games do not', () {
      s.toggleProgrammeReminder('s1:la', 'g', now + _hour, 'Second');
      s.toggleProgrammeReminder('s1:la', 'g', now + 2 * _hour, 'Third');
      s.db.execute("INSERT INTO reminder (kind, ref, title, at) VALUES ('game', 'NBA:1', 'A game', ?)", [now + 500]);
      s.setGuideShift(60);
      expect(s.programmeReminded('g', now + 2 * _hour), isTrue);
      expect(s.programmeReminded('g', now + 3 * _hour), isTrue);
      expect(s.upcomingReminders().where((r) => r['kind'] == 'programme').map(reminderStart).toList(), [now + 2 * _hour, now + 3 * _hour]);
      expect(s.sql("SELECT at FROM reminder WHERE kind = 'game'").single['at'], now + 500);
      s.setGuideShift(-60);
      expect(s.upcomingReminders().where((r) => r['kind'] == 'programme').map(reminderStart).toList(), [now, now + _hour]);
    });

    test('a preference written by a backup takes effect on the next change', () {
      s.db.execute("INSERT OR REPLACE INTO pref (name, value) VALUES ('guide.shift_min', '60')");
      s.changed();
      expect(s.listings('g', 0, now * 2).first['start_at'], now);
    });
  });

  group('open to last channel', () {
    void watched(String id, int at) => s.db.execute('INSERT OR REPLACE INTO watched (item_id, at) VALUES (?, ?)', [id, at]);

    test('is off by default', () {
      channel('s1:la', 1);
      watched('s1:la', 10);
      expect(s.openLast, isFalse);
      expect(s.startChannel(), isNull);
    });

    test('opens the newest channel, skipping movies', () {
      s.setPref(openLastPref, '1');
      channel('s1:la', 1);
      channel('s1:lb', 2);
      watched('s1:la', 10);
      watched('s1:lb', 20);
      watched('s1:m9', 30);
      expect(s.startChannel(), 's1:lb');
    });

    test('with nothing watched, or nothing left, it stays on Home', () {
      s.setPref(openLastPref, '1');
      expect(s.startChannel(), isNull);
      watched('s1:lgone', 20);
      channel('s1:la', 1);
      watched('s1:la', 10);
      // The last channel has gone, and an older one is not offered in its place.
      expect(s.startChannel(), isNull);
    });

    test('a hidden channel counts as gone', () {
      s.setPref(openLastPref, '1');
      channel('s1:la', 1, hidden: 1);
      watched('s1:la', 10);
      expect(s.startChannel(), isNull);
    });
  });

  group('clips', () {
    int capture(String state, {String? path, int start = 1000, int? end = 1600, int pad = 0}) {
      s.db.execute('INSERT INTO capture (item_id, title, path, start_at, end_at, state, pad_s) VALUES (?, ?, ?, ?, ?, ?, ?)', ['s1:la', 'Show', path, start, end, state, pad]);
      return s.db.lastInsertRowId;
    }

    String file(String name, {int bytes = 10}) {
      final f = File(p.join(dir.path, name))..writeAsBytesSync(List.filled(bytes, 7));
      return f.path;
    }

    test('the resume id', () => expect(clipId(42), 'clip:42'));

    test('a clip plays only when its file is really there', () {
      expect(clipState({'state': 'done', 'path': 'a.ts'}, exists: true, size: 5), ClipState.ready);
      expect(clipState({'state': 'done', 'path': 'a.ts'}, exists: false, size: 0), ClipState.missing);
      expect(clipState({'state': 'done', 'path': 'a.ts'}, exists: true, size: 0), ClipState.missing);
      expect(clipState({'state': 'done', 'path': null}, exists: false, size: 0), ClipState.missing);
      expect(clipState({'state': 'failed', 'path': 'a.ts'}, exists: true, size: 5), ClipState.failed);
    });

    test('a viewing gives the length, and a hand recording runs start to stop', () {
      expect(clipLengthMs({'start_at': 1000, 'end_at': 1600, 'pad_s': 0}, null), 600000);
      expect(clipLengthMs({'start_at': 1000, 'end_at': 1600, 'pad_s': 0}, 5000), 5000);
      expect(clipLengthMs({'start_at': 1000, 'end_at': 1600, 'pad_s': 120}, null), isNull);
      expect(clipLengthMs({'start_at': 1000, 'end_at': null, 'pad_s': 0}, null), isNull);
    });

    test('a missing or failed file cannot be opened', () async {
      final gone = capture('done', path: p.join(dir.path, 'gone.ts'));
      final failed = capture('failed', path: file('failed.ts'));
      expect(await s.clipPlayable(gone), isNull);
      expect(await s.clipPlayable(failed), isNull);
      final list = await s.clips();
      expect(list.map((c) => c.state), containsAll([ClipState.missing, ClipState.failed]));
    });

    test('a saved clip opens as a seekable file with its resume id', () async {
      final path = file('good.ts');
      final id = capture('done', path: path);
      final pl = (await s.clipPlayable(id))!;
      expect(pl.url, path);
      expect(pl.live, isFalse);
      expect(pl.itemId, 'clip:$id');
    });

    test('its place is remembered and reaches the page', () async {
      final id = capture('done', path: file('seen.ts', bytes: 2048));
      s.noteProgress(clipId(id), 30000, 120000);
      expect(s.resumePoint(clipId(id)), 30000);
      final c = (await s.clips()).single;
      expect(c.progress, 0.25);
      expect(c.lengthMs, 120000);
      expect(c.size, 2048);
      expect(c.watched, isFalse);
    });

    test('finishing clears the place and marks it watched', () async {
      final id = capture('done', path: file('done.ts'));
      s.noteProgress(clipId(id), 119000, 120000);
      final c = (await s.clips()).single;
      expect(c.progress, isNull);
      expect(c.watched, isTrue);
    });

    test('delete removes the file, the row and its history', () async {
      final path = file('bye.ts');
      final id = capture('done', path: path);
      s.noteProgress(clipId(id), 30000, 120000);
      expect(await s.deleteClip(id), isTrue);
      expect(File(path).existsSync(), isFalse);
      expect(await s.clips(), isEmpty);
      expect(s.resumePoint(clipId(id)), 0);
    });

    test('delete clears a row whose file has already gone', () async {
      final id = capture('done', path: p.join(dir.path, 'never.ts'));
      expect(await s.deleteClip(id), isTrue);
      expect(await s.clips(), isEmpty);
    });

    test('a running recording cannot be deleted, and sits with what is coming', () async {
      final path = file('live.ts');
      final id = capture('recording', path: path);
      final later = capture('scheduled');
      expect(await s.deleteClip(id), isFalse);
      expect(File(path).existsSync(), isTrue);
      expect(await s.clips(), isEmpty);
      expect(s.pendingCaptures().map((r) => r['id']), [id, later]);
    });
  });

  group('choosing a tile', () {
    final t0 = DateTime(2026, 10, 31, 20);
    DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

    test('the first look only learns the score', () {
      final f = ActionFollow();
      expect(f.step({1: _game('a', home: 50)}, 0, t0), isNull);
    });

    test('a score moves the sound and names the moment', () {
      final f = ActionFollow();
      f.step({0: _game('a'), 1: _game('b')}, 0, t0);
      final m = f.step({0: _game('a'), 1: _game('b', home: 2)}, 0, at(60))!;
      expect(m.slot, 1);
      expect(m.note, contains('scored'));
      expect(m.note, contains('2 to 0'));
    });

    test('the same score is one moment', () {
      final f = ActionFollow();
      f.step({1: _game('b')}, 0, t0);
      expect(f.step({1: _game('b', home: 2)}, 0, at(60)), isNotNull);
      expect(f.step({1: _game('b', home: 2)}, 0, at(200)), isNull);
    });

    test('nothing moves on a correction, a final or a game that has not started', () {
      final f = ActionFollow();
      f.step({1: _game('b', home: 4), 2: _game('c', state: 'pre')}, 0, t0);
      expect(f.step({1: _game('b', home: 2), 2: _game('c', state: 'pre', home: 1)}, 0, at(60)), isNull);
      expect(f.step({1: _game('b', home: 3, state: 'post'), 2: _game('c', state: 'pre')}, 0, at(120)), isNull);
    });

    test('a score that is not a whole number never moves anything', () {
      final f = ActionFollow();
      Row0 cricket(String runs) => {..._game('b'), 'home_score': runs, 'sport': 'Cricket'};
      f.step({1: cricket('120/3')}, 0, t0);
      expect(f.step({1: cricket('124/3')}, 0, at(60)), isNull);
    });

    test('a score on the tile being heard stays there', () {
      final f = ActionFollow();
      f.step({0: _game('a')}, 0, t0);
      expect(f.step({0: _game('a', away: 3)}, 0, at(60))?.slot, 0);
    });

    test('when two tiles score, the closer game gets the sound', () {
      final f = ActionFollow();
      f.step({1: _game('a', home: 40), 2: _game('b', home: 40, away: 38)}, 0, t0);
      expect(f.step({1: _game('a', home: 42), 2: _game('b', home: 42, away: 38)}, 0, at(60))?.slot, 2);
    });

    test('a game on two tiles stays on the one being heard', () {
      final f = ActionFollow();
      f.step({0: _game('a'), 1: _game('a')}, 1, t0);
      expect(f.step({0: _game('a', home: 2), 1: _game('a', home: 2)}, 1, at(60))?.slot, 1);
    });

    test('holds the sound for 60 seconds, then takes what waited', () {
      final f = ActionFollow();
      f.step({1: _game('a'), 2: _game('b')}, 0, t0);
      expect(f.step({1: _game('a', home: 2), 2: _game('b')}, 0, at(10))?.slot, 1);
      expect(f.step({1: _game('a', home: 2), 2: _game('b', home: 3)}, 1, at(30)), isNull);
      expect(f.step({1: _game('a', home: 2), 2: _game('b', home: 3)}, 1, at(69)), isNull);
      expect(f.step({1: _game('a', home: 2), 2: _game('b', home: 3)}, 1, at(70))?.slot, 2);
    });

    test('a moment that waited too long is dropped', () {
      final f = ActionFollow();
      f.step({1: _game('a'), 2: _game('b')}, 0, t0);
      f.step({1: _game('a', home: 2), 2: _game('b')}, 0, at(1));
      f.step({1: _game('a', home: 2), 2: _game('b', home: 3)}, 1, at(30));
      expect(f.step({1: _game('a', home: 2), 2: _game('b', home: 3)}, 1, at(200)), isNull);
    });

    test('a waiting moment finds its game after tiles are swapped', () {
      final f = ActionFollow();
      f.step({1: _game('a'), 2: _game('b')}, 0, t0);
      f.step({1: _game('a', home: 2), 2: _game('b')}, 0, at(1));
      f.step({1: _game('a', home: 2), 2: _game('b', home: 3)}, 1, at(30));
      expect(f.step({2: _game('a', home: 2), 1: _game('b', home: 3)}, 2, at(70))?.slot, 1);
    });

    test('choosing by hand wins for two minutes', () {
      final f = ActionFollow();
      f.step({1: _game('a')}, 0, t0);
      f.manual(at(10));
      expect(f.paused(at(129)), isTrue);
      expect(f.step({1: _game('a', home: 2)}, 0, at(60)), isNull);
      expect(f.step({1: _game('a', home: 2)}, 0, at(129)), isNull);
      expect(f.paused(at(130)), isFalse);
      // Nothing from the pause comes back, and the next score counts as usual.
      expect(f.step({1: _game('a', home: 2)}, 0, at(130)), isNull);
      expect(f.step({1: _game('a', home: 4)}, 0, at(140))?.slot, 1);
    });

    test('choosing by hand also drops what was waiting', () {
      final f = ActionFollow();
      f.step({1: _game('a'), 2: _game('b')}, 0, t0);
      f.step({1: _game('a', home: 2), 2: _game('b')}, 0, at(1));
      f.step({1: _game('a', home: 2), 2: _game('b', home: 3)}, 1, at(30));
      f.manual(at(40));
      expect(f.step({1: _game('a', home: 2), 2: _game('b', home: 3)}, 1, at(161)), isNull);
    });

    test('a tile is looked at only when due', () {
      final now = DateTime(2026, 10, 31, 20);
      final due = tilesDue({'new': null, 'old': now.subtract(followMapEvery), 'recent': now.subtract(const Duration(seconds: 179))}, now);
      expect(due, ['new', 'old']);
    });
  });

  group('finding the game on a tile', () {
    void live(String id, String networks) {
      final g = {..._game(id), 'home': 'Miami Heat', 'away': 'Atlanta Hawks', 'start_at': nowS(), 'networks': networks};
      s.db.execute('INSERT INTO game (id, league, sport, kind, home, away, state, start_at, networks) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)', [id, g['league'], g['sport'], g['kind'], g['home'], g['away'], g['state'], g['start_at'], g['networks']]);
    }

    test('a broadcast channel maps to its game, and any quality of it counts', () {
      channel('s1:la', 1, feed: 'espn', quality: 'hd');
      channel('s1:lb', 2, feed: 'espn', quality: 'fhd');
      channel('s1:lc', 3, feed: 'news');
      live('NBA:1', 'ESPN');
      expect(gamesOnChannels(s.db, ['s1:la', 's1:lb', 's1:lc']), {'s1:la': 'NBA:1', 's1:lb': 'NBA:1'});
    });

    test('a finished game maps to nothing', () {
      channel('s1:la', 1, feed: 'espn');
      live('NBA:1', 'ESPN');
      s.db.execute("UPDATE game SET state = 'post'");
      expect(gamesOnChannels(s.db, ['s1:la']), isEmpty);
    });

    test('a guess below likely is left out', () {
      s.db.execute("INSERT INTO item (id, source_id, kind, number, name, title, seen_at) VALUES ('s1:la', 1, 'live', 1, 'Heat rewind show', 'Heat', 0)");
      s.db.execute("INSERT INTO item (id, source_id, kind, number, name, title, seen_at) VALUES ('s1:lb', 1, 'live', 2, 'NBA Heat game', 'Heat game', 0)");
      live('NBA:1', '');
      expect(gamesOnChannels(s.db, ['s1:la', 's1:lb']), isEmpty);
    });

    test('off the UI isolate it reads guide evidence at the shifted time', () async {
      final now = nowS();
      channel('s1:la', 1, guide: 'g', feed: 'news');
      live('NBA:1', '');
      s.db.execute('UPDATE game SET start_at = ?', [now]);
      // Stored as over before the game starts, so it counts only once shifted.
      listing('g', now - 3 * _hour, now - _hour, 'Hawks at Heat');
      expect(await gamesOnChannelsAway(s.dbPath, ['s1:la']), isEmpty);
      s.setGuideShift(180);
      expect(await gamesOnChannelsAway(s.dbPath, ['s1:la']), {'s1:la': 'NBA:1'});
    });
  });

  group('screens', () {
    Widget host(Widget child) => StoreScope(store: s, child: MaterialApp(theme: buildTheme(accentFrom(null)), home: Scaffold(body: child)));

    testWidgets('the Clips page plays what it can and says plainly what it cannot', (t) async {
      final good = File(p.join(dir.path, 'page.ts'))..writeAsBytesSync(List.filled(2048, 7));
      void add(String title, String state, String? path) => s.db.execute('INSERT INTO capture (item_id, title, path, start_at, end_at, state) VALUES (?, ?, ?, 1000, 1600, ?)', ['s1:la', title, path, state]);
      add('Good one', 'done', good.path);
      add('Gone one', 'done', p.join(dir.path, 'nothing.ts'));
      add('Bad one', 'failed', null);
      add('Coming up', 'scheduled', null);
      await t.pumpWidget(host(const CapturesScreen()));
      // One real file check per row, each finishing on a later pump.
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
      expect(find.text('Good one'), findsOneWidget);
      expect(find.textContaining('10 min'), findsOneWidget);
      expect(find.textContaining('2 KB'), findsOneWidget);
      expect(find.textContaining('The file is missing'), findsOneWidget);
      expect(find.textContaining('Recording failed'), findsOneWidget);
      expect(find.text('Coming up'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.byTooltip('Show in folder'), findsOneWidget);
      expect(find.byTooltip('Delete'), findsNWidgets(3));
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    });

    testWidgets('delete asks first', (t) async {
      final f = File(p.join(dir.path, 'ask.ts'))..writeAsBytesSync(List.filled(10, 7));
      s.db.execute("INSERT INTO capture (item_id, title, path, start_at, end_at, state) VALUES ('s1:la', 'Keep me', ?, 1000, 1600, 'done')", [f.path]);
      await t.pumpWidget(host(const CapturesScreen()));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
      await t.tap(find.byTooltip('Delete'));
      await t.pumpAndSettle();
      expect(find.text('Delete Keep me?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(f.existsSync(), isTrue);
      expect(s.sql('SELECT 1 FROM capture'), isNotEmpty);
    });

    testWidgets('the Guide time keys step by a quarter hour', (t) async {
      await t.pumpWidget(host(const Center(child: GuideShiftKeys())));
      expect(find.text('+00:00'), findsOneWidget);
      await t.tap(find.byTooltip('15 minutes later'));
      await t.pump();
      expect(find.text('+00:15'), findsOneWidget);
      await t.tap(find.byTooltip('15 minutes earlier'));
      await t.pump();
      await t.tap(find.byTooltip('15 minutes earlier'));
      await t.pump();
      expect(find.text('-00:15'), findsOneWidget);
      s.setGuideShift(-720);
      await t.pump();
      expect(t.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.remove_rounded)).onPressed, isNull);
      s.setGuideShift(0);
    });
  });

  group('masters read ahead', () {
    const url = 'http://example.test/a.m3u8';
    final master = HlsMaster(const [HlsVariant('http://example.test/1.m3u8', 1, 720, null, true)], const {}, false);

    test('a read after a warm costs no second request', () async {
      var asked = 0;
      final c = MasterCache(fetch: (_) async {
        asked++;
        return master;
      });
      c.warm(url);
      expect(await c.read(url), master);
      expect(asked, 1);
    });

    test('a read joins a warm still on its way', () async {
      var asked = 0;
      final reply = Completer<HlsMaster?>();
      final c = MasterCache(fetch: (_) {
        asked++;
        return reply.future;
      });
      c.warm(url);
      final got = c.read(url);
      reply.complete(master);
      expect(await got, master);
      expect(asked, 1);
    });

    test('a playlist that is not a master is remembered too', () async {
      var asked = 0;
      final c = MasterCache(fetch: (_) async {
        asked++;
        return null;
      });
      c.warm(url);
      expect(await c.read(url), isNull);
      expect(asked, 1);
    });

    test('a reconnect never uses a held reply', () async {
      var asked = 0;
      final c = MasterCache(fetch: (_) async {
        asked++;
        return master;
      });
      c.warm(url);
      await c.read(url, fresh: true);
      expect(asked, 2);
      // The fresh read also spent what was held.
      await c.read(url);
      expect(asked, 3);
    });

    test('a held reply goes stale, and is used only once', () async {
      var asked = 0;
      var now = DateTime(2026);
      final c = MasterCache(
        fetch: (_) async {
          asked++;
          return master;
        },
        clock: () => now,
      );
      c.warm(url);
      now = now.add(const Duration(seconds: 46));
      await c.read(url);
      expect(asked, 2);
      c.warm(url);
      await c.read(url);
      await c.read(url);
      expect(asked, 4);
    });

    test('holds only a few at a time', () async {
      var asked = 0;
      final c = MasterCache(fetch: (_) async {
        asked++;
        return master;
      });
      for (var i = 0; i < 9; i++) {
        c.warm('http://example.test/$i.m3u8');
      }
      expect(asked, 4);
    });
  });
}
