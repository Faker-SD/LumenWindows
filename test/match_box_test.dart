import 'dart:convert';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/match_model.dart';
import 'package:vesper/core/brain/match_parse.dart';

import 'match_box_fixture.dart';

void main() {
  group('basketball', () {
    final m = parseSummary(basketballReply(), '1', 'Basketball');

    test('a box score per team, starters first, then the bench, then who sat', () {
      final away = m.box.where((t) => t.side == 'away').single;
      expect(away.split, isTrue);
      expect(away.columns, ['MIN', 'PTS', 'REB', 'AST', 'FG', '3PT', 'FT', 'STL', 'BLK', 'TO', 'PF', '+/-']);
      expect(away.rows.map((r) => r.name), ['A. Star', 'B. Bench', 'C. Sit']);
      expect(away.rows.first.values.take(4), ['38', '34', '9', '7']);
      expect(away.rows.first.position, 'F');
      expect(away.rows[1].values.last, '-2');
      expect(away.rows.last.note, "Coach's decision");
      expect(away.rows.last.values, isEmpty);
      expect(away.totals?.take(2), ['', '120']);
      expect(m.box.where((t) => t.side == 'home').single.rows.single.name, 'H. Home');
    });

    test('team stats side by side, with turnovers marked the other way', () {
      expect(m.stats.map((s) => s.label), [
        'Field goals',
        'Field goal %',
        'Three point %',
        'Free throw %',
        'Rebounds',
        'Assists',
        'Turnovers',
        'Steals',
        'Blocks',
        'Points in the paint',
        'Fast break points',
      ]);
      final turnovers = m.stats.firstWhere((s) => s.label == 'Turnovers');
      expect(turnovers.fewer, isTrue);
      expect(turnovers.away, '12');
      expect(m.stats.firstWhere((s) => s.label == 'Assists').fewer, isFalse);
    });

    test('the score by quarter names its overtime and adds the total', () {
      final line = m.line!;
      expect(line.title, 'Scoring by quarter');
      expect(line.heads, ['1', '2', '3', '4', 'OT']);
      expect(line.totalHeads, ['T']);
      expect(line.rows.map((r) => r.side), ['away', 'home']);
      expect(line.rows.first.team, 'LAL');
      expect(line.rows.first.periods, ['30', '25', '28', '27', '10']);
      expect(line.rows.first.totals, ['120']);
      expect(line.rows.last.totals, ['118']);
    });

    test('game leaders come from the same reply', () {
      expect(m.leaders.map((l) => (l.side, l.category, l.value)), [('away', 'Points', '34 PTS'), ('home', 'Points', '22 PTS')]);
    });

    test('before tip off there is no box score or line', () {
      final pre = parseSummary(basketballReply(state: 'pre'), '1', 'Basketball');
      expect(pre.box, isEmpty);
      expect(pre.line, isNull);
    });

    test('a big reply read in another isolate brings the box score back whole', () async {
      final body = basketballReply();
      final got = await Isolate.run(() => readMatch('Basketball', body, '1'));
      expect(got?.box, hasLength(2));
      expect(got?.line?.heads, hasLength(5));
    });
  });

  group('american football', () {
    final m = parseSummary(footballReply(), '1', 'Football');

    test('team stats in the order a football page reads them', () {
      expect(m.stats.map((s) => s.label), ['Total yards', 'Passing yards', 'Rushing yards', 'Turnovers', 'Time of possession', 'Third downs']);
      final time = m.stats.firstWhere((s) => s.label == 'Time of possession');
      expect(time.awayShare, closeTo(1930 / 3600, 0.001), reason: 'minutes and seconds compare as time');
      expect(m.stats.firstWhere((s) => s.label == 'Turnovers').fewer, isTrue);
    });

    test('scoring plays carry their quarter for a summary by quarter', () {
      expect(m.momentsTitle, 'Scoring summary');
      expect(m.moments.map((x) => x.period), ['1st quarter', '2nd quarter', '2nd quarter']);
      expect(m.moments.first.clock, '10:23');
      expect(m.moments.first.when, 'Q1 10:23', reason: 'the flat timeline reads as before');
    });

    test('passing keeps its columns, and groups not listed stay out', () {
      final t = m.box.single;
      expect(t.title, 'Passing');
      expect(t.columns, ['C/ATT', 'YDS', 'TD', 'INT', 'SACKS', 'QBR', 'RTG']);
      expect(t.rows.single.values.first, '20/30');
      expect(t.split, isFalse);
    });

    test('the line score has four quarters and a total', () {
      expect(m.line?.title, 'Scoring by quarter');
      expect(m.line?.heads, ['1', '2', '3', '4']);
      expect(m.line?.rows.map((r) => r.totals.single), ['17', '20']);
    });
  });

  group('hockey', () {
    final m = parseSummary(hockeyReply(), '1', 'Hockey');

    test('shots, saves, power plays, faceoffs and hits', () {
      expect(m.stats.map((s) => s.label), ['Shots', 'Saves', 'Power plays', 'Faceoffs won', 'Faceoff %', 'Hits']);
      final pp = m.stats.firstWhere((s) => s.label == 'Power plays');
      expect((pp.away, pp.home), ('1/4', '0/3'));
      final saves = m.stats[1];
      expect((saves.away, saves.home), ('23', '27'));
    });

    test('skaters and goalies, with shots under whichever name the reply uses', () {
      expect(m.box.map((t) => t.title).toSet(), {'Forwards', 'Goalies'});
      expect(m.box.firstWhere((t) => t.title == 'Forwards').columns, ['G', 'A', 'S', '+/-', 'TOI', 'HT', 'BS', 'PIM']);
      expect(m.box.firstWhere((t) => t.title == 'Goalies').columns, ['SV', 'SA', 'GA', 'SV%', 'TOI']);
    });

    test('goals read period by period, overtime by name', () {
      expect(m.moments.map((x) => x.period), ['1st period', '2nd period', 'Overtime']);
      expect(m.line?.title, 'Scoring by period');
      expect(m.line?.heads, ['1', '2', '3', 'OT']);
    });
  });

  group('baseball', () {
    final m = parseSummary(baseballReply(), '1', 'Baseball');

    test('a line score of innings with runs, hits and errors', () {
      final line = m.line!;
      expect(line.title, 'Scoring by inning');
      expect(line.heads, [for (var i = 1; i <= 9; i++) '$i']);
      expect(line.totalHeads, ['R', 'H', 'E']);
      expect(line.rows.first.totals, ['3', '7', '1']);
      expect(line.rows.last.totals, ['5', '10', '0']);
      expect(line.rows.last.periods.last, '', reason: 'the home side did not bat in the 9th');
    });

    test('batting keeps the batting order and pitching its own columns', () {
      final bat = m.box.firstWhere((t) => t.title == 'Batting');
      expect(bat.rows.map((r) => r.name), ['Z. Lead', 'A. Second']);
      expect(bat.columns, ['AB', 'R', 'H', 'RBI', 'HR', 'BB', 'K', 'AVG']);
      expect(bat.split, isFalse);
      final pitch = m.box.firstWhere((t) => t.title == 'Pitching');
      expect(pitch.columns, ['IP', 'H', 'R', 'ER', 'BB', 'K', 'HR', 'PC-ST', 'ERA']);
      expect(pitch.rows.single.values.first, '7.0');
    });

    test('hits and errors also show as team stats, errors marked the other way', () {
      final errors = m.stats.firstWhere((s) => s.label == 'Errors');
      expect(errors.fewer, isTrue);
      expect(m.stats.map((s) => s.label), ['Hits', 'Errors']);
    });
  });

  group('other sports', () {
    test('a sport with no list shows what the reply has, its first columns', () {
      final body = jsonEncode({
        'header': lineHeader('post', away: [10, 7], home: [3, 12]),
        'boxscore': {
          'players': [
            players('2', [
              {
                'name': 'general',
                'text': 'General',
                'labels': ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J'],
                'athletes': [athlete('R. Player', ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10'])],
              },
            ]),
          ],
        },
      });
      final m = parseSummary(body, '1', 'Rugby');
      expect(m.line?.heads, ['1', '2']);
      expect(m.line?.totalHeads, ['T']);
      expect(m.box.single.title, 'General');
      expect(m.box.single.columns, ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H']);
    });

    test('nothing in the reply means nothing to show', () {
      final m = parseSummary(jsonEncode({'header': lineHeader('post')}), '1', 'Volleyball');
      expect(m.line, isNull);
      expect(m.box, isEmpty);
      expect(m.isEmpty, isTrue);
    });

    test('a line with a period it cannot read is left out rather than guessed', () {
      final head = lineHeader('in', away: [1, 2], home: [3, 4]);
      final comps = ((head['competitions'] as List).first as Map)['competitors'] as List;
      ((comps.first as Map)['linescores'] as List).add({'period': '3'});
      expect(parseSummary(jsonEncode({'header': head}), '1', 'Hockey').line, isNull);
    });

    test('odd shapes leave the box and line empty instead of failing', () {
      final m = parseSummary(jsonEncode({'header': lineHeader('post'), 'boxscore': {'players': 'x', 'teams': 3}}), '1', 'Basketball');
      expect(m.box, isEmpty);
      expect(m.line, isNull);
    });

    test('soccer keeps its own match centre, with no box or line added', () {
      final body = jsonEncode({...basketballJson(), 'header': lineHeader('post', away: [1, 0], home: [0, 2])});
      final m = parseSummary(body, '1', 'Soccer');
      expect(m.box, isEmpty);
      expect(m.line, isNull);
    });
  });

  group('hide scores', () {
    test('the box score and line go once a game began, and are back when revealed', () {
      final m = parseSummary(basketballReply(), '1', 'Basketball');
      for (final state in ['in', 'post']) {
        final v = m.shown(hide: true, hideOthers: true, rowState: state);
        expect(v.box, isEmpty);
        expect(v.line, isNull);
        expect(v.leaders, isEmpty);
        expect(v.stats, isEmpty);
        expect(v.hidden, isTrue);
      }
      expect(identical(m.shown(hide: false, hideOthers: true, rowState: 'post'), m), isTrue);
    });

    test('a line alone still counts as held back', () {
      const m = MatchData(
        id: '1',
        state: 'in',
        line: LineScore(heads: ['1'], totalHeads: ['T'], rows: [LineRow(side: 'away', team: 'A', periods: ['1'], totals: ['1'])]),
      );
      expect(m.isEmpty, isFalse);
      final v = m.shown(hide: true, hideOthers: false, rowState: 'in');
      expect(v.line, isNull);
      expect(v.hidden, isTrue);
    });
  });
}
