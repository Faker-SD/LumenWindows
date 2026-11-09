import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/finder.dart';
import 'package:vesper/core/brain/scores.dart';
import 'package:vesper/core/data/alert_data.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/alerts.dart';
import 'package:vesper/screens/player.dart' show PlayArgs;
import 'package:vesper/ui/look.dart';

const _now = 1000000;

Row0 _game({String id = 'NBA:1', String state = 'in', String? away = '84', String? home = '80', String kind = 'team', String league = 'NBA', String sport = 'Basketball', int start = _now - 3600, String? winner, String? awayLines, String? homeLines}) => {
  'id': id,
  'league': league,
  'sport': sport,
  'kind': kind,
  'home': kind == 'duel' ? 'Jannik Sinner' : 'Los Angeles Lakers',
  'away': kind == 'duel' ? 'Carlos Alcaraz' : 'Golden State Warriors',
  'home_short': kind == 'duel' ? 'J. Sinner' : 'LAL',
  'away_short': kind == 'duel' ? 'C. Alcaraz' : 'GS',
  'home_score': home,
  'away_score': away,
  'home_lines': homeLines,
  'away_lines': awayLines,
  'winner': winner,
  'state': state,
  'clock': state == 'pre' ? '7:30 PM' : (state == 'post' ? 'Final' : '2:13 - 4th'),
  'start_at': start,
};

Feed _feed(String id, int score) => Feed(id, 'Title $id', null, null, score, 'Broadcast on ESPN');

void main() {
  // Answers every HTTP request locally, so Store never reaches the score feed.
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;

  List<String> shown() => [for (final n in s.alertBook.shown) n.title];

  void follow(Row0 g, {int alerts = 1, int remind = 1, int record = 0}) {
    s.db.execute('INSERT INTO follow (team, at, alerts, remind, record) VALUES (?, 0, ?, ?, ?)', [gameKeys(g).first, alerts, remind, record]);
  }

  /// A game already read once this session, sitting at [g].
  void settled(Row0 g) {
    s.storeGames([g]);
    expect(s.alertBook.shown, isEmpty);
  }

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('va');
    s = Store(p.join(dir.path, 'v.db'), dir.path, p.join(dir.path, 'rec'));
  });

  setUp(() {
    for (final t in ['follow', 'reminder', 'capture', 'game', 'pref', 'item', 'source']) {
      s.db.execute('DELETE FROM $t');
    }
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'Test', 'm3u')");
    // Off until turned on; these tests are about what alerts say once they are on.
    s.setAlertsOn(true);
    s.alertBook
      ..seen.clear()
      ..fired.clear()
      ..shown.clear();
  });

  tearDownAll(() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  group('game alerts', () {
    setUp(() => follow(_game()));

    test('the first load of a game stays silent', () {
      s.storeGames([_game(away: '88', home: '84')]);
      expect(shown(), isEmpty);
    });

    test('a game first seen already finished stays silent', () {
      s.storeGames([_game(state: 'post', winner: 'away')]);
      expect(shown(), isEmpty);
    });

    test('a row left by an earlier session announces nothing on the first reply', () {
      s.storeGames([_game(state: 'pre', away: '0', home: '0')]);
      s.alertBook.seen.clear();
      s.storeGames([_game(away: '88', home: '84')]);
      expect(shown(), isEmpty);
    });

    test('a score change names who scored, their score first', () {
      settled(_game(away: '86', home: '84'));
      s.storeGames([_game(away: '88', home: '84')]);
      expect(shown(), ['Warriors scored, 88 to 84']);
      expect(s.alertBook.shown.single.gameId, 'NBA:1');
      expect(s.alertBook.shown.single.detail, '2:13 - 4th');
    });

    test('the home side scoring reads the same way round', () {
      settled(_game(away: '86', home: '84'));
      s.storeGames([_game(away: '86', home: '87')]);
      expect(shown(), ['Lakers scored, 87 to 86']);
    });

    test('both sides moving between replies names neither', () {
      settled(_game(away: '86', home: '84'));
      s.storeGames([_game(away: '88', home: '87')]);
      expect(shown(), ['Warriors at Lakers, 88 to 87']);
    });

    test('a refresh does not fire twice', () {
      settled(_game(away: '86', home: '84'));
      s.storeGames([_game(away: '88', home: '84')]);
      s.storeGames([_game(away: '88', home: '84')]);
      s.alertBook.shown.clear();
      s.storeGames([_game(away: '88', home: '84')]);
      expect(shown(), isEmpty);
    });

    test('an older reply arriving late does not fire the same moment again', () {
      settled(_game(away: '86', home: '84'));
      s.storeGames([_game(away: '88', home: '84')]);
      s.alertBook.shown.clear();
      s.storeGames([_game(away: '86', home: '84')]);
      s.storeGames([_game(away: '88', home: '84')]);
      expect(shown(), isEmpty);
    });

    test('a corrected score says nothing', () {
      settled(_game(away: '88', home: '84'));
      s.storeGames([_game(away: '86', home: '84')]);
      expect(shown(), isEmpty);
    });

    test('a game starting and finishing each raise one note', () {
      settled(_game(state: 'pre', away: '0', home: '0', start: _now));
      s.storeGames([_game(away: '2', home: '0')]);
      expect(shown(), ['Warriors at Lakers has started']);
      s.alertBook.shown.clear();
      s.storeGames([_game(state: 'post', away: '104', home: '99', winner: 'away')]);
      expect(shown(), ['Warriors won, 104 to 99']);
    });

    test('a game postponed before it began is not called finished', () {
      settled(_game(state: 'pre', away: '0', home: '0'));
      s.storeGames([_game(state: 'post', away: '0', home: '0')]);
      expect(shown(), isEmpty);
    });

    test('alerts start off, since the score feed is usually ahead of the stream', () {
      s.db.execute("DELETE FROM pref WHERE name = 'sports.alerts'");
      settled(_game(away: '1', home: '0'));
      s.storeGames([_game(away: '2', home: '0')]);
      expect(s.alertsOn, isFalse);
      expect(shown(), isEmpty);
    });

    test('the alerts switch on a team and the global setting both silence it', () {
      settled(_game(away: '1', home: '0'));
      s.setFollowOption(gameKeys(_game()).first, 'alerts', false);
      s.storeGames([_game(away: '2', home: '0')]);
      expect(shown(), isEmpty);
      s.setFollowOption(gameKeys(_game()).first, 'alerts', true);
      s.storeGames([_game(away: '3', home: '0')]);
      s.alertBook.shown.clear();
      s.setAlertsOn(false);
      s.storeGames([_game(away: '4', home: '0')]);
      expect(shown(), isEmpty);
      s.setAlertsOn(true);
      s.storeGames([_game(away: '4', home: '0')]);
      expect(shown(), isEmpty, reason: 'turning it back on must not replay what it missed');
    });

    test('a game with no followed team is ignored', () {
      final other = {..._game(id: 'NBA:2'), 'away': 'Boston Celtics', 'home': 'Miami Heat', 'away_short': 'BOS', 'home_short': 'MIA'};
      s.storeGames([other]);
      s.storeGames([{...other, 'away_score': '90'}]);
      expect(shown(), isEmpty);
    });

    test('tennis reports a new set, not every game', () {
      final m = _game(id: 'ATP:1', league: 'ATP', sport: 'Tennis', kind: 'duel', away: null, home: null, awayLines: '3', homeLines: '2');
      follow(m);
      settled(m);
      s.storeGames([{...m, 'away_lines': '4'}]);
      expect(shown(), isEmpty);
      s.storeGames([{...m, 'away_lines': '6,0', 'home_lines': '4,0'}]);
      expect(shown(), ['Carlos Alcaraz vs Jannik Sinner, 6-4 0-0']);
    });

    test('a score that is not a plain number never alerts', () {
      settled(_game(away: '120/2', home: '98/1'));
      s.storeGames([_game(away: '124/2', home: '98/1')]);
      expect(shown(), isEmpty);
    });
  });

  group('hide scores', () {
    setUp(() {
      follow(_game());
      s.setHideScores(true);
    });

    test('a score change shows nothing at all', () {
      settled(_game(away: '86', home: '84'));
      s.storeGames([_game(away: '88', home: '84')]);
      expect(shown(), isEmpty);
    });

    test('started and finished show with no score and no winner', () {
      settled(_game(state: 'pre', away: '0', home: '0'));
      s.storeGames([_game(away: '0', home: '0')]);
      expect(shown(), ['Warriors at Lakers has started']);
      s.storeGames([_game(state: 'post', away: '104', home: '99', winner: 'away')]);
      expect(shown(), ['Warriors at Lakers has finished'], reason: 'the same game keeps one note');
      expect(s.alertBook.shown.single.detail, 'NBA');
      expect(s.alertBook.shown.single.spoils, isFalse);
    });
  });

  group('the stack', () {
    AlertNote alert(String t, String game) => AlertNote(t, gameId: game, alert: true);

    test('holds two at most, and a new alert replaces the oldest alert', () {
      s.alertBook
        ..raise(alert('a', '1'))
        ..raise(alert('b', '2'))
        ..raise(alert('c', '3'));
      expect(shown(), ['b', 'c']);
    });

    test('a newer alert for the same game takes its place', () {
      s.alertBook
        ..raise(alert('a', '1'))
        ..raise(alert('b', '2'))
        ..raise(alert('c', '1'));
      expect(shown(), ['c', 'b']);
    });

    test('a reminder waits for room rather than being lost', () {
      s.alertBook
        ..raise(alert('a', '1'))
        ..raise(alert('b', '2'))
        ..raise(AlertNote('show'));
      expect(shown(), ['a', 'b']);
      s.alertBook.dismiss(s.alertBook.shown.first.id);
      expect(shown(), ['b', 'show']);
    });
  });

  group('reminders', () {
    int remind(int at, {String kind = 'programme', String ref = 'g|2000', String? item}) {
      s.db.execute('INSERT INTO reminder (kind, ref, item_id, title, at) VALUES (?, ?, ?, ?, ?)', [kind, ref, item, 'Paper Moons', at]);
      return s.db.lastInsertRowId;
    }

    int done(int id) => s.sql('SELECT done FROM reminder WHERE id = ?', [id]).single['done'] as int;

    test('fire once when due, not before', () {
      s.db.execute("INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES ('s1:one', 1, 'live', 'one', 'Cine One', 0)");
      final id = remind(_now, item: 's1:one');
      s.fireReminders(_now - 1);
      expect(shown(), isEmpty);
      s.fireReminders(_now);
      expect(shown(), ['Paper Moons']);
      expect(s.alertBook.shown.single.itemId, 's1:one');
      expect(s.alertBook.shown.single.detail, 'Cine One');
      expect(done(id), 1);
      s.alertBook.shown.clear();
      s.fireReminders(_now + 30);
      expect(shown(), isEmpty);
    });

    test('a reminder missed while closed shows once if recent, or goes quietly', () {
      final recent = remind(_now - missedForS + 1, ref: 'g|1');
      final old = remind(_now - missedForS, ref: 'g|2');
      s.fireReminders(_now);
      expect(s.alertBook.shown, hasLength(1));
      expect(done(recent), 1);
      expect(done(old), 1);
    });

    test('a programme toggles on and off, and off stays off', () {
      expect(s.programmeReminded('g', 5000), isFalse);
      s.toggleProgrammeReminder('s1:one', 'g', 5000, 'Paper Moons');
      expect(s.programmeReminded('g', 5000), isTrue);
      final r = s.upcomingReminders().single;
      expect(r['at'], 5000 - programmeRemindLeadS);
      expect(reminderStart(r), 5000);
      s.toggleProgrammeReminder('s1:one', 'g', 5000, 'Paper Moons');
      expect(s.programmeReminded('g', 5000), isFalse);
      expect(s.upcomingReminders(), isEmpty);
      s.fireReminders(5000);
      expect(shown(), isEmpty);
      s.toggleProgrammeReminder('s1:one', 'g', 5000, 'Paper Moons');
      expect(s.programmeReminded('g', 5000), isTrue);
    });

    test('a guide id holding a bar still gives back its start', () {
      expect(reminderStart({'kind': 'programme', 'ref': programmeRef('a|b', 77), 'at': 0}), 77);
    });

    group('from followed teams', () {
      final soon = _game(state: 'pre', away: '0', home: '0', start: _now + 3600);

      test('are written ahead, due the lead time before the start', () {
        follow(soon);
        s.storeGames([soon]);
        s.syncGameReminders(_now);
        final r = s.upcomingReminders().single;
        expect(r['title'], 'Warriors at Lakers');
        expect(r['at'], _now + 3600 - gameRemindLeadS);
        expect(reminderStart(r), _now + 3600);
      });

      test('fire once, with the game page behind Watch', () {
        follow(soon);
        s.storeGames([soon]);
        s.syncGameReminders(_now);
        s.fireReminders(_now + 3600 - gameRemindLeadS);
        s.fireReminders(_now + 3600 - gameRemindLeadS + 30);
        s.syncGameReminders(_now + 3600 - gameRemindLeadS + 60);
        s.fireReminders(_now + 3600 - gameRemindLeadS + 90);
        expect(s.alertBook.shown, hasLength(1));
        expect(s.alertBook.shown.single.gameId, soon['id']);
        expect(s.alertBook.shown.single.itemId, isNull);
        expect(s.alertBook.shown.single.startAt, _now + 3600);
      });

      test('a cancelled one is not brought back', () {
        follow(soon);
        s.storeGames([soon]);
        s.syncGameReminders(_now);
        s.cancelReminder(s.upcomingReminders().single['id'] as int);
        s.syncGameReminders(_now + 60);
        expect(s.upcomingReminders(), isEmpty);
      });

      test('turning Remind me off clears the ones ahead', () {
        follow(soon);
        s.storeGames([soon]);
        s.syncGameReminders(_now);
        // setFollowOption syncs against the real clock, so this drives the same steps by hand.
        s.db.execute('UPDATE follow SET remind = 0');
        s.syncGameReminders(_now);
        expect(s.upcomingReminders(), isEmpty);
      });

      test('a team unfollowed after the row was written stays quiet', () {
        follow(soon);
        s.storeGames([soon]);
        s.syncGameReminders(_now);
        s.db.execute('DELETE FROM follow');
        s.fireReminders(_now + 3600 - gameRemindLeadS);
        expect(shown(), isEmpty);
      });

      test('a moved start moves the reminder', () {
        follow(soon);
        s.storeGames([soon]);
        s.syncGameReminders(_now);
        s.storeGames([{...soon, 'start_at': _now + 7200}]);
        s.syncGameReminders(_now);
        expect(s.upcomingReminders().single['at'], _now + 7200 - gameRemindLeadS);
      });
    });
  });

  group('automatic recording', () {
    final near = _game(state: 'pre', away: '0', home: '0', start: _now + 10 * 60);
    final far = _game(state: 'pre', away: '0', home: '0', start: _now + 30 * 60);
    List<Row0> captures() => s.sql('SELECT * FROM capture');

    FeedSearch finds(List<Feed> feeds, {void Function()? onCall}) => (_, games, _) async {
      onCall?.call();
      return {for (final (g, _) in games) g['id'] as String: feeds};
    };

    test('a sure feed is scheduled for the start plus the length of the sport', () async {
      follow(near, record: 1);
      s.storeGames([near]);
      await s.recordPass(now: _now, search: finds([_feed('s1:best', Score.sure), _feed('s1:other', Score.sure)]));
      final c = captures().single;
      expect(c['item_id'], 's1:best');
      expect(c['title'], 'Golden State Warriors at Los Angeles Lakers');
      expect(c['start_at'], near['start_at']);
      expect(c['end_at'], (near['start_at'] as int) + gameLengthS('Basketball'));
      expect(c['state'], 'scheduled');
      expect(s.alertBook.shown.single.title, 'Recording Warriors at Lakers');
      expect(s.alertBook.shown.single.detail, contains('Sure match'));
    });

    test('one point under sure is never recorded unasked', () async {
      follow(near, record: 1);
      s.storeGames([near]);
      await s.recordPass(now: _now, search: finds([_feed('s1:guess', Score.sure - 1)]));
      expect(captures(), isEmpty);
    });

    test('with no sure feed near the start, the note leaves the choice to the user', () async {
      follow(near, record: 1);
      s.storeGames([near]);
      await s.recordPass(now: _now, search: finds([_feed('s1:guess', Score.likely)]));
      final n = s.alertBook.shown.single;
      expect(n.title, 'No sure feed for Warriors at Lakers');
      expect(n.detail, contains('Likely'));
      expect(n.detail, contains('Broadcast on ESPN'));
      expect(n.itemId, 's1:guess');
      expect(n.gameId, near['id']);
      expect(n.pick, isTrue);
    });

    test('with no feed at all there is nothing to Watch, only Pick', () async {
      follow(near, record: 1);
      s.storeGames([near]);
      await s.recordPass(now: _now, search: finds(const []));
      expect(s.alertBook.shown.single.itemId, isNull);
      expect(s.alertBook.shown.single.pick, isTrue);
    });

    test('further from the start it waits, and a later guide can still make it sure', () async {
      follow(far, record: 1);
      s.storeGames([far]);
      await s.recordPass(now: _now, search: finds([_feed('s1:guess', Score.likely)]));
      expect(captures(), isEmpty);
      expect(s.alertBook.shown, isEmpty);
      await s.recordPass(now: _now + 600, search: finds([_feed('s1:best', Score.guideBoth)]));
      expect(captures().single['item_id'], 's1:best');
    });

    test('runs once per game, even after a restart or a cancelled recording', () async {
      follow(near, record: 1);
      s.storeGames([near]);
      var calls = 0;
      final search = finds([_feed('s1:best', Score.sure)], onCall: () => calls++);
      await s.recordPass(now: _now, search: search);
      s.alertBook
        ..seen.clear()
        ..fired.clear();
      s.db.execute('DELETE FROM capture');
      await s.recordPass(now: _now + 60, search: search);
      expect(calls, 1);
      expect(captures(), isEmpty);
    });

    test('the decision never shows as a reminder', () async {
      follow(near, record: 1, remind: 0);
      s.storeGames([near]);
      await s.recordPass(now: _now, search: finds([_feed('s1:best', Score.sure)]));
      expect(s.upcomingReminders(), isEmpty);
    });

    test('only games close to starting are looked at', () async {
      final late = _game(state: 'pre', away: '0', home: '0', start: _now + recordAheadS + 1);
      follow(late, record: 1);
      s.storeGames([late]);
      var calls = 0;
      await s.recordPass(now: _now, search: finds(const [], onCall: () => calls++));
      expect(calls, 0);
    });

    test('teams without Record on, and a turned off score feed, do nothing', () async {
      follow(near);
      s.storeGames([near]);
      var calls = 0;
      await s.recordPass(now: _now, search: finds(const [], onCall: () => calls++));
      s.db.execute('UPDATE follow SET record = 1');
      s.setPref(sportsEnabledPref, '0');
      await s.recordPass(now: _now, search: finds(const [], onCall: () => calls++));
      expect(calls, 0);
    });

    test('the real search reads feeds off the UI isolate', () async {
      s.db.execute(
        "INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES ('s1:ev', 1, 'live', 'NBA: Warriors at Lakers', 'Warriors at Lakers', 0), ('s1:no', 1, 'live', 'Cooking', 'Cooking', 0)",
      );
      final found = await feedsAway(s.dbPath, [(near, gameKeys(near))], 0);
      expect(found[near['id']]!.single.id, 's1:ev');
      expect(found[near['id']]!.single.score, greaterThanOrEqualTo(Score.sure));
    });
  });

  test('the timer checks reminders on every tick', () {
    s.db.execute("INSERT INTO reminder (kind, ref, title, at) VALUES ('programme', 'g|1', 'Paper Moons', ?)", [_now]);
    s.alertTick(1, now: _now);
    expect(shown(), ['Paper Moons']);
  });

  test('the timer writes game reminders on its rare tick only', () {
    final soon = _game(state: 'pre', away: '0', home: '0', start: _now + 3600);
    follow(soon);
    s.storeGames([soon]);
    s.alertTick(1, now: _now);
    expect(s.upcomingReminders(), isEmpty);
    s.alertTick(2, now: _now);
    expect(s.upcomingReminders(), hasLength(1));
  });

  group('the layer', () {
    final opened = <(String, Object?)>[];

    Future<void> mount(WidgetTester t) async {
      opened.clear();
      await t.pumpWidget(
        StoreScope(
          store: s,
          child: MaterialApp(
            theme: buildTheme(accentFrom(null)),
            builder: (_, child) => AlertLayer(open: (path, {extra}) => opened.add((path, extra)), child: child!),
            home: const SizedBox(),
          ),
        ),
      );
    }

    testWidgets('a note fades away by itself and opens nothing', (t) async {
      await mount(t);
      s.alertBook.raise(AlertNote('Warriors scored, 88 to 84', gameId: 'NBA:1', alert: true, spoils: true));
      await t.pump();
      expect(find.text('Warriors scored, 88 to 84'), findsOneWidget);
      await t.pump(const Duration(seconds: 7));
      expect(find.text('Warriors scored, 88 to 84'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      expect(find.text('Warriors scored, 88 to 84'), findsNothing);
      expect(s.alertBook.shown, isEmpty);
      expect(opened, isEmpty);
    });

    testWidgets('Watch on a game opens its page, and only when pressed', (t) async {
      await mount(t);
      s.alertBook.raise(AlertNote('Warriors at Lakers has started', gameId: 'NBA:1 x', alert: true));
      await t.pump();
      expect(opened, isEmpty);
      await t.tap(find.text('Watch'));
      await t.pump();
      expect(opened.single.$1, '/game/NBA%3A1%20x');
      expect(s.alertBook.shown, isEmpty);
    });

    testWidgets('Watch on a programme opens its channel', (t) async {
      await mount(t);
      s.alertBook.raise(AlertNote('Paper Moons', itemId: 's1:one', startAt: _now));
      await t.pump();
      await t.tap(find.text('Watch'));
      await t.pump();
      expect(opened.single.$1, '/play');
      expect((opened.single.$2! as PlayArgs).channel, 's1:one');
    });

    testWidgets('the pick note offers the guess and the list, and Dismiss opens neither', (t) async {
      await mount(t);
      s.alertBook.raise(AlertNote('No sure feed', gameId: 'NBA:1', itemId: 's1:guess', pick: true));
      await t.pump();
      expect(find.text('Pick'), findsOneWidget);
      await t.tap(find.text('Pick'));
      await t.pump();
      expect(opened.single.$1, '/game/NBA%3A1');
      opened.clear();
      s.alertBook.raise(AlertNote('No feed', gameId: 'NBA:1', pick: true));
      await t.pump();
      expect(find.text('Watch'), findsNothing);
      await t.tap(find.text('Dismiss'));
      await t.pump();
      expect(opened, isEmpty);
      expect(s.alertBook.shown, isEmpty);
    });

    testWidgets('a note holding a score goes when Hide scores is turned on', (t) async {
      await mount(t);
      s.alertBook.raise(AlertNote('Warriors scored, 88 to 84', gameId: 'NBA:1', alert: true, spoils: true));
      await t.pump();
      s.setHideScores(true);
      await t.pump();
      expect(find.text('Warriors scored, 88 to 84'), findsNothing);
      s.alertBook.shown.clear();
      await t.pumpWidget(const SizedBox());
    });
  });
}
