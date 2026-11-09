import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/match_model.dart';
import 'package:vesper/core/brain/match_parse.dart';
import 'package:vesper/core/data/match_data.dart';
import 'package:vesper/core/db.dart';

import 'match_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('hide scores', () {
    const off = (hide: false, others: false);
    const on = (hide: true, others: true);

    test('nothing that reveals a result survives once a game began', () {
      for (final state in ['in', 'post']) {
        final v = fullMatch().shown(hide: on.hide, hideOthers: on.others, rowState: state);
        expect(v.moments, isEmpty);
        expect(v.stats, isEmpty);
        expect(v.tables, isEmpty);
        expect(v.leaders, isEmpty);
        expect(v.winHome, isEmpty);
        expect(v.standings, isEmpty);
        expect(v.board, isNull);
        expect(v.records, isEmpty);
        expect(v.series, isNull);
        expect(v.hidden, isTrue);
      }
    });

    test('this game leaves form and head to head, and older games stay', () {
      final v = fullMatch().shown(hide: on.hide, hideOthers: on.others, rowState: 'post');
      expect(v.form.single.games.map((g) => g.id), ['78', '77']);
      expect(v.meetings, isEmpty);
    });

    test('lineups stay, because they hold names and no events', () {
      final v = fullMatch().shown(hide: on.hide, hideOthers: on.others, rowState: 'in');
      expect(v.lineups, hasLength(2));
    });

    test('nothing is lost before kickoff or with hiding off', () {
      final pre = parseSummary(soccerReply(state: 'pre'), '500', 'Soccer');
      expect(identical(pre.shown(hide: on.hide, hideOthers: on.others, rowState: 'pre'), pre), isTrue);
      final done = fullMatch();
      expect(identical(done.shown(hide: off.hide, hideOthers: off.others, rowState: 'post'), done), isTrue);
    });

    test('a row still saying pre cannot leak a game the feed says began', () {
      final v = fullMatch().shown(hide: on.hide, hideOthers: on.others, rowState: 'pre');
      expect(v.moments, isEmpty);
      expect(v.hidden, isTrue);
    });

    test('a golf leaderboard goes while hidden and is back when revealed', () {
      const m = MatchData(
        id: '1',
        state: 'in',
        board: Leaderboard(title: 'Leaderboard', rows: [BoardRow(pos: '1', name: 'Ann')]),
      );
      expect(m.shown(hide: on.hide, hideOthers: on.others, rowState: 'in').board, isNull);
      expect(m.shown(hide: false, hideOthers: true, rowState: 'in').board, isNotNull);
    });

    test('qualifying stays hidden on race day, even after revealing the race', () {
      const m = MatchData(
        id: '1',
        state: 'pre',
        board: Leaderboard(title: 'Qualifying result', earlier: true, rows: [BoardRow(pos: '1', name: 'Lewis')]),
      );
      final before = m.shown(hide: on.hide, hideOthers: on.others, rowState: 'pre');
      expect(before.board, isNull);
      expect(before.hidden, isTrue);
      expect(m.shown(hide: false, hideOthers: true, rowState: 'pre').board, isNull);
      expect(m.shown(hide: false, hideOthers: false, rowState: 'pre').board, isNotNull);
    });

    test('a bout hides the records, which change with the result', () {
      const m = MatchData(id: '1', state: 'post', records: {'home': '14-0-0'});
      expect(m.shown(hide: on.hide, hideOthers: on.others, rowState: 'post').records, isEmpty);
    });

    test('rankings stay, since no match changes them on the page', () {
      const m = MatchData(id: '1', ranks: {'Ann': 1});
      expect(m.shown(hide: on.hide, hideOthers: on.others, rowState: 'post').ranks, {'Ann': 1});
    });

    test('nothing to hide raises no notice', () {
      const m = MatchData(id: '1', state: 'post');
      expect(m.shown(hide: on.hide, hideOthers: on.others, rowState: 'post').hidden, isFalse);
    });

    Row0 bout(String id, String state, {String? winner, String? clock}) => {
      'id': id,
      'away': 'A $id',
      'home': 'H $id',
      'state': state,
      'clock': clock,
      'winner': winner,
      'round': 'Flyweight',
      'start_at': 100,
      'away_lines': state == 'pre' ? null : '6,3',
      'home_lines': state == 'pre' ? null : '4,6',
    };

    test('other matches lose winners, sets and clocks while hidden', () {
      final rows = cardRows([bout('1', 'post', winner: 'home', clock: 'Final'), bout('2', 'in', clock: 'Set 2')], here: '9', hide: true);
      expect(rows.map((r) => r.status), ['Finished', 'Live']);
      expect(rows.every((r) => r.winner == null && r.sets == null), isTrue);
    });

    test('other matches show everything when not hidden', () {
      final rows = cardRows([bout('1', 'post', winner: 'home', clock: 'Final'), bout('2', 'pre')], here: '2', hide: false, fights: true);
      expect(rows[0].winner, 'home');
      expect(rows[0].sets, '6-4 3-6');
      expect(rows[0].status, 'Final');
      expect(rows[0].note, 'Flyweight');
      expect(rows[1].startAt, 100);
      expect(rows[1].here, isTrue);
    });
  });
}
