import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/linker.dart';
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/guide_data.dart';
import 'package:vesper/core/data/guide_review.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;

  int addGroup(String name, {int hidden = 0}) {
    s.db.execute("INSERT INTO category (source_id, kind, name, hidden) VALUES (1, 'live', ?, ?)", [name, hidden]);
    return s.db.lastInsertRowId;
  }

  void channel(String id, String title, {int? number, int? cat, String? guide, String? how, int hidden = 0, int source = 1}) => s.db.execute(
    "INSERT INTO item (id, source_id, kind, category_id, number, name, title, guide_id, guide_how, feed, hidden, seen_at) VALUES (?, ?, 'live', ?, ?, ?, ?, ?, ?, ?, ?, 0)",
    [id, source, cat, number, title, title, guide, how, title.toLowerCase(), hidden],
  );

  void show(String guide, int start, int end, String title, [String? blurb]) =>
      s.db.execute('INSERT INTO listing (guide_id, start_at, end_at, title, blurb) VALUES (?, ?, ?, ?, ?)', [guide, start, end, title, blurb]);

  List<String> ids(List<Row0> rows) => [for (final r in rows) r['id'] as String];

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('vc');
    s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });

  tearDownAll(() {
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  setUp(() {
    s.db.execute('''
      DELETE FROM item; DELETE FROM category; DELETE FROM source; DELETE FROM listing;
      DELETE FROM guide_name; DELETE FROM star; DELETE FROM watched;
      INSERT INTO source (id, name, type) VALUES (1, 'one', 'm3u'), (2, 'two', 'm3u');
    ''');
  });

  group('channel lists', () {
    test('page in number order and leave out hidden channels and groups', () {
      final news = addGroup('News');
      final gone = addGroup('Gone', hidden: 1);
      channel('a', 'Alpha', number: 2, cat: news);
      channel('b', 'Bravo', number: 1, cat: news);
      channel('c', 'Charlie', number: 3, hidden: 1);
      channel('d', 'Delta', number: 4, cat: gone);
      const all = ChannelView();
      expect(s.channelTotal(all), 2);
      expect(ids(s.channelPage(all, limit: 1)), ['b']);
      expect(ids(s.channelPage(all, limit: 1, offset: 1)), ['a']);
      expect(s.isVisible('a'), isTrue);
      expect(s.isVisible('c'), isFalse);
    });

    test('filter by group, stars, guide and text, including custom names', () {
      final news = addGroup('News');
      channel('a', 'Alpha', number: 1, cat: news, guide: 'g');
      channel('b', 'Bravo', number: 2);
      show('g', 100, 200, 'Show');
      s.toggleStar('b');
      s.renameChannel('a', 'My 100%_News');
      expect(ids(s.channelPage(ChannelView(group: news), limit: 9)), ['a']);
      expect(ids(s.channelPage(const ChannelView(starred: true), limit: 9)), ['b']);
      expect(ids(s.channelPage(const ChannelView(guidedOnly: true), limit: 9)), ['a']);
      expect(ids(s.channelPage(const ChannelView(filter: '100%_n'), limit: 9)), ['a']);
      expect(s.channelTotal(const ChannelView(filter: '%')), 1, reason: 'a literal percent, not a wildcard');
    });

    test('recent lists the latest watch first', () {
      channel('a', 'Alpha', number: 1);
      channel('b', 'Bravo', number: 2);
      channel('c', 'Charlie', number: 3);
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('a', 10), ('b', 20)");
      expect(ids(s.channelPage(const ChannelView(recent: true), limit: 9)), ['b', 'a']);
    });

    test('channelRows keeps the requested order and adds display fields', () {
      final news = addGroup('News');
      channel('a', 'Alpha', number: 1, cat: news, guide: 'g', how: 'name');
      channel('b', 'Bravo', number: 2);
      show('g', 100, 200, 'Show');
      s.renameChannel('b', 'Better');
      final rows = s.channelRows(['b', 'missing', 'a']);
      expect(ids(rows), ['b', 'a']);
      expect(rows[0]['label'], 'Better');
      expect(rows[0]['title'], 'Better');
      expect(rows[0]['has_guide'], 0);
      expect(rows[1]['label'], 'Alpha');
      expect(rows[1]['group_name'], 'News');
      expect(rows[1]['guide_how'], 'name');
      expect(rows[1]['has_guide'], 1);
    });

    test('renaming to nothing or the original name removes the custom name', () {
      channel('a', 'Alpha', number: 1);
      s.renameChannel('a', '  Mine ');
      expect(s.channelRow('a')!['custom_name'], 'Mine');
      s.renameChannel('a', '   ');
      expect(s.channelRow('a')!['custom_name'], isNull);
      s.renameChannel('a', 'Mine');
      s.renameChannel('a', 'Alpha');
      expect(s.channelRow('a')!['custom_name'], isNull);
    });
  });

  group('jumping to a number', () {
    test('gives the row index within the current list', () {
      final news = addGroup('News');
      channel('a', 'A', number: 5, cat: news);
      channel('b', 'B', number: 7);
      channel('c', 'C', number: 9, cat: news);
      expect(s.channelJump(9, const ChannelView()), (id: 'c', index: 2));
      expect(s.channelJump(9, ChannelView(group: news)), (id: 'c', index: 1));
      expect(s.channelJump(7, ChannelView(group: news)), isNull);
      expect(s.channelJump(8, const ChannelView()), isNull);
    });

    test('with two sources takes the first and matches its page position', () {
      channel('x', 'X', number: 1, source: 2);
      channel('y', 'Y', number: 1);
      channel('z', 'Z', number: 2);
      final hit = s.channelJump(2, const ChannelView())!;
      expect(ids(s.channelPage(const ChannelView(), limit: 1, offset: hit.index)), [hit.id]);
      expect(s.channelJump(1, const ChannelView())!.id, 'y');
    });

    test('channels without a number sort first and still count', () {
      channel('n', 'None');
      channel('a', 'A', number: 3);
      expect(s.channelJump(3, const ChannelView()), (id: 'a', index: 1));
    });

    test('has no position in a list ordered by something else', () {
      channel('a', 'A', number: 3);
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('a', 1)");
      expect(s.channelJump(3, const ChannelView(recent: true)), isNull);
    });
  });

  group('previews', () {
    test('never add to or reorder watch history', () async {
      channel('new', 'New', number: 1);
      channel('old', 'Old', number: 2);
      s.db.execute("UPDATE item SET url = 'http://test.invalid/s'");
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('old', 5)");
      await s.previewChannel('new');
      await s.previewChannel('old');
      expect(s.sql('SELECT item_id, at FROM watched'), [{'item_id': 'old', 'at': 5}]);
      await s.playChannel('new');
      expect(s.channelTotal(const ChannelView(recent: true)), 2);
    });
  });

  group('hiding', () {
    test('channels restore and show in the hidden list, paged', () {
      channel('a', 'Alpha', number: 1);
      channel('b', 'Bravo', number: 2);
      s.hideChannel('a');
      s.hideChannel('b');
      expect(s.channelTotal(const ChannelView()), 0);
      expect(s.hiddenChannelCount(), 2);
      expect(ids(s.hiddenChannels(limit: 1, offset: 1)), ['b']);
      s.restoreChannel('a');
      expect(ids(s.channelPage(const ChannelView(), limit: 9)), ['a']);
    });

    test('groups hide together and restore, and groups you watch sort last', () {
      final seen = addGroup('US | News');
      final never = addGroup('US | Sports');
      channel('a', 'A', cat: seen);
      channel('b', 'B', cat: never);
      channel('c', 'C', cat: never);
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('a', 1)");
      expect(s.cleanupGroups().map((g) => g['id']), [never, seen]);
      expect(s.cleanupGroups().first['n'], 2);
      s.hideGroups([seen, never]);
      expect(s.channelTotal(const ChannelView()), 0);
      expect(s.hiddenGroups().map((g) => g['n']), [1, 2]);
      s.restoreGroups([never]);
      expect(s.channelTotal(const ChannelView()), 2);
    });
  });

  group('sorting groups for clean up', () {
    test('reads country and language prefixes', () {
      expect(groupPrefix('US | News'), 'US');
      expect(groupPrefix('|UK| Sports'), 'UK');
      expect(groupPrefix('[DE] Filme'), 'DE');
      expect(groupPrefix('FR: Cinema'), 'FR');
      expect(groupPrefix('AR - beIN'), 'AR');
      expect(groupPrefix('USA / Local'), 'USA');
    });
    test('ignores words and labels that are not countries', () {
      for (final n in ['News', 'Sports HD', 'Sky - Movies', 'HD | Local', 'VIP: Extra', 'NBA: League Pass', '4K | Films']) {
        expect(groupPrefix(n), isNull, reason: n);
      }
    });
    test('reads the kind from whole words', () {
      expect(groupKind('US | Sports HD'), 'Sports');
      expect(groupKind('Kids Movies'), 'Kids');
      expect(groupKind('UK: News 24'), 'News');
      expect(groupKind('24/7 Sitcoms'), 'Events and 24/7');
      expect(groupKind('Newsletter Reruns'), isNull);
      expect(groupKind('Local Channels'), isNull);
    });
    test('buckets put the largest first and can require several groups', () {
      final rows = <Row0>[
        {'id': 1, 'name': 'US | News', 'n': 5, 'watched': 1},
        {'id': 2, 'name': 'US | Film', 'n': 5, 'watched': 0},
        {'id': 3, 'name': 'DE | News', 'n': 100, 'watched': 0},
        {'id': 4, 'name': 'Other', 'n': 1000, 'watched': 0},
      ];
      final loose = bucketGroups(rows, groupPrefix);
      expect(loose.map((b) => b.label), ['DE', 'US']);
      expect(loose[1].channels, 10);
      expect(loose[1].watched, 1);
      expect(loose[1].ids, {1, 2});
      expect(bucketGroups(rows, groupPrefix, minGroups: 2).map((b) => b.label), ['US']);
    });
  });

  group('guide days', () {
    final noon = DateTime(2026, 11, 3, 12).millisecondsSinceEpoch ~/ 1000;
    final today = dayStart(noon);

    test('are just today with no guide', () => expect(s.guideDays(noon), [today]));

    test('reach a day back and through the last listing', () {
      show('g', today - 3600, today - 1800, 'Late show');
      show('g', dayAfter(today, 2) + 60, dayAfter(today, 2) + 3600, 'Far ahead');
      expect(s.guideDays(noon), [dayAfter(today, -1), today, dayAfter(today), dayAfter(today, 2)]);
    });

    test('do not run on forever from one bad listing', () {
      show('g', today + 86400 * 400, today + 86400 * 401, 'Bad data');
      expect(s.guideDays(noon).length, lessThanOrEqualTo(30));
    });

    test('label the near days in words', () {
      expect(dayLabel(today, today), 'Today');
      expect(dayLabel(dayAfter(today), today), 'Tomorrow');
      expect(dayLabel(dayAfter(today, -1), today), 'Yesterday');
      expect(dayLabel(dayAfter(today, 3), today), 'Fri 6');
    });

    test('step by the calendar across a clock change', () {
      for (var d = DateTime(2026, 1, 1); d.year == 2026; d = DateTime(d.year, d.month, d.day + 1)) {
        final at = d.millisecondsSinceEpoch ~/ 1000;
        expect(dayAfter(dayStart(at)), DateTime(d.year, d.month, d.day + 1).millisecondsSinceEpoch ~/ 1000);
      }
    });
  });

  group('listings', () {
    test('a programme carries its description', () {
      show('g', 100, 200, 'Show', 'About it');
      expect(s.programme('g', 100)!['blurb'], 'About it');
      expect(s.programme('g', 101), isNull);
    });

    test('on now ignores a show that has ended', () {
      final now = nowS();
      show('g', now - 7200, now - 3600, 'Over');
      expect(s.onNowTitle('g'), isNull);
      show('g', now - 60, now + 60, 'Current');
      expect(s.onNowTitle('g'), 'Current');
    });
  });

  group('review filters and coverage', () {
    setUp(() {
      channel('solid', 'Solid', number: 1, guide: 'g1', how: 'id');
      channel('weak', 'Weak', number: 2, guide: 'g2', how: 'token');
      channel('mine', 'Mine', number: 3, guide: 'g3', how: 'manual');
      channel('none', 'None', number: 4);
      // The provider named a guide id the guide doesn't have.
      channel('stale', 'Stale', number: 5, guide: 'missing');
      channel('hide', 'Hide', number: 6, hidden: 1);
      for (final g in ['g1', 'g2', 'g3']) {
        show(g, 100, 200, 'Show');
      }
    });

    List<String> list(MatchFilter f) => ids(s.channelPage(ChannelView(where: matchClause(f), caredFirst: true), limit: 50));

    test('coverage counts visible channels and treats a dead link as unmatched', () {
      final c = matchCounts(s.db);
      expect((c.total, c.matched, c.low, c.hand, c.unmatched, c.needing), (5, 3, 1, 1, 2, 5));
    });

    test('filters split rows the same way', () {
      expect(list(MatchFilter.unmatched), ['none', 'stale']);
      expect(list(MatchFilter.low), ['weak']);
      expect(list(MatchFilter.all), hasLength(5));
    });

    test('channels you star or watch come first', () {
      s.toggleStar('stale');
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('mine', 9), ('weak', 12)");
      expect(list(MatchFilter.all), ['stale', 'weak', 'mine', 'solid', 'none']);
    });

    test('coverage of nothing is zero', () {
      s.db.execute('DELETE FROM item');
      final c = matchCounts(s.db);
      expect((c.total, c.matched, c.needing), (0, 0, 0));
    });
  });

  group('link words', () {
    test('every way of linking has plain words and a strength', () {
      for (final (how, bars) in [('manual', 3), ('id', 3), ('id_norm', 2), ('name', 2), ('name_bare', 2), ('token', 1)]) {
        final l = guideLink(how: how, guideId: 'g', listed: true);
        expect(l.bars, bars, reason: how);
        expect(l.words, allOf(endsWith('.'), isNot(contains('_'))));
      }
    });
    test('an empty link never claims strength', () {
      expect(guideLink(listed: false).bars, 0);
      expect(guideLink(how: 'id', guideId: 'g', listed: false).bars, 0);
      expect(guideLink(how: 'manual', listed: false).words, contains('Cleared'));
    });
  });

  group('suggestions', () {
    final index = GuideIndex([('espn', 'espn.us'), ('espn 2', 'espn2.us'), ('espn 2 hd', 'espn2.us'), ('fox news', 'fox.us'), ('news 12', 'news12.us')]);

    test('rank the closest name first, once per guide', () {
      final hits = index.suggest('espn 2');
      expect(hits.first.guideId, 'espn2.us');
      expect(hits.first.score, 100);
      expect(hits.map((h) => h.guideId).toSet(), hasLength(hits.length));
    });
    test('skip the guide already linked', () => expect(index.suggest('espn 2', except: 'espn2.us').first.guideId, 'espn.us'));
    test('leave out names sharing too little', () => expect(index.suggest('sky news arabia extra'), isEmpty));
    test('have nothing for an unknown or empty name', () {
      expect(index.suggest('zzz'), isEmpty);
      expect(index.suggest(''), isEmpty);
    });
    test('still work when a word is in every guide name', () {
      final big = GuideIndex([for (var i = 0; i < 5000; i++) ('sports $i', 'g$i'), ('fox sports', 'fox')]);
      expect(big.suggest('fox sports').first.guideId, 'fox');
    });
    test('load from the database off the UI isolate, keeping only guides with listings', () async {
      s.db.execute("INSERT INTO guide_name (name, guide_id) VALUES ('alpha news', 'g1'), ('alpha empty', 'g2')");
      show('g1', 100, 200, 'Show');
      final hits = (await loadGuideIndex(s.dbPath)).suggest('alpha');
      expect(hits.map((h) => h.guideId), ['g1']);
    });
  });

  group('changing a guide link', () {
    setUp(() {
      channel('a', 'Alpha', number: 1, guide: 'g1', how: 'token');
      s.db.execute("INSERT INTO guide_name (name, guide_id) VALUES ('alpha', 'g2'), ('beta one', 'g9')");
      show('g1', 100, 200, 'One');
      show('g2', nowS() - 60, nowS() + 600, 'Two');
    });

    Row0 row() => s.sql("SELECT guide_id, guide_how FROM item WHERE id = 'a'").first;

    test('picked links survive the linker', () {
      s.linkGuideTo('a', 'g9');
      linkGuide(s.db, 1);
      expect(row(), {'guide_id': 'g9', 'guide_how': 'manual'});
    });
    test('locking keeps the current link and marks it yours', () {
      s.lockGuideLink('a');
      expect(row(), {'guide_id': 'g1', 'guide_how': 'manual'});
    });
    test('a cleared link stays cleared after a refresh', () {
      s.clearGuideLink('a');
      linkGuide(s.db, 1);
      expect(row(), {'guide_id': null, 'guide_how': 'manual'});
    });
    test('unlocking hands the channel back to the linker', () {
      s.clearGuideLink('a');
      s.unlockGuideLink('a');
      linkGuide(s.db, 1);
      expect(row(), {'guide_id': 'g2', 'guide_how': 'name'});
    });
    test('search matches all words and shows what is on', () {
      final hits = s.searchGuide('ALPHA');
      expect(hits.single['guide_id'], 'g2');
      expect(hits.single['now_title'], 'Two');
      expect(s.searchGuide('one beta'), isEmpty, reason: 'words keep their order');
      expect(s.searchGuide('beta one').single['guide_id'], 'g9');
      expect(s.searchGuide('   '), isEmpty);
    });
  });

  test('stays quick at 50,000 channels', () {
    s.db.execute('BEGIN');
    for (var i = 0; i < 400; i++) {
      s.db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (?, 1, 'live', ?)", [1000 + i, 'Group $i']);
    }
    final add = s.db.prepare("INSERT INTO item (id, source_id, kind, category_id, number, name, title, guide_id, feed, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, ?, ?, 0)");
    final show = s.db.prepare('INSERT INTO listing (guide_id, start_at, end_at, title) VALUES (?, ?, ?, ?)');
    final now = nowS();
    for (var i = 0; i < 50000; i++) {
      add.execute(['c$i', 1000 + i % 400, i, 'Channel $i', 'Channel $i', i % 2 == 0 ? 'g$i' : null, 'channel $i']);
    }
    for (var g = 0; g < 10000; g += 2) {
      for (var h = 0; h < 96; h++) {
        show.execute(['g$g', now + h * 1800, now + (h + 1) * 1800, 'Show $h']);
      }
    }
    add.close();
    show.close();
    s.db.execute('COMMIT');

    int ms(void Function() f) {
      final w = Stopwatch()..start();
      f();
      return w.elapsedMilliseconds;
    }

    final timings = {
      'page': ms(() => s.channelPage(const ChannelView(), limit: 200)),
      'deep page': ms(() => s.channelPage(const ChannelView(), limit: 200, offset: 49000)),
      'guided total': ms(() => s.channelTotal(const ChannelView(guidedOnly: true))),
      'jump': ms(() => s.channelJump(49999, const ChannelView())),
      'filter': ms(() => s.channelTotal(const ChannelView(filter: '4999'))),
      'groups': ms(() => s.categories('live')),
      'cleanup': ms(() => s.cleanupGroups()),
      'coverage': ms(() => matchCounts(s.db)),
      'review page': ms(() => s.channelPage(ChannelView(where: matchClause(MatchFilter.unmatched), caredFirst: true), limit: 40)),
      'days': ms(() => s.guideDays()),
      'lane': ms(() => s.listings('g10', now, now + 86400)),
    };
    // ignore: avoid_print
    print(timings);
    for (final e in timings.entries) {
      expect(e.value, lessThan(600), reason: e.key);
    }
    expect(s.channelTotal(const ChannelView()), 50000);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
