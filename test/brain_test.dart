import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:vesper/core/brain/finder.dart';
import 'package:vesper/core/brain/intent.dart';
import 'package:vesper/core/brain/linker.dart';
import 'package:vesper/core/brain/scores.dart';
import 'package:vesper/core/brain/teams.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/sources/normalize.dart';

void main() {
  group('understanding', () {
    List<String> names(String s) => understand(s).teams.map((t) => t.name).toList();

    test('finds a team by nickname, slang, abbreviation or city', () {
      for (final s in ['warriors', 'Warriors game', 'dubs', 'GSW', 'golden state', 'watch the warriors tonight']) {
        expect(names(s), ['Golden State Warriors'], reason: s);
      }
    });
    test('survives typos in longer words', () {
      final i = understand('warirors');
      expect(i.teams.single.name, 'Golden State Warriors');
      expect(i.corrected, isTrue);
    });
    test('does not guess at short or unrelated words', () {
      expect(names('news'), isEmpty);
      expect(names('succession'), isEmpty);
    });
    test('keeps every team a shared name could mean', () {
      expect(names('giants'), containsAll(['New York Giants', 'San Francisco Giants']));
    });
    test('reads two teams', () {
      expect(names('warriors vs lakers'), containsAll(['Golden State Warriors', 'Los Angeles Lakers']));
    });
    test('the dictionary is complete and has no broken rows', () {
      for (final (league, n) in [('NBA', 30), ('NFL', 32), ('MLB', 30), ('NHL', 32)]) {
        expect(teams.where((t) => t.league == league), hasLength(n), reason: league);
      }
      expect(teams.map((t) => t.key).toSet(), hasLength(teams.length));
    });
  });

  group('finding', () {
    late Directory dir;
    late Database db;

    void channel(String id, String name, {String? guide, String? quality}) {
      final title = cleanName(name);
      db.execute(
        "INSERT INTO item (id, source_id, kind, name, title, guide_id, quality, feed, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, ?, 0)",
        [id, name, title, guide, quality ?? qualityOf(name), norm(title)],
      );
    }

    void game({String state = 'in', int? start, String networks = 'ESPN', String id = 'g1'}) => db.execute(
      "INSERT OR REPLACE INTO game (id, league, home, away, home_short, away_short, state, start_at, networks) VALUES (?, 'NBA', 'Golden State Warriors', 'Los Angeles Lakers', 'GS', 'LAL', ?, ?, ?)",
      [id, state, start ?? nowS() - 600, networks],
    );

    setUp(() {
      dir = Directory.systemTemp.createTempSync('vb');
      db = openDb(p.join(dir.path, 'b.db'));
      db.execute("INSERT INTO source (id, name, type) VALUES (1, 'T', 'file')");
    });
    tearDown(() {
      db.close();
      dir.deleteSync(recursive: true);
    });

    test('finds a game on an event channel with no guide', () {
      channel('a', 'NBA 07: Warriors vs Lakers');
      channel('b', 'Warriors Fan TV');
      game(networks: '');
      final a = Scout(db).ask('warriors');
      expect(a.games.single.live, isTrue);
      expect(a.games.single.feeds.first.id, 'a');
      expect(a.games.single.feeds.first.why, contains('channel name'));
      expect(a.games.single.feeds.first.certainty, 'Sure match');
    });

    test('finds a game from the broadcast network, using aliases', () {
      channel('a', 'US: ESPN 2 FHD');
      channel('b', 'US: HGTV');
      game(networks: 'ESPN2');
      final feeds = Scout(db).ask('dubs').games.single.feeds;
      expect(feeds.single.id, 'a');
      expect(feeds.single.why, 'Broadcast on ESPN2');
    });

    test('finds a game from guide listings', () {
      channel('a', 'Sports Extra', guide: 'x');
      db.execute('INSERT INTO listing (guide_id, start_at, end_at, title) VALUES (?, ?, ?, ?)', ['x', nowS() - 600, nowS() + 3600, 'Warriors at Lakers']);
      game(networks: '');
      expect(Scout(db).ask('warriors').games.single.feeds.single.why, contains('guide'));
    });

    test('merges evidence and puts stronger, better feeds first', () {
      channel('sd', 'ESPN');
      channel('uhd', 'ESPN UHD');
      channel('event', 'Warriors vs Lakers');
      game();
      final ids = Scout(db).ask('warriors').games.single.feeds.map((x) => x.id).toList();
      expect(ids, ['event', 'uhd', 'sd']);
    });

    test('learns from corrections', () {
      channel('sd', 'ESPN');
      channel('hd', 'ESPN HD');
      game();
      final f = Scout(db);
      final key = teams.firstWhere((t) => t.name == 'Golden State Warriors').key;
      expect(f.ask('warriors').games.single.feeds.first.id, 'hd');
      f.vote([key], 'sd', 1);
      expect(f.ask('warriors').games.single.feeds.first.id, 'sd');
      f.vote([key], 'sd', Score.votedWrong);
      expect(f.ask('warriors').games.single.feeds.map((x) => x.id), ['hd']);
    });

    test('prefers the live game and skips finished ones when something is ahead', () {
      game(state: 'post', start: nowS() - 20000, id: 'old');
      game(state: 'pre', start: nowS() + 90000, id: 'next');
      game(id: 'now');
      final list = Scout(db).ask('warriors').games;
      expect(list.map((g) => g.game['id']), ['now', 'next']);
    });

    test('finds teams outside the dictionary from the schedule', () {
      db.execute("INSERT INTO game (id, league, home, away, state, start_at) VALUES ('s', 'Premier League', 'Fulham', 'Aston Villa', 'in', ?)", [nowS()]);
      expect(Scout(db).ask('fulham').games, hasLength(1));
    });

    test('finds shows when no game matches, and stays empty when nothing fits', () {
      channel('a', 'Drama One', guide: 'x');
      db.execute("INSERT INTO listing (guide_id, start_at, end_at, title) VALUES ('x', ?, ?, 'Succession')", [nowS() - 60, nowS() + 60]);
      db.execute("INSERT INTO find (kind, ref, text) VALUES ('show', 'Succession', 'Succession')");
      final a = Scout(db).ask('succession');
      expect(a.games, isEmpty);
      expect(a.shows.single['channel'], 'Drama One');
      expect(Scout(db).ask('qqqq').isEmpty, isTrue);
    });

    group('tennis and other sports', () {
      void match(String id, String away, String home, {String state = 'in', String draw = "Men's Singles", String event = 'Rolex Paris Masters', int? at}) => db.execute(
        "INSERT INTO game (id, league, sport, kind, event, round, draw, home, away, state, start_at) VALUES (?, 'ATP', 'Tennis', 'duel', ?, 'Final', ?, ?, ?, ?, ?)",
        [id, event, draw, home, away, state, at ?? nowS()],
      );

      void listing(String guide, String title) => db.execute('INSERT INTO listing (guide_id, title, start_at, end_at) VALUES (?, ?, ?, ?)', [guide, title, nowS() - 600, nowS() + 3600]);

      List<String> gameIds(Answer a) => [for (final g in a.games) g.game['id'] as String];

      test('finds a match by either surname, even with accents in the name', () {
        match('1', 'Jannik Sinner', 'Carlos AlcarÃ¡z');
        expect(gameIds(Scout(db).ask('sinner')), ['1']);
        expect(gameIds(Scout(db).ask('alcaraz')), ['1']);
        expect(gameIds(Scout(db).ask('sinner vs alcaraz match')), ['1']);
      });

      test('corrects a misspelled surname from the schedule', () {
        match('1', 'Jannik Sinner', 'Carlos Alcaraz');
        final a = Scout(db).ask('alcarez');
        expect(gameIds(a), ['1']);
        expect(a.spelled, 'alcaraz');
      });

      test('a real name beats a fuzzy guess at a team', () {
        match('1', 'Taylor Fritz', 'Holger Rune');
        final a = Scout(db).ask('fritz');
        expect(a.teams, isEmpty);
        expect(gameIds(a), ['1']);
      });

      test('the word tennis lists live matches, singles first', () {
        match('dbl', 'A One', 'B Two', draw: "Men's Doubles");
        match('sgl', 'C Three', 'D Four');
        match('later', 'E Five', 'F Six', state: 'pre', at: nowS() + 3600);
        expect(gameIds(Scout(db).ask('tennis')), ['sgl', 'dbl', 'later']);
      });

      test('finds a tournament by name and by its other name', () {
        match('1', 'A One', 'B Two', event: 'Roland Garros');
        expect(gameIds(Scout(db).ask('roland garros')), ['1']);
        expect(gameIds(Scout(db).ask('french open')), ['1']);
      });

      test('a channel named for the match is the sure feed', () {
        match('1', 'Jannik Sinner', 'Carlos Alcaraz');
        channel('event', 'ATP 03: Sinner vs Alcaraz');
        channel('sport', 'Tennis Channel');
        final f = Scout(db).ask('sinner').games.single.feeds;
        expect(f.first.id, 'event');
        expect(f.first.certainty, 'Sure match');
        expect(f.last.why, contains('tennis channel'));
        expect(f.last.certainty, 'Worth a try');
      });

      test('a guide listing for the tournament ranks above a general tennis channel', () {
        match('1', 'A One', 'B Two');
        channel('sport', 'Tennis Channel');
        channel('sky', 'Sky Sports Main', guide: 'sky');
        listing('sky', 'Paris Masters: Day 1');
        final f = Scout(db).ask('tennis').games.single.feeds;
        expect(f.first.id, 'sky');
        expect(f.first.why, contains('event'));
      });

      test('a sport with no schedule is never read as a surname', () {
        match('1', 'Harriet Dart', 'B Two');
        final a = Scout(db).ask('darts');
        expect(a.games, isEmpty);
        expect(a.spelled, isEmpty);
      });

      test('a pro team beats a college team with the same nickname', () {
        game();
        db.execute("INSERT INTO game (id, league, sport, kind, home, away, state, start_at) VALUES ('col', 'NCAAM', 'Basketball', 'team', 'UC Davis Aggies', 'Hawaii Rainbow Warriors', 'pre', ?)", [nowS() - 3600]);
        expect(gameIds(Scout(db).ask('warriors')), ['g1']);
        expect(gameIds(Scout(db).ask('rainbow warriors')), ['col']);
      });

      test('race weekends have feeds with no teams to match', () {
        db.execute("INSERT INTO game (id, league, sport, kind, event, round, state, start_at) VALUES ('r', 'Formula 1', 'Racing', 'field', 'Mexico City Grand Prix', 'Race', 'pre', ?)", [nowS() + 3600]);
        channel('f1', 'Sky Sports F1');
        final a = Scout(db).ask('f1');
        expect(gameIds(a), ['r']);
        expect(a.games.single.feeds.single.id, 'f1');
      });
    });
  });

  group('guide linking', () {
    late Directory dir;
    late Database db;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('vl');
      db = openDb(p.join(dir.path, 'l.db'));
      db.execute("INSERT INTO source (id, name, type) VALUES (1, 'T', 'file')");
      db.execute("INSERT INTO listing (guide_id, start_at, end_at, title) VALUES ('HBO.us', 1, 2, 'x'), ('Disc.us', 1, 2, 'x'), ('a', 1, 2, 'x'), ('b', 1, 2, 'x')");
      db.execute("INSERT INTO guide_name (name, guide_id) VALUES ('hbo', 'HBO.us'), ('discovery channel east', 'Disc.us'), ('sky sports one', 'a'), ('sky sports two', 'b')");
    });
    tearDown(() {
      db.close();
      dir.deleteSync(recursive: true);
    });

    void channel(String id, String feed, {String? guide, String? how}) => db.execute(
      "INSERT INTO item (id, source_id, kind, name, title, feed, guide_id, guide_how, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, ?, 0)",
      [id, feed, feed, feed, guide, how],
    );
    Row0 row(String id) => q(db, 'SELECT guide_id, guide_how FROM item WHERE id = ?', [id]).first;

    test('links by id, name, prefix and unique close match', () {
      channel('a', 'whatever', guide: 'hbo.us');
      channel('b', 'hbo');
      channel('c', 'us hbo');
      channel('d', 'discovery channel');
      expect(linkGuide(db, 1), 4);
      expect(row('a'), {'guide_id': 'HBO.us', 'guide_how': 'id_norm'});
      expect(row('b')['guide_how'], 'name');
      expect(row('c')['guide_how'], 'name_bare');
      expect(row('d'), {'guide_id': 'Disc.us', 'guide_how': 'token'});
    });

    test('refuses ambiguous matches and keeps hand-set links', () {
      channel('a', 'sky sports');
      channel('b', 'hbo', guide: 'a', how: 'manual');
      linkGuide(db, 1);
      expect(row('a')['guide_id'], isNull);
      expect(row('b')['guide_id'], 'a');
    });
  });
}
