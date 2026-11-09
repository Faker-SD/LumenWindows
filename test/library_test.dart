import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:vesper/core/data/home_data.dart';
import 'package:vesper/core/data/play_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/title_data.dart';
import 'package:vesper/core/data/version_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/importer.dart';
import 'package:vesper/core/kids.dart';
import 'package:vesper/core/library.dart';
import 'package:vesper/core/sources/titles.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/browse.dart';
import 'package:vesper/screens/versions.dart';
import 'package:vesper/ui/look.dart';

Store _store() {
  final dir = Directory.systemTemp.createTempSync('vl');
  final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
  s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'First', 'm3u'), (2, 'Second', 'm3u')");
  s.db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (1, 1, 'movie', 'Films'), (2, 1, 'movie', 'Top 4K'), (3, 2, 'movie', 'Cinema'), (4, 1, 'series', 'Shows'), (5, 1, 'movie', 'After Dark')");
  return s;
}

Future<void> _close(Store s) async {
  await s.refreshScores(days: 8);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  s.dispose();
}

void _add(Store s, String id, String name, {String kind = 'movie', int? cat = 1, int? added, double? rating, String? logo, int source = 1, String? group, String? plot, int hidden = 0}) {
  final t = readTitle(name, kind: kind, group: group);
  s.db.execute(
    'INSERT INTO item (id, source_id, kind, category_id, name, title, logo, quality, hdr, lang, year, rating, plot, added_at, hidden, seen_at, title_key) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,0,?)',
    [id, source, kind, cat, name, t.label, logo, t.quality, t.hdr ? 1 : 0, t.lang, t.year, rating, plot, added, hidden, t.key],
  );
}

void _index(Store s) {
  s.db.execute('DELETE FROM find');
  s.db.execute("INSERT INTO find (kind, ref, text) SELECT kind, id, title || ' ' || name FROM item");
}

void _settle(Store s) {
  settleTitles(s.db);
  markAdult(s.db);
  _index(s);
}

void _kids(Store s) {
  s.setPin('1234');
  s.switchProfile(s.createProfile('Bea', kids: true)!);
}

List<Object?> _ids(List<Row0> rows) => [for (final r in rows) r['id']];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('one tile per title', () {
    late Store s;
    setUp(() => s = _store());
    tearDown(() => _close(s));

    test('copies across qualities, languages and sources become one', () {
      _add(s, 'a', 'EN - Dune (2021)', added: 1);
      _add(s, 'b', 'Dune (2021) 4K', added: 2);
      _add(s, 'c', 'FR - Dune (2021) 1080p', added: 3, source: 2, cat: 3);
      _add(s, 'd', 'Heat (1995)', added: 4);
      _settle(s);
      final page = s.mediaPage('movie');
      expect(_ids(page), ['d', 'c']);
      expect(page.last['title'], 'Dune');
      expect(page.last['year'], 2021);
      expect(page.last['copies'], 3);
      expect(s.mediaTotal('movie'), 2);
      expect(s.media('movie').map((r) => r['id']), ['d', 'c']);
    });

    test('same name, different years stay apart', () {
      _add(s, 'old', 'Dune (1984)');
      _add(s, 'new', 'Dune (2021)');
      _settle(s);
      expect(s.mediaPage('movie'), hasLength(2));
      expect(s.mediaTotal('movie'), 2);
    });

    test('a copy with no year joins the only year its name has', () {
      _add(s, 'a', 'Arrival (2016)', added: 2);
      _add(s, 'b', 'EN - Arrival', added: 1);
      _settle(s);
      expect(_ids(s.mediaPage('movie')), ['a']);
      expect(s.versions('a'), hasLength(2));
    });

    test('and takes that year on its tile when it is the newest copy', () {
      _add(s, 'a', 'Arrival (2016)', added: 1);
      _add(s, 'b', 'Arrival', added: 2);
      _settle(s);
      expect(_ids(s.mediaPage('movie')), ['b']);
      expect(s.mediaPage('movie').single['year'], 2016);
    });

    test('a copy with no year stays alone when its name has two', () {
      _add(s, 'a', 'Dune (1984)');
      _add(s, 'b', 'Dune (2021)');
      _add(s, 'c', 'Dune');
      _add(s, 'd', 'Dune 4K');
      _settle(s);
      expect(s.mediaPage('movie'), hasLength(3));
      expect(s.versions('c'), hasLength(2));
    });

    test('a second year arriving later splits a copy off again', () {
      _add(s, 'a', 'Dune (2021)');
      _add(s, 'c', 'Dune');
      _settle(s);
      expect(s.mediaPage('movie'), hasLength(1));
      _add(s, 'b', 'Dune (1984)');
      _settle(s);
      expect(s.mediaPage('movie'), hasLength(3));
    });

    test('a year left bare on the name finds its title', () {
      _add(s, 'a', 'Devorador (2026)');
      _add(s, 'b', 'Devorador 2026');
      _add(s, 'c', 'Blade Runner 2049');
      _add(s, 'd', 'Blade Runner (1982)');
      _settle(s);
      expect(s.mediaTotal('movie'), 3);
    });

    test('movies and series with one name stay apart', () {
      _add(s, 'm', 'Fargo (1996)');
      _add(s, 't', 'Fargo (1996)', kind: 'series', cat: 4);
      _settle(s);
      expect(s.mediaPage('movie'), hasLength(1));
      expect(s.mediaPage('series'), hasLength(1));
      expect(s.versions('m'), hasLength(1));
    });

    test('a row with no key yet is its own title', () {
      s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, seen_at) VALUES ('x', 1, 'movie', 1, 'Dune', 'Dune', 0), ('y', 1, 'movie', 1, 'Dune', 'Dune', 0)");
      expect(s.mediaPage('movie'), hasLength(2));
      expect(s.mediaTotal('movie'), 2);
    });

    test('pages hold each title once and lose none', () {
      for (var i = 0; i < 50; i++) {
        for (var c = 0; c < 3; c++) {
          _add(s, 'm$i-$c', 'Film $i (2000) ${['4K', '1080p', '720p'][c]}', added: i * 3 + c);
        }
      }
      _settle(s);
      final seen = <Object?>[];
      for (var at = 0; at < 60; at += 20) {
        seen.addAll(s.mediaPage('movie', sort: 'title', limit: 20, offset: at).map((r) => r['title']));
      }
      expect(seen, hasLength(50));
      expect(seen.toSet(), hasLength(50));
    });
  });

  group('tile labels', () {
    late Store s;
    setUp(() => s = _store());
    tearDown(() => _close(s));

    test('say only what is true', () {
      _add(s, 'a', 'One (2000)');
      _add(s, 'b', 'Two (2000) 1080p');
      _add(s, 'c', 'Two (2000) 720p');
      _add(s, 'd', 'Three (2000) 4K');
      _add(s, 'e', 'Three (2000) 720p');
      _add(s, 'f', 'Four (2000) 4K HDR');
      _add(s, 'g', 'Four (2000) 4K');
      _add(s, 'h', 'Five (2000) 1080p HDR');
      _settle(s);
      final rows = {for (final r in s.mediaPage('movie')) r['title']: r};
      expect(copiesLabel(rows['One']!), isNull);
      expect(qualityBadge(rows['One']!), isNull);
      expect(copiesLabel(rows['Two']!), '2 versions');
      expect(qualityBadge(rows['Two']!), isNull);
      expect(qualityBadge(rows['Three']!), '4K');
      expect(qualityBadge(rows['Four']!), '4K HDR');
      expect(qualityBadge(rows['Five']!), isNull);
    });

    test('art comes from any copy that has some', () {
      _add(s, 'a', 'Dune (2021)', added: 2);
      _add(s, 'b', 'Dune (2021) 4K', added: 1, logo: 'http://x/d.jpg');
      _settle(s);
      expect(s.mediaPage('movie').single['logo'], 'http://x/d.jpg');
    });

    test('a hidden copy leaves the count and the badge', () {
      _add(s, 'a', 'Dune (2021)', added: 2);
      _add(s, 'b', 'Dune (2021) 4K', added: 1, hidden: 1);
      _settle(s);
      final r = s.mediaPage('movie').single;
      expect(copiesLabel(r), isNull);
      expect(qualityBadge(r), isNull);
    });

    test('a hidden group takes its copies with it', () {
      _add(s, 'a', 'Dune (2021)', added: 2);
      _add(s, 'b', 'Dune (2021) 4K', added: 3, cat: 2);
      _settle(s);
      expect(s.mediaPage('movie').single['id'], 'b');
      s.db.execute('UPDATE category SET hidden = 1 WHERE id = 2');
      expect(s.mediaPage('movie').single['id'], 'a');
      expect(s.mediaPage('movie').single['copies'], 1);
    });
  });

  group('sorting and counts', () {
    late Store s;
    setUp(() => s = _store());
    tearDown(() => _close(s));

    void fill() {
      _add(s, 'b1', 'Banana (2001)', added: 10, rating: 2);
      _add(s, 'b2', 'Banana (2001) 4K', added: 50, rating: 9, cat: 2);
      _add(s, 'a1', 'apple (1999)', added: 30, rating: 5);
      _add(s, 'c1', 'Cherry (2010)', added: 20, rating: 0);
      _add(s, 'c2', 'Cherry 1080p', added: 5, cat: 2);
      _settle(s);
    }

    test('every sort works on titles', () {
      fill();
      List<Object?> order(String sort) => [for (final r in s.mediaPage('movie', sort: sort)) r['title']];
      expect(order('added'), ['Banana', 'apple', 'Cherry']);
      expect(order('title'), ['apple', 'Banana', 'Cherry']);
      expect(order('year'), ['Cherry', 'Banana', 'apple']);
      expect(order('rating'), ['Banana', 'apple', 'Cherry']);
    });

    test('the newest and best copy place a title', () {
      fill();
      expect(s.mediaPage('movie', sort: 'added').first['id'], 'b2');
      expect(s.mediaPage('movie', sort: 'rating').first['id'], 'b2');
    });

    test('a category lists its own copies, once, with the full count', () {
      fill();
      final top = s.mediaPage('movie', category: 2);
      expect(_ids(top), ['b2', 'c2']);
      expect(top.first['copies'], 2);
      expect(s.mediaPage('movie', category: 1, sort: 'title').map((r) => r['title']), ['apple', 'Banana', 'Cherry']);
    });

    test('sidebar counts count titles, in each group they reach', () {
      fill();
      _add(s, 'b3', 'Banana (2001) 720p', cat: 2);
      _settle(s);
      final n = {for (final c in s.categories('movie')) c['name']: c['n']};
      expect(n, {'Films': 3, 'Top 4K': 2});
      expect(s.mediaTotal('movie'), 3);
      expect(s.mediaTotal('movie', category: 2), 2);
      final counts = s.shelfCounts('movie')!;
      expect(counts.total, 3);
      expect(counts.of(2), 2);
      expect(counts.of(99), 0);
    });

    test('channels still count every row', () {
      s.db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (9, 1, 'live', 'News')");
      s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, seen_at) VALUES ('l1', 1, 'live', 9, 'One', 'One', 0), ('l2', 1, 'live', 9, 'One', 'One', 0)");
      expect(s.categories('live').single['n'], 2);
    });

    test('counts wait for a change in the catalog', () {
      fill();
      final first = s.shelfCounts('movie');
      expect(identical(first, s.shelfCounts('movie')), isTrue);
      s.db.execute('UPDATE category SET hidden = 1 WHERE id = 2');
      expect(s.shelfCounts('movie')!.total, 3);
      expect(s.shelfCounts('movie')!.of(2), 0);
    });

    test('counts run away from the screen on a large catalog', () async {
      fill();
      expect(s.shelfCounts('movie', awayFrom: 0), isNull);
      for (var i = 0; i < 100 && s.shelfCounts('movie', awayFrom: 0) == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(s.shelfCounts('movie', awayFrom: 0)!.total, 3);
    });
  });

  group('versions', () {
    late Store s;
    setUp(() {
      s = _store();
      _add(s, 'hd', 'EN - Dune (2021) 720p', cat: 1, added: 1);
      _add(s, 'fhd', 'DE - Dune (2021) 1080p', cat: 2, added: 2);
      _add(s, 'uhd', 'Dune (2021) 4K HDR', cat: 2, added: 3, group: 'ARABIC MOVIES');
      _add(s, 'plain', 'Dune (2021)', cat: 3, source: 2, added: 4);
      _add(s, 'sd', 'Dune (2021) SD', cat: 1, added: 5);
      _settle(s);
    });
    tearDown(() => _close(s));

    test('each says its quality, language and category', () {
      final v = {for (final r in s.versions('hd')) r['id']: r};
      expect(v, hasLength(5));
      expect(versionName(v['uhd']!), '4K HDR');
      expect(versionName(v['fhd']!), '1080p');
      expect(versionName(v['hd']!), '720p');
      expect(versionName(v['sd']!), 'SD');
      expect(versionName(v['plain']!), 'Quality not listed');
      expect(versionLanguage(v['hd']!), 'English');
      expect(versionLanguage(v['fhd']!), 'German');
      expect(versionLanguage(v['uhd']!), 'Arabic');
      expect(versionLanguage(v['plain']!), isNull);
      expect(v['fhd']!['category'], 'Top 4K');
      expect(v['plain']!['source'], 'Second');
    });

    test('the best this screen can show comes first', () {
      expect(s.versions('hd', lines: 2160, lang: 'en').first['id'], 'uhd');
      expect(s.versions('hd', lines: 1440, lang: 'en').first['id'], 'uhd');
      expect(s.versions('hd', lines: 1080, lang: 'en').first['id'], 'fhd');
      expect(s.versions('hd', lines: 720, lang: 'en').first['id'], 'hd');
      expect(s.versions('hd', lines: 480, lang: 'en').first['id'], 'plain');
    });

    test('a copy too big for the screen is the last resort, the smallest first', () {
      final only = [
        {'id': 'u', 'quality': 'uhd', 'hdr': 0},
        {'id': 'f', 'quality': 'fhd', 'hdr': 0},
      ];
      expect(rankVersions(only, lines: 720, lang: 'en').map((r) => r['id']), ['f', 'u']);
    });

    test('at one quality, the system language wins, then several languages', () {
      final rows = <Row0>[
        {'id': 'a', 'quality': 'fhd', 'hdr': 0, 'lang': 'de'},
        {'id': 'b', 'quality': 'fhd', 'hdr': 0, 'lang': 'multi'},
        {'id': 'c', 'quality': 'fhd', 'hdr': 0, 'lang': 'fr'},
      ];
      expect(rankVersions(rows, lines: 1080, lang: 'fr').map((r) => r['id']), ['c', 'b', 'a']);
    });

    test('Play from outside the page opens the same version', () {
      s.noteProgress('sd', 60000, 3600000);
      expect(s.openCopy('uhd'), 'sd');
      expect(s.openCopy('nothing'), 'nothing');
    });

    test('it opens the version played last, otherwise the best', () {
      final list = s.versions('hd', lines: 1080, lang: 'en');
      expect(s.lastVersion(list), isNull);
      expect(s.openVersion(list)!['id'], 'fhd');
      s.noteProgress('sd', 60000, 3600000);
      expect(s.openVersion(list)!['id'], 'sd');
    });

    test('finishing a version still marks it as played last', () {
      s.noteProgress('hd', 3590000, 3600000);
      expect(s.lastVersion(s.versions('sd')), 'hd');
    });

    test('resume carries over between versions', () {
      s.noteProgress('hd', 600000, 3600000);
      expect(s.resumePoint('uhd'), 600000);
      expect(s.progressOf('fhd')!.started, isTrue);
      s.db.execute("UPDATE resume SET at = at - 10 WHERE item_id = 'hd'");
      s.noteProgress('uhd', 900000, 3600000);
      expect(s.resumePoint('hd'), 900000);
    });

    test('finishing in one version finishes the title', () {
      s.noteProgress('hd', 600000, 3600000);
      s.noteProgress('uhd', 3500000, 3600000);
      expect(s.sql('SELECT * FROM resume'), isEmpty);
      expect(s.resumePoint('hd'), 0);
      expect(s.progressOf('sd')!.finished, isTrue);
    });

    test('starting over clears every version', () {
      s.noteProgress('hd', 600000, 3600000);
      s.noteProgress('uhd', 700000, 3600000);
      s.clearResume('sd');
      expect(s.sql('SELECT * FROM resume'), isEmpty);
    });

    test('Saved shows a title once and follows it between versions', () {
      s.toggleStar('hd');
      s.toggleStar('uhd');
      expect(s.starred('movie'), hasLength(1));
      expect(s.titleSaved('sd'), isTrue);
      s.toggleTitleSaved('sd');
      expect(s.titleSaved('hd'), isFalse);
      expect(s.starred('movie'), isEmpty);
      s.toggleTitleSaved('sd');
      expect(s.titleSaved('hd'), isTrue);
    });

    test('Search shows a title once', () {
      expect(s.searchKind('dune', 'movie'), hasLength(1));
      expect(s.search('dune'), hasLength(1));
    });

    test('Home rows show a title once', () {
      expect(s.recentMedia('movie'), hasLength(1));
      expect(s.recentMedia('movie').single['copies'], 5);
    });

    test('Continue watching shows a title once, from the newest place', () {
      s.noteProgress('hd', 600000, 3600000);
      s.db.execute("UPDATE resume SET at = at - 10 WHERE item_id = 'hd'");
      s.noteProgress('sd', 900000, 3600000);
      final rows = s.continueWatching().where((c) => c.kind == 'movie').toList();
      expect(rows, hasLength(1));
      expect(rows.single.row['id'], 'sd');
    });

    test('details fetched for one copy serve them all', () {
      s.db.execute("INSERT INTO title_info (item_id, overview, backdrop, fetched_at) VALUES ('hd', 'Sand', 'http://x/w.jpg', ?)", [nowS()]);
      expect(s.titleInfo('uhd')!.overview, 'Sand');
      expect(s.backdropOf('sd'), 'http://x/w.jpg');
    });

    test('more like this leaves out the title itself and shows others once', () {
      _add(s, 'h1', 'Heat (1995) 4K');
      _add(s, 'h2', 'Heat (1995) 720p');
      _settle(s);
      s.db.execute('''INSERT INTO title_info (item_id, similar, fetched_at) VALUES ('hd', '["Dune", "Heat"]', ?)''', [nowS()]);
      expect(s.moreLikeThis('hd', s.titleInfo('hd')!).map((r) => r['title']), ['Heat']);
    });
  });

  group('episodes across versions', () {
    late Store s;
    setUp(() {
      s = _store();
      _add(s, 'x', 'EN - Tide (2020)', kind: 'series', cat: 4);
      _add(s, 'y', 'Tide (2020) 4K', kind: 'series', cat: 4);
      s.db.execute("INSERT INTO episode (id, show_id, season, number) VALUES ('x#1', 'x', 1, 1), ('x#2', 'x', 1, 2), ('y#a', 'y', 1, 1), ('y#b', 'y', 1, 2)");
      _settle(s);
    });
    tearDown(() => _close(s));

    test('a place in one copy shows in the other', () {
      s.noteProgress('x#2', 60000, 600000);
      final up = pickNextUp(s.episodeRows('y'))!;
      expect(up.kind, NextKind.resume);
      expect(up.episode['id'], 'y#b');
      expect(s.resumePoint('y#b'), 60000);
    });

    test('a finished episode counts in the other copy', () {
      s.noteProgress('x#1', 590000, 600000);
      final up = pickNextUp(s.episodeRows('y'))!;
      expect(up.kind, NextKind.next);
      expect(up.episode['id'], 'y#b');
    });

    test('finishing clears the same episode in every copy', () {
      s.noteProgress('x#1', 60000, 600000);
      s.noteProgress('y#a', 590000, 600000);
      expect(s.sql('SELECT * FROM resume'), isEmpty);
    });

    test('other episodes keep their place', () {
      s.noteProgress('x#2', 60000, 600000);
      s.noteProgress('y#a', 590000, 600000);
      expect(s.resumePoint('x#2'), 60000);
    });

    test('Continue watching shows one entry for a show with two copies', () {
      s.noteProgress('x#1', 60000, 600000);
      s.noteProgress('y#b', 70000, 600000);
      expect(s.continueWatching().where((c) => c.kind == 'episode'), hasLength(1));
    });

    test('a series opens on the copy played last', () {
      s.noteProgress('y#b', 70000, 600000);
      expect(s.openVersion(s.versions('x'))!['id'], 'y');
    });
  });

  group('Kids safety', () {
    late Store s;
    setUp(() {
      s = _store();
      s.db.execute('UPDATE category SET adult = 1 WHERE id = 5');
      _add(s, 'safe', 'Dune (2021) 1080p', added: 1, logo: 'http://x/safe.jpg');
      // Newest, best rated, sharpest and in an adult group: every reason to lead.
      _add(s, 'grey', 'Dune (2021) 4K HDR', cat: 5, added: 9, rating: 9, logo: 'http://x/grey.jpg');
      // A word in its name marks this one, even though the word is stripped from the title.
      _add(s, 'word', '|XXX| Dune (2021) 4K', added: 8, rating: 9.5);
      _add(s, 'gone', 'After Hours (2020)', cat: 5, added: 7);
      _settle(s);
      s.db.execute('UPDATE category SET adult = 1 WHERE id = 5');
    });
    tearDown(() => _close(s));

    test('an ordinary profile sees all of it', () {
      expect(s.mediaPage('movie').first['copies'], 3);
      expect(qualityBadge(s.mediaPage('movie').first), '4K HDR');
    });

    test('a marked copy is marked even when its title reads clean', () {
      expect(s.item('word')!['title'], 'Dune');
      expect(s.item('word')!['adult'], 1);
    });

    test('a tile shows no trace of an adult copy', () {
      _kids(s);
      for (final sort in mediaSorts.keys) {
        final r = s.mediaPage('movie', sort: sort).single;
        expect(r['id'], 'safe', reason: sort);
        expect(r['copies'], 1, reason: sort);
        expect(copiesLabel(r), isNull, reason: sort);
        expect(qualityBadge(r), isNull, reason: sort);
        expect(r['logo'], 'http://x/safe.jpg', reason: sort);
      }
      expect(s.mediaTotal('movie'), 1);
    });

    test('art from an adult copy is not borrowed', () {
      s.db.execute("UPDATE item SET logo = NULL WHERE id = 'safe'");
      _kids(s);
      expect(s.mediaPage('movie').single['logo'], isNull);
      expect(s.recentMedia('movie').single['logo'], isNull);
    });

    test('the versions list and the count hide adult copies', () {
      _kids(s);
      expect(_ids(s.versions('safe')), ['safe']);
      expect(s.kin('safe'), ['safe']);
      expect(s.kidsAllows('grey'), isFalse);
    });

    test('Home, Search, Saved and sidebars agree', () {
      s.toggleStar('grey');
      s.toggleStar('safe');
      _kids(s);
      expect(_ids(s.recentMedia('movie')), ['safe']);
      expect(s.recentMedia('movie').single['copies'], 1);
      expect(_ids(s.searchKind('dune', 'movie')), ['safe']);
      expect(_ids(s.search('dune')), ['safe']);
      expect(s.categories('movie').map((c) => c['name']), ['Films']);
      expect(s.categories('movie').single['n'], 1);
      expect(s.shelfCounts('movie')!.total, 1);
    });

    test('Saved and Continue watching stay out of an adult copy', () {
      _kids(s);
      s.db.execute("INSERT INTO star (item_id, at) VALUES ('grey', 9), ('safe', 1)");
      s.db.execute("INSERT INTO resume (item_id, pos_ms, len_ms, at) VALUES ('grey', 60000, 600000, 9), ('safe', 30000, 600000, 1)");
      expect(_ids(s.starred('movie')), ['safe']);
      expect(s.continueWatching().single.row['id'], 'safe');
      expect(s.resumePoint('safe'), 30000, reason: 'a place in an adult copy does not carry over');
      expect(s.lastVersion(s.versions('safe')), 'safe');
    });

    test('details fetched for an adult copy are not shown', () {
      s.db.execute("INSERT INTO title_info (item_id, overview, backdrop, fetched_at) VALUES ('grey', 'Not for kids', 'http://x/g.jpg', ?)", [nowS()]);
      expect(s.titleInfo('safe')!.overview, 'Not for kids');
      _kids(s);
      expect(s.titleInfo('safe'), isNull);
      expect(s.backdropOf('safe'), isNull);
    });

    test('blocking a group by hand takes effect at once', () {
      _add(s, 'kept', 'Dune (2021) 720p', cat: 2, added: 2);
      _settle(s);
      s.db.execute('UPDATE category SET adult = 1 WHERE id = 5');
      _kids(s);
      expect(s.mediaPage('movie').single['copies'], 2);
      s.db.execute('UPDATE category SET kids_block = 1 WHERE id = 2');
      expect(s.mediaPage('movie').single['copies'], 1);
      expect(_ids(s.versions('safe')), ['safe']);
    });
  });

  group('import', () {
    late Directory dir;
    late Database db;
    late File list;

    Future<void> run() async {
      await for (final _ in runImport(ImportJob(dbPath: p.join(dir.path, 'v.db'), sourceId: 1, type: 'm3u', url: list.path))) {}
    }

    setUp(() {
      dir = Directory.systemTemp.createTempSync('vi');
      db = openDb(p.join(dir.path, 'v.db'));
      db.execute("INSERT INTO source (id, name, type) VALUES (1, 'T', 'file')");
      list = File(p.join(dir.path, 'l.m3u'));
    });

    tearDown(() {
      db.close();
    });

    const body = '''#EXTM3U
#EXTINF:600 group-title="EN | Films",Dune (2021)
http://x/1.mp4
#EXTINF:600 group-title="Top ⁴ᴷ ³⁸⁴⁰ᵖ",EN - Dune (2021)
http://x/2.mp4
#EXTINF:600 group-title="FR | Films",FR - Dune
http://x/3.mp4
#EXTINF:600 group-title="Films",|XXX| Dune (2021)
http://x/4.mp4
#EXTINF:600 group-title="Shows",EN - Tide S01E01
http://x/series/1.mp4
#EXTINF:600 group-title="Shows",EN - Tide S01E02
http://x/series/2.mp4
#EXTINF:600 group-title="Shows",Tide 4K S01E01
http://x/series/3.mp4
''';

    test('keys, tags and clean titles land on the isolate', () async {
      list.writeAsStringSync(body);
      await run();
      final movies = q(db, "SELECT name, title, title_key, quality, lang, adult, year FROM item WHERE kind = 'movie' ORDER BY name");
      expect(movies.map((m) => m['title_key']).toSet(), {'dune|2021'}, reason: 'a copy with no year joined the only year');
      expect(movies.map((m) => m['title']).toSet(), {'Dune'});
      final byName = {for (final m in movies) m['name']: m};
      expect(byName['EN - Dune (2021)']!['quality'], 'uhd', reason: 'its group says so');
      expect(byName['FR - Dune']!['lang'], 'fr');
      expect(byName['Dune (2021)']!['lang'], 'en');
      expect(byName['|XXX| Dune (2021)']!['adult'], 1);
      expect(q(db, "SELECT title_key FROM item WHERE kind = 'series'").map((r) => r['title_key']).toSet(), {'tide|'});
      expect(q(db, "SELECT 1 FROM item WHERE kind = 'series'"), hasLength(2));
    });

    test('a raw provider name still finds the title in search', () async {
      list.writeAsStringSync(body);
      await run();
      expect(q(db, "SELECT ref FROM find WHERE find MATCH '\"FR\"'"), isNotEmpty);
    });

    test('an Xtream account goes the same way', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) {
        final answer = switch (r.uri.queryParameters['action']) {
          null => {'user_info': {'auth': 1, 'status': 'Active'}},
          'get_vod_categories' => [{'category_id': '1', 'category_name': 'Movies 4K'}, {'category_id': '2', 'category_name': 'FR | Films'}],
          'get_vod_streams' => [
            {'stream_id': 1, 'name': 'EN - Dune', 'category_id': '1', 'year': '2021', 'added': '5', 'rating': '8'},
            {'stream_id': 2, 'name': 'Dune (2021)', 'category_id': '2', 'added': '6', 'rating': '0'},
            {'stream_id': 3, 'name': 'Dune (1984)', 'category_id': '2', 'added': '4'},
          ],
          'get_series_categories' => [{'category_id': '3', 'category_name': 'Shows'}],
          'get_series' => [
            {'series_id': 7, 'name': 'US - The Office', 'category_id': '3', 'releaseDate': '2005-03-24', 'last_modified': '9'},
            {'series_id': 8, 'name': 'The Office (US) 4K', 'category_id': '3', 'releaseDate': '2005-03-24', 'last_modified': '8'},
          ],
          _ => <Object>[],
        };
        r.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(answer));
        r.response.close();
      });
      await for (final _ in runImport(ImportJob(dbPath: p.join(dir.path, 'v.db'), sourceId: 1, type: 'xtream', host: 'http://127.0.0.1:${server.port}', username: 'fixture', password: 'fixture'))) {}
      final m = {for (final r in q(db, "SELECT id, title, year, title_key, quality, lang FROM item WHERE kind = 'movie'")) r['id']: r};
      expect(m['s1:m1']!['title_key'], 'dune|2021', reason: 'the year came from its own field');
      expect(m['s1:m1']!['year'], 2021);
      expect(m['s1:m1']!['title'], 'Dune');
      expect(m['s1:m1']!['quality'], 'uhd', reason: 'its group says so');
      expect(m['s1:m2']!['title_key'], 'dune|2021');
      expect(m['s1:m2']!['lang'], 'fr');
      expect(m['s1:m3']!['title_key'], 'dune|1984');
      final shows = q(db, "SELECT title_key, title, year FROM item WHERE kind = 'series'");
      expect(shows.map((r) => r['title_key']).toSet(), {'the office us|2005'});
      expect(shows.map((r) => r['title']).toSet(), {'The Office (US)'});
    });

    test('a refresh leaves keys where they were', () async {
      list.writeAsStringSync(body);
      await run();
      final before = q(db, 'SELECT id, title_key, title FROM item ORDER BY id');
      await run();
      expect(q(db, 'SELECT id, title_key, title FROM item ORDER BY id'), before);
    });

    test('a copy that leaves its second year behind joins the first', () async {
      list.writeAsStringSync('#EXTM3U\n#EXTINF:600 group-title="A",Dune (2021)\nhttp://x/1.mp4\n#EXTINF:600 group-title="A",Dune (1984)\nhttp://x/2.mp4\n#EXTINF:600 group-title="A",Dune\nhttp://x/3.mp4\n');
      await run();
      expect(q(db, "SELECT DISTINCT title_key FROM item WHERE kind = 'movie'"), hasLength(3));
      // Rows are swept by the second they were seen in.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      list.writeAsStringSync('#EXTM3U\n#EXTINF:600 group-title="A",Dune (2021)\nhttp://x/1.mp4\n#EXTINF:600 group-title="A",Dune\nhttp://x/3.mp4\n');
      await run();
      expect(q(db, "SELECT DISTINCT title_key FROM item WHERE kind = 'movie'"), hasLength(1));
    });
  });

  group('database', () {
    void oldDb(String path, int version) {
      final db = openDb(path);
      db.execute('''
        DROP INDEX IF EXISTS item_titles; DROP INDEX IF EXISTS item_shelf; DROP INDEX IF EXISTS item_added;
        DROP INDEX IF EXISTS item_named; DROP INDEX IF EXISTS item_dated; DROP INDEX IF EXISTS item_rated;
        ALTER TABLE item DROP COLUMN title_key; ALTER TABLE item DROP COLUMN hdr; ALTER TABLE item DROP COLUMN lang;
        CREATE INDEX IF NOT EXISTS item_recent ON item(kind, added_at DESC);
        INSERT INTO source (id, name, type) VALUES (1, 'T', 'file');
        INSERT INTO category (id, source_id, kind, name) VALUES (1, 1, 'movie', 'Films 4K');
        INSERT INTO item (id, source_id, kind, category_id, name, title, year, added_at, seen_at) VALUES
          ('a', 1, 'movie', 1, 'EN - Dune (2021) 4K', 'EN - Dune (2021) 4K', 2021, 1, 0),
          ('b', 1, 'movie', 1, 'FR - Dune (2021)', 'FR - Dune (2021)', 2021, 2, 0);
        PRAGMA user_version = $version;
      ''');
      db.close();
    }

    for (final from in [7, 8, 9]) {
      test('rows from version $from get keys in the background', () async {
        final dir = Directory.systemTemp.createTempSync('vm');
        final path = p.join(dir.path, 'v.db');
        oldDb(path, from);
        final s = Store(path, dir.path, dir.path);
        addTearDown(() => _close(s));
        expect(s.db.select('PRAGMA user_version').first.values.first, greaterThanOrEqualTo(10));
        for (var i = 0; i < 200 && s.pref(titlesPendingPref) != null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(s.pref(titlesPendingPref), isNull);
        final r = s.mediaPage('movie').single;
        expect(r['title'], 'Dune');
        expect(r['copies'], 2);
        expect(qualityBadge(r), '4K');
        expect(s.item('b')!['lang'], 'fr');
      });
    }

    test('a new database asks for nothing in the background', () {
      final dir = Directory.systemTemp.createTempSync('vm');
      final db = openDb(p.join(dir.path, 'v.db'));
      addTearDown(db.close);
      expect(q(db, "SELECT 1 FROM pref WHERE name = '$titlesPendingPref'"), isEmpty);
      expect(db.select('PRAGMA user_version').first.values.first, greaterThanOrEqualTo(10));
    });

    test('opening a current database twice changes nothing', () {
      final dir = Directory.systemTemp.createTempSync('vm');
      final path = p.join(dir.path, 'v.db');
      openDb(path).close();
      final db = openDb(path);
      addTearDown(db.close);
      expect(db.select("SELECT 1 FROM sqlite_master WHERE name = 'item_titles'"), hasLength(1));
    });
  });

  group('screens', () {
    Future<Store> open(WidgetTester t) async {
      t.view.physicalSize = const Size(1500, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      return _store();
    }

    Future<void> shut(WidgetTester t, Store s) async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        s.dispose();
      });
    }

    testWidgets('a poster shows its labels, and only when true', (t) async {
      final s = await open(t);
      _add(s, 'a', 'Dune (2021) 4K HDR', added: 3);
      _add(s, 'b', 'Dune (2021) 720p', added: 2);
      _add(s, 'c', 'Dune (2021) 1080p', added: 1);
      _add(s, 'd', 'Heat (1995)', added: 0);
      _settle(s);
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: const Scaffold(body: MediaScreen(kind: 'movie')))));
      await t.pump();
      expect(find.text('3 versions'), findsOneWidget);
      expect(find.text('4K HDR'), findsOneWidget);
      expect(find.text('2021'), findsOneWidget);
      expect(find.text('1 versions'), findsNothing);
      expect(find.text('Films'), findsOneWidget);
      expect(find.text('2'), findsNWidgets(2), reason: 'two titles in the header and in its group');
      await shut(t, s);
    });

    testWidgets('the sort control reorders grouped titles', (t) async {
      final s = await open(t);
      _add(s, 'a', 'Zebra (2000) 4K', added: 3);
      _add(s, 'b', 'Zebra (2000)', added: 2);
      _add(s, 'c', 'Apple (2001)', added: 1);
      _settle(s);
      await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: const Scaffold(body: MediaScreen(kind: 'movie')))));
      await t.pump();
      expect(t.getTopLeft(find.text('Zebra').first).dx, lessThan(t.getTopLeft(find.text('Apple').first).dx));
      await t.tap(find.text('Title'));
      await t.pump();
      expect(t.getTopLeft(find.text('Apple').first).dx, lessThan(t.getTopLeft(find.text('Zebra').first).dx));
      await shut(t, s);
    });

    testWidgets('the title page lists versions and picking one sticks', (t) async {
      final s = await open(t);
      _add(s, 'fhd', 'EN - Dune (2021) 1080p', cat: 1, added: 1);
      _add(s, 'hd', 'FR - Dune (2021) 720p', cat: 2, added: 2);
      _settle(s);
      await _pumpTitle(s, 'hd', t);
      expect(find.byType(VersionList), findsOneWidget);
      expect(find.text('1080p'), findsOneWidget);
      expect(find.text('720p'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('French'), findsOneWidget);
      expect(find.text('Top 4K'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      final y = t.getTopLeft(find.byIcon(Icons.check_rounded)).dy;
      expect((t.getTopLeft(find.text('1080p')).dy - y).abs(), lessThan(14), reason: 'the best one is chosen first');
      await t.tap(find.text('720p'));
      await t.pump();
      expect((t.getTopLeft(find.text('720p')).dy - t.getTopLeft(find.byIcon(Icons.check_rounded)).dy).abs(), lessThan(14));
      await shut(t, s);
    });

    testWidgets('a single copy shows no versions section', (t) async {
      final s = await open(t);
      _add(s, 'a', 'Heat (1995)');
      _settle(s);
      await _pumpTitle(s, 'a', t);
      expect(find.byType(VersionList), findsNothing);
      await shut(t, s);
    });

    testWidgets('a long list keeps the chosen version in view until asked', (t) async {
      final s = await open(t);
      for (var i = 0; i < 6; i++) {
        _add(s, 'v$i', 'Dune (2021) 720p', cat: 1, added: i);
      }
      _add(s, 'low', 'Dune (2021) SD', cat: 2);
      _settle(s);
      s.noteProgress('low', 60000, 3600000);
      await _pumpTitle(s, 'v0', t);
      expect(find.text('Played last'), findsOneWidget);
      expect(find.text('SD'), findsOneWidget);
      expect(find.text('720p'), findsNWidgets(3));
      await t.tap(find.text('Show all 7'));
      await t.pump();
      expect(find.text('720p', skipOffstage: false), findsNWidgets(6));
      await shut(t, s);
    });

    testWidgets('a Kids title page has no adult version', (t) async {
      final s = await open(t);
      s.db.execute('UPDATE category SET adult = 1 WHERE id = 5');
      _add(s, 'safe', 'Dune (2021) 720p', cat: 1);
      _add(s, 'bad', 'Dune (2021) 4K', cat: 5);
      _settle(s);
      s.db.execute('UPDATE category SET adult = 1 WHERE id = 5');
      _kids(s);
      await _pumpTitle(s, 'safe', t);
      expect(find.byType(VersionList), findsNothing);
      expect(find.text('After Dark'), findsNothing);
      await shut(t, s);
    });
  });
}

Future<void> _pumpTitle(Store s, String id, WidgetTester t) async {
  await t.pumpWidget(StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: Scaffold(body: TitleScreen(id: id)))));
  await t.pump();
}
