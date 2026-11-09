import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:vesper/core/brain/finder.dart';
import 'package:vesper/core/brain/guide_match.dart';
import 'package:vesper/core/brain/linker.dart';
import 'package:vesper/core/data/guide_review.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/sources/normalize.dart';

// Each case here is one a real account got wrong.
void main() {
  group('guide scores', () {
    test('a group says the country, and a guide name says its own', () {
      expect(groupCountry('ES| MOVISTAR ᴿᴬᵂ'), 'es');
      expect(groupCountry('UK| SPORT'), 'uk');
      expect(groupCountry('SR| SERBIA'), 'rs');
      expect(groupCountry('ASIA| HINDI'), regionOnly);
      expect(groupCountry('FOR ADULTS'), isNull);
    });

    test('a country is read however a provider writes it', () {
      for (final g in ['US| NEWS', 'US | News', 'US: News', '[US] News', '(US) News', 'USA - News', 'US ▎ News', 'US / News']) {
        expect(groupCountry(g), 'us', reason: g);
      }
      expect(groupCountry('News | HD'), isNull, reason: 'a word, not a place');
      expect(groupCountry('LATAM | Sports'), regionOnly);
      expect(nameCountry('UK: Sky Sports 1'), 'uk');
      expect(nameCountry('ESPN: College Football'), isNull, reason: 'a name, not a place');
      expect(channelCountry('Sports', 'DE: Sky Sport 1'), 'de', reason: 'the name says it when the group does not');
      expect(channelCountry('UK| Sport', 'US: Something'), 'uk', reason: 'the group goes first');
    });

    test('a code means whatever both sides mean by it', () {
      expect(guideScore('tyc sports', 'ar tyc sports', country: groupCountry('AR| ARGENTINA')), 100);
      expect(guideScore('mbc 1', 'ar mbc 1', country: groupCountry('AR| ARABIC')), 100);
      expect(guideWords('ch rsi la 1 hd').country, 'ch');
      expect(guideWords('ca en discovery science').words, {'discovery', 'science'});
    });

    test("another country's station with the same name is not a match", () {
      expect(guideScore('la 1', 'ch rsi la 1 hd', country: 'es'), lessThan(50));
      expect(guideScore('la 1', 'es la 1 hd', country: 'es'), 100);
    });

    test('the same name with only one side saying a country is a suggestion, not a link', () {
      expect(guideScore('bein sp rts 8', '8k bein sp rts 8', country: 'ar'), allOf(greaterThanOrEqualTo(80), lessThan(guideSure)));
      expect(guideScore('alpha one', 'alpha one'), 100, reason: 'a provider that never tags a country has only names to go on');
      expect(guideScore('syfy', 'syfy', country: regionOnly), lessThan(guideSure), reason: 'LA| could be any of several countries');
    });

    test('a package that only one country has says the country', () {
      expect(guideWords('vo fox').country, 'es');
      expect(guideScore('fox', 'vo fox', country: 'us'), lessThan(50));
    });

    test("a local station's guide name may add its number", () {
      expect(guideScore('fox fresno', 'us fox 26 kmph fresno hd', country: 'us'), greaterThanOrEqualTo(75));
    });

    test('a different number is a different station', () {
      expect(guideScore('tsn 4', 'ca tsn 2', country: 'ca'), lessThanOrEqualTo(40));
      expect(guideScore('sky sport 5', 'de sky sport 5', country: 'nz'), lessThan(50));
    });

    test('a + in the name keeps it from linking on its own', () {
      expect(guideScore('v sport', '4k v sport', plus: true), lessThan(guideSure));
    });

    test('an HD and a 4K copy are the same station', () {
      expect(sameStation('us espn hd', 'us espn 4k'), isTrue);
      expect(sameStation('us espn', 'us espn 2'), isFalse);
    });
  });

  group('linking', () {
    late Directory dir;
    late Database db;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('vacc');
      db = openDb(p.join(dir.path, 'a.db'));
      db.execute("INSERT INTO source (id, name, type) VALUES (1, 'T', 'file')");
      db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (1, 1, 'live', 'ES| GENERAL'), (2, 1, 'live', 'UK| SPORT')");
    });
    tearDown(() {
      db.close();
      dir.deleteSync(recursive: true);
    });

    void guide(String id, String name) {
      db.execute('INSERT INTO guide_name (name, guide_id) VALUES (?, ?)', [name, id]);
      db.execute("INSERT INTO listing (guide_id, start_at, end_at, title) VALUES (?, 1, ?, 'Show')", [id, nowS() + 3600]);
    }

    void channel(String id, String name, int group, {String? guide, String? how}) => db.execute(
      "INSERT INTO item (id, source_id, kind, category_id, name, title, feed, guide_id, guide_how, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, ?, ?, 0)",
      [id, group, name, name, norm(name), guide, how],
    );

    Row link(String id) => db.select('SELECT guide_id, guide_how FROM item WHERE id = ?', [id]).first;

    test('a name that matches in its own country links on its own, unlocked', () {
      guide('ch', 'ch rsi la 1 hd');
      guide('es', 'es la 1 hd');
      guide('darts', 'uk sky sports darts');
      channel('la1', 'LA 1', 1);
      channel('darts', 'SKY SPORTS DARTS', 2);
      linkGuide(db, 1);
      expect(link('la1')['guide_id'], 'es');
      expect(link('la1')['guide_how'], 'auto');
      expect(link('darts')['guide_id'], 'darts');
    });

    test("only another country's station leaves it unmatched", () {
      guide('ch', 'ch rsi la 1 hd');
      channel('la1', 'LA 1', 1);
      linkGuide(db, 1);
      expect(link('la1')['guide_id'], isNull);
    });

    test('an old guess that turns out to be another country comes off', () {
      guide('ru', 'ru bridge tv russkiy hit');
      channel('hit', 'HIT TV', 1, guide: 'ru', how: 'token');
      linkGuide(db, 1);
      expect(link('hit')['guide_id'], isNull);
    });

    test('a guide id carrying hundreds of unrelated names is never matched on', () {
      for (var i = 0; i < crowdedGuide + 5; i++) {
        db.execute('INSERT INTO guide_name (name, guide_id) VALUES (?, ?)', ['afr channel $i', 'junk']);
      }
      db.execute("INSERT INTO guide_name (name, guide_id) VALUES ('uk sky sports tennis', 'junk')");
      db.execute("INSERT INTO listing (guide_id, start_at, end_at, title) VALUES ('junk', 1, ?, 'Show')", [nowS() + 3600]);
      channel('tennis', 'SKY SPORTS TENNIS', 2);
      linkGuide(db, 1);
      expect(link('tennis')['guide_id'], isNull);
    });

    test('a link set by hand is never touched', () {
      guide('ch', 'ch rsi la 1 hd');
      channel('la1', 'LA 1', 1, guide: 'ch', how: 'manual');
      linkGuide(db, 1);
      expect(link('la1')['guide_how'], 'manual');
      expect(link('la1')['guide_id'], 'ch');
    });

    test('Match all links what is sure and Undo puts it back', () {
      guide('es', 'es la 1 hd');
      channel('la1', 'LA 1', 1);
      final done = matchAll(db);
      expect(link('la1')['guide_id'], 'es');
      expect(done.single.id, 'la1');
      undoAccepted(db, done);
      expect(link('la1')['guide_id'], isNull);
      expect(link('la1')['guide_how'], isNull);
    });
  });

  group('games and channels', () {
    late Directory dir;
    late Database db;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('vaccg');
      db = openDb(p.join(dir.path, 'g.db'));
      db.execute("INSERT INTO source (id, name, type) VALUES (1, 'T', 'file')");
    });
    tearDown(() {
      db.close();
      dir.deleteSync(recursive: true);
    });

    var n = 0;
    void channel(String name) {
      n++;
      db.execute("INSERT INTO item (id, source_id, kind, name, title, feed, seen_at) VALUES (?, 1, 'live', ?, ?, ?, 0)", ['c$n', name, name, norm(name)]);
    }

    Map<String, Object?> game(String sport, String league, String away, String home, {String networks = '', String? event, String kind = 'team'}) => {
      'id': 'g',
      'sport': sport,
      'league': league,
      'away': away,
      'home': home,
      'networks': networks,
      'event': event,
      'kind': kind,
      'state': 'pre',
      'start_at': nowS() + 3600,
    };

    List<String> feeds(Map<String, Object?> g) => [for (final f in Scout(db).feeds(g)) f.title];

    test('a youth hockey game is not a college basketball one', () {
      channel('hockey: Winnipeg Bruins U17 vs Pembina Valley Hawks U17');
      expect(feeds(game('Basketball', 'NCAAW', 'Lehigh Mountain Hawks', 'UCLA Bruins')), isEmpty);
    });

    test("an NBA channel is not a college game's", () {
      channel('IND - PACERS VS ATL - HAWKS NBA PASS PPV 6');
      expect(feeds(game('Basketball', 'NCAAW', 'Lehigh Mountain Hawks', 'UCLA Bruins')), isEmpty);
    });

    test('one team named against a different opponent is another game', () {
      channel('Cardinals vs. Cowboys EXCLUSIVE US: SOCCER PPV 113');
      channel('US Hockey: Red Wings vs. Panthers');
      expect(feeds(game('Basketball', 'NCAAW', 'Bellarmine Knights', 'Louisville Cardinals')), isEmpty);
      expect(feeds(game('Basketball', 'NCAAM', 'Liberty Flames', 'High Point Panthers')), isEmpty);
    });

    test('an AT&T channel is not an event channel', () {
      channel('AT&T: ATLANTA BRAVES');
      expect(feeds(game('Basketball', 'NCAAW', 'Alcorn State Lady Braves', 'Ole Miss Rebels')), isEmpty);
    });

    test('an NFL game filed under SOCCER PPV is still found', () {
      channel('Bears vs. Seahawks EXCLUSIVE US: SOCCER PPV 116');
      expect(feeds(game('Football', 'NFL', 'Chicago Bears', 'Seattle Seahawks')), ['Bears vs. Seahawks EXCLUSIVE US: SOCCER PPV 116']);
    });

    test('a channel dated for another day is left out', () {
      final d = DateTime.fromMillisecondsSinceEpoch((nowS() + 3600) * 1000).subtract(const Duration(days: 5));
      final month = const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1];
      channel('Sassuolo vs. Fiorentina ${d.day} $month 18:00 EXCLUSIVE');
      expect(feeds(game('Soccer', 'Serie A', 'Fiorentina', 'Sassuolo')), isEmpty);
    });

    test('nobody named yet means nothing is matched on the names', () {
      channel('TEAMS TBD EXCLUSIVE US: NFHS PPV 6');
      expect(feeds(game('Tennis', 'WTA', 'TBD', 'TBD', kind: 'duel')), isEmpty);
    });

    test("a golf event that shares a tournament's last words is not it", () {
      channel('Wistron Ladies Open @ Nov 1 6:00 AM :Viaplay DK 04');
      expect(feeds(game('Tennis', 'WTA', 'A Player', 'B Player', event: 'Angola Ladies Open', kind: 'duel')), isEmpty);
    });

    test('ESPN+ is a service, not the ESPN channel', () {
      channel('ESPN');
      expect(feeds(game('Hockey', 'NHL', 'Calgary Flames', 'San Jose Sharks', networks: 'ESPN+')), isEmpty);
    });

    test('a club is matched on the part of its name that sets it apart', () {
      channel('Manchester City vs Everton');
      channel('Newcastle United - Everton Premier League');
      expect(feeds(game('Soccer', 'Premier League', 'Everton', 'Newcastle United')), ['Newcastle United - Everton Premier League']);
    });

    test('dates are read the ways providers write them', () {
      final near = DateTime(2026, 11, 2);
      expect(nameDays('Mon 02 Nov 18:30 EST', near), [DateTime(2026, 11, 2)]);
      expect(nameDays('all 01-11-2026 23:57', near), [DateTime(2026, 11, 1)]);
      expect(nameDays('Serie A 2026-11-02 17:30', near), [DateTime(2026, 11, 2)]);
      expect(nameDays('@ Nov 1 07:30', near), [DateTime(2026, 11, 1)]);
      expect(nameDays('No date here', near), isEmpty);
    });
  });
}
