import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/guide_data.dart';
import 'package:vesper/core/data/guide_review.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';

import 'quiet_store.dart';

/// The real schema, in memory. Replayed from a file, because `openDb` keeps a
/// profile's tables in a file of their own beside the database.
Database memoryDb(Directory dir) {
  final file = openDb(p.join(dir.path, 'schema.db'));
  final main = q(file, "SELECT sql FROM main.sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'find_%' AND name NOT LIKE 'sqlite_%'");
  final person = q(file, "SELECT sql FROM me.sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%'");
  file.close();
  final db = sqlite3.openInMemory();
  db.execute("ATTACH DATABASE ':memory:' AS me");
  for (final r in main) {
    db.execute(r['sql'] as String);
  }
  for (final r in person) {
    db.execute((r['sql'] as String).replaceFirst('CREATE TABLE ', 'CREATE TABLE me.'));
  }
  db.execute("INSERT INTO profile (id, name, active) VALUES (1, 'Main', 1)");
  return db;
}

/// A big library: 60,000 channels and 2,000 guide channels of 80 listings.
void fill(Database db) {
  const now = 1800000000;
  db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u'), (2, 'B', 'm3u'), (3, 'C', 'm3u')");
  db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (1, 1, 'live', 'News'), (2, 2, 'live', 'Sports'), (3, 3, 'live', 'Events')");
  db.execute('BEGIN');
  final add = db.prepare("INSERT INTO item (id, source_id, kind, category_id, number, name, title, feed, guide_id, guide_how, no_guide, seen_at) VALUES (?, ?, 'live', ?, ?, ?, ?, ?, ?, ?, ?, 0)");
  for (var i = 0; i < 60000; i++) {
    final source = i % 3 + 1;
    final kind = i % 6;
    final name = 'channel $i ${kind == 5 ? 'event' : 'plain'}';
    add.execute(['s$source:l$i', source, source, i, name, name, name, kind < 3 ? 'g${i % 2000}' : null, kind == 0 ? 'id' : (kind == 1 ? 'token' : (kind == 2 ? 'manual' : null)), kind == 5 ? 1 : 0]);
  }
  add.close();
  final show = db.prepare('INSERT INTO listing (guide_id, start_at, end_at, title) VALUES (?, ?, ?, ?)');
  final guide = db.prepare('INSERT INTO guide_name (name, guide_id) VALUES (?, ?)');
  for (var g = 0; g < 2000; g++) {
    guide.execute(['channel $g plain', 'g$g']);
    for (var n = 0; n < 80; n++) {
      show.execute(['g$g', now + n * 1800, now + (n + 1) * 1800, 'Show $n']);
    }
  }
  show.close();
  guide.close();
  db.execute('COMMIT');
}

int _ms(void Function() work) {
  final t = Stopwatch()..start();
  work();
  return t.elapsedMilliseconds;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('vrv'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('counts for 60,000 channels are fast, and every tab adds up', () {
    final db = memoryDb(dir);
    addTearDown(db.close);
    fill(db);
    final build = _ms(() => rebuildGuideHints(db));
    late MatchCounts c;
    final count = _ms(() => c = matchCounts(db));
    int tab(MatchFilter f) => db.select('SELECT count(*) n FROM item i WHERE ${matchClause(f)}').first['n'] as int;
    // ignore: avoid_print
    print('60k: hints $build ms, counts $count ms, ${c.total} channels, ${c.matched} matched, ${c.unmatched} unmatched, ${c.noGuide} no guide, ${c.suggestions} suggestions, ${c.low} low, ${c.hand} by hand');
    expect(c.total, 60000);
    expect(c.matched + c.unmatched + c.noGuide, c.total);
    for (final f in MatchFilter.values) {
      expect(c.of(f), tab(f), reason: '$f');
    }
    expect(count, lessThan(1000), reason: 'counts run off the UI isolate, but still on every change');
    expect(build, lessThan(60000), reason: 'hints run on the import isolate, and this fixture is a worst case: every name shares two words');
  }, timeout: const Timeout(Duration(minutes: 3)));

  group('review', () {
    late Store s;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      s = quietStore(p.join(dir.path, 'r.db'), dir.path);
      addTearDown(s.dispose);
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u'), (2, 'B', 'm3u')");
    });

    void channel(String id, String name, {int source = 1, String? guide, String? how, int noGuide = 0}) => s.db.execute(
      "INSERT INTO item (id, source_id, kind, number, name, title, feed, guide_id, guide_how, no_guide, seen_at) VALUES (?, ?, 'live', 1, ?, ?, ?, ?, ?, ?, 0)",
      [id, source, name, name, name.toLowerCase(), guide, how, noGuide],
    );

    void guide(String id, String name) {
      s.db.execute("INSERT OR IGNORE INTO listing (guide_id, start_at, end_at, title) VALUES (?, 1, ${nowS() + 3600}, 'Show')", [id]);
      s.db.execute('INSERT OR REPLACE INTO guide_name (name, guide_id) VALUES (?, ?)', [name, id]);
    }

    MatchCounts counts({int? source}) => matchCounts(s.db, sourceId: source);
    Row0 link(String id) => s.sql('SELECT guide_id, guide_how FROM item WHERE id = ?', [id]).first;

    test('each filter holds what its name says, and a cleared channel needs no guide', () {
      guide('g1', 'alpha one');
      guide('g2', 'beta two');
      channel('ok', 'Alpha One', guide: 'g1', how: 'id');
      channel('low', 'Beta', guide: 'g2', how: 'token');
      channel('mine', 'Mine', guide: 'g1', how: 'manual');
      channel('gone', 'Gone', how: 'manual');
      channel('event', 'Big Event', noGuide: 1);
      channel('none', 'Beta Two');
      rebuildGuideHints(s.db);
      final c = counts();
      expect([c.total, c.matched, c.unmatched, c.noGuide, c.low, c.hand], [6, 3, 1, 2, 1, 2]);
      expect(c.needing, 4);
      List<String> ids(MatchFilter f) => s.channelPage(ChannelView(where: matchClause(f)), limit: 20).map((r) => r['id'] as String).toList()..sort();
      expect(ids(MatchFilter.unmatched), ['none']);
      expect(ids(MatchFilter.noGuide), ['event', 'gone']);
      expect(ids(MatchFilter.hand), ['gone', 'mine']);
      expect(ids(MatchFilter.low), ['low']);
      expect(ids(MatchFilter.suggestions), contains('none'));
      expect(ids(MatchFilter.suggestions), isNot(contains('gone')), reason: 'a channel the user cleared stays cleared');
    });

    test('counts can be read for one source', () {
      guide('g1', 'alpha one');
      channel('a', 'Alpha One', guide: 'g1', how: 'id');
      channel('b', 'Beta', source: 2);
      rebuildGuideHints(s.db);
      expect(counts(source: 1).total, 1);
      expect(counts(source: 2).unmatched, 1);
      expect(counts().total, 2);
    });

    test('accepting above a score links only those, and undo puts them back', () async {
      guide('g1', 'alpha one');
      guide('g2', 'beta two extra words');
      channel('high', 'Alpha One');
      channel('lower', 'Beta Two');
      channel('hand', 'Alpha One', how: 'manual');
      rebuildGuideHints(s.db);
      final scores = {for (final r in s.sql('SELECT item_id, score FROM guide_hint')) r['item_id']: r['score']};
      expect(scores['high'], 100);
      expect(scores['lower'], lessThan(90));
      expect(counts().atScore[90], 1);

      final done = acceptHints(s.db, 90);
      expect(done.map((d) => d.id), ['high']);
      expect(link('high'), {'guide_id': 'g1', 'guide_how': 'auto'}, reason: 'a bulk accept is not locked, so a refresh can still improve it');
      expect(link('lower'), {'guide_id': null, 'guide_how': null});
      expect(link('hand'), {'guide_id': null, 'guide_how': 'manual'}, reason: 'a channel cleared by hand is left alone');

      undoAccepted(s.db, done);
      expect(link('high'), {'guide_id': null, 'guide_how': null});
    });

    test('undo leaves a link the user has changed since', () {
      guide('g1', 'alpha one');
      guide('g2', 'other name');
      channel('c', 'Alpha One');
      rebuildGuideHints(s.db);
      final done = acceptHints(s.db, 90);
      s.linkGuideTo('c', 'g2');
      undoAccepted(s.db, done);
      expect(link('c'), {'guide_id': 'g2', 'guide_how': 'manual'});
    });
  });

  test('guide offsets follow the channels of a shifted source', () {
    FlutterSecureStorage.setMockInitialValues({});
    final s = quietStore(p.join(dir.path, 'o.db'), dir.path);
    addTearDown(s.dispose);
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u'), (2, 'B', 'm3u')");
    final now = nowS();
    void add(String id, int source, String guide) {
      s.db.execute("INSERT INTO item (id, source_id, kind, number, name, title, guide_id, seen_at) VALUES (?, ?, 'live', 1, ?, ?, ?, 0)", [id, source, id, id, guide]);
      s.db.execute("INSERT OR IGNORE INTO listing (guide_id, start_at, end_at, title) VALUES (?, ?, ?, 'Show')", [guide, now + 3600, now + 7200]);
    }

    add('a', 1, 'ga');
    add('b', 2, 'gb');
    int? start(String guide) => s.listings(guide, 0, now * 2).lastOrNull?['start_at'] as int?;
    int? nextAt(String id) => s.channel(id)?['next_start'] as int?;
    expect(start('ga'), now + 3600);

    s.setSourceGuideShift(1, 60);
    expect(s.sourceGuideShift(1), 60);
    expect(start('ga'), now + 7200, reason: 'every read of listing moves');
    expect(start('gb'), now + 3600, reason: 'the other source stays put');
    expect(s.sql('SELECT start_at FROM main.listing WHERE guide_id = ?', ['ga']).first['start_at'], now + 3600, reason: 'nothing stored changes');

    s.db.execute("INSERT INTO main.listing (guide_id, start_at, end_at, title) VALUES ('ga', ?, ?, 'Now')", [now - 7000, now - 3000]);
    expect(s.channel('a')?['now_title'], 'Now', reason: 'an hour later it is still on');
    s.db.execute("INSERT INTO main.listing (guide_id, start_at, end_at, title) VALUES ('gb', ?, ?, 'Over')", [now - 7000, now - 3000]);
    expect(s.channel('b')?['now_title'], isNull);
    expect(nextAt('a'), now + 7200);

    s.setGuideShift(30);
    expect(start('ga'), now + 9000, reason: 'it adds to the Guide time for everything');
    expect(start('gb'), now + 5400);

    s.setGuideShift(0);
    s.setSourceGuideShift(1, 0);
    expect(start('ga'), now + 3600);
    expect(s.sql('SELECT * FROM guide_offset'), isEmpty);
  });

  test('a source guide time moves reminders and scheduled recordings with it', () {
    FlutterSecureStorage.setMockInitialValues({});
    final s = quietStore(p.join(dir.path, 'm.db'), dir.path);
    addTearDown(s.dispose);
    final now = nowS();
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'A', 'm3u')");
    s.db.execute("INSERT INTO item (id, source_id, kind, number, name, title, guide_id, seen_at) VALUES ('c', 1, 'live', 1, 'c', 'c', 'g', 0)");
    s.db.execute("INSERT INTO listing (guide_id, start_at, end_at, title) VALUES ('g', ?, ?, 'Show')", [now + 3600, now + 7200]);
    s.db.execute("INSERT INTO reminder (kind, ref, item_id, title, at) VALUES ('programme', ?, 'c', 'Show', ?)", ['g|${now + 3600}', now + 3300]);
    s.db.execute("INSERT INTO capture (item_id, title, start_at, end_at, state) VALUES ('c', 'Show', ?, ?, 'scheduled')", [now + 3600, now + 7200]);
    s.setSourceGuideShift(1, 30);
    expect(s.sql('SELECT ref, at FROM reminder').single, {'ref': 'g|${now + 5400}', 'at': now + 5100});
    expect(s.sql('SELECT start_at, end_at FROM capture').single, {'start_at': now + 5400, 'end_at': now + 9000});
  });
}
