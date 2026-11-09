import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/data/title_data.dart';
import 'package:vesper/core/sources/normalize.dart';
import 'package:vesper/core/store.dart';

void main() {
  // Answers every HTTP request locally, so Store never reaches the score feed.
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;

  void channel(String id, String name, {int? group, String? title}) {
    final shown = title ?? name;
    s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, feed, seen_at) VALUES (?, 1, 'live', ?, ?, ?, ?, 0)", [id, group, name, shown, norm(shown)]);
    s.db.execute("INSERT INTO find (kind, ref, text) VALUES ('live', ?, ?)", [id, '$shown $name']);
  }

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('vsearch');
    s = Store(p.join(dir.path, 'v.db'), dir.path, p.join(dir.path, 'rec'));
  });

  setUp(() {
    for (final t in ['find', 'star', 'watched', 'follow', 'fav_sport', 'game', 'item', 'category', 'source']) {
      s.db.execute('DELETE FROM $t');
    }
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'Test', 'm3u')");
    s.db.execute("INSERT INTO category (id, source_id, kind, name, pos) VALUES (1, 1, 'live', 'US| FOX ᴴᴰ/ᴿᴬᵂ', 0), (2, 1, 'live', 'UK| SPORT', 1)");
  });

  tearDownAll(() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    s.dispose();
    dir.deleteSync(recursive: true);
  });

  List<Object?> ids(List<Map<String, Object?>> rows) => rows.map((r) => r['id']).toList();

  group('terms', () {
    test('every word may start a longer one', () {
      expect(searchTerms('Fox Sports'), '"fox"* "sports"*');
      expect(searchTerms('  '), '');
    });

    test('a number may be stuck to the word before it', () {
      expect(searchTerms('fox 5'), '("fox"* "5"*) OR ("fox5"*)');
      expect(searchTerms('fox 5 atlanta'), '("fox"* "5"* "atlanta"*) OR ("fox5"* "atlanta"*)');
    });

    test('labels lose their raised letters and leftover marks', () {
      expect(plainLabel('US| FOX ᴴᴰ/ᴿᴬᵂ ⁶⁰ᶠᵖˢ'), 'US| FOX');
    });
  });

  group('channels', () {
    test('every match can be reached, with a true count', () {
      for (var i = 0; i < 300; i++) {
        channel('s1:l$i', 'US: FOX $i', group: 1);
      }
      expect(s.searchChannels('fox', limit: 8), hasLength(8));
      expect(s.searchChannels('fox', limit: 1000), hasLength(300));
      expect(s.searchGroups('fox').single['n'], 300);
    });

    test('a number stuck to the name is found', () {
      channel('s1:a', 'FOX5 NY', group: 1);
      channel('s1:b', 'FOX 5 ATLANTA', group: 1);
      channel('s1:c', 'FOX SPORTS', group: 1);
      expect(ids(s.searchChannels('fox 5')).toSet(), {'s1:a', 's1:b'});
    });

    test('one word also matches inside a name, after whole words', () {
      channel('s1:a', '20THCENTURYFOX 4K', group: 1);
      channel('s1:b', 'FOX', group: 1);
      expect(ids(s.searchChannels('fox')), ['s1:b', 's1:a']);
      expect(s.searchChannels('fo'), hasLength(1), reason: 'too short to look inside names');
    });

    test('starred lead, then watched, then names that say it, and events last', () {
      channel('s1:event', 'George Fox University vs Whitworth', group: 2);
      s.db.execute("UPDATE item SET no_guide = 1 WHERE id = 's1:event'");
      channel('s1:plain', 'FOX', group: 1);
      channel('s1:later', 'THE BIG FOX', group: 1);
      channel('s1:seen', 'BLUE FOX', group: 1);
      channel('s1:star', 'RED FOX', group: 1);
      s.db.execute("INSERT INTO star (item_id, at) VALUES ('s1:star', 1)");
      s.db.execute("INSERT INTO watched (item_id, at) VALUES ('s1:seen', 1)");
      expect(ids(s.searchChannels('fox')), ['s1:star', 's1:seen', 's1:plain', 's1:later', 's1:event']);
    });

    test('a group narrows the list and is counted', () {
      channel('s1:a', 'FOX 1', group: 1);
      channel('s1:b', 'FOX 2', group: 1);
      channel('s1:c', 'FOX 3', group: 2);
      expect(s.searchGroups('fox').map((g) => (g['id'], g['n'])), [(1, 2), (2, 1)]);
      expect(ids(s.searchChannels('fox', group: 2)), ['s1:c']);
    });

    test('a hidden group stays out of the list and the counts', () {
      channel('s1:a', 'FOX 1', group: 1);
      channel('s1:b', 'FOX 2', group: 2);
      s.db.execute('UPDATE category SET hidden = 1 WHERE id = 2');
      expect(ids(s.searchChannels('fox')), ['s1:a']);
      expect(s.searchGroups('fox'), hasLength(1));
      s.db.execute('UPDATE category SET hidden = 0 WHERE id = 2');
    });
  });

  group('favorites', () {
    void game(String id, String sport, String league, String home, String away) {
      s.db.execute("INSERT INTO game (id, sport, league, home, away, state, start_at, kind) VALUES (?, ?, ?, ?, ?, 'pre', ?, 'team')", [id, sport, league, home, away, DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600]);
    }

    test('followed teams lead, then favorite sports, then the rest', () {
      game('a', 'Basketball', 'NBA', 'Hawks', 'Bulls');
      game('b', 'Tennis', 'ATP', 'Ana', 'Ben');
      game('c', 'Soccer', 'La Liga', 'Getafe', 'Osasuna');
      s.toggleFavoriteSport('Tennis');
      s.toggleFollow(gameKeys(s.game('c')!).first);
      final b = s.board();
      final all = [...b.live, ...b.later, ...b.soon].map((g) => g['id']).toList();
      expect(all, ['c', 'b', 'a']);
      expect(s.yourGames(b).map((g) => g['id']), ['c']);
    });

    test('a sport turns off again, and is kept per person', () {
      s.toggleFavoriteSport('Golf');
      expect(s.favoriteSports, ['Golf']);
      s.toggleFavoriteSport('Golf');
      expect(s.favoriteSports, isEmpty);
    });
  });
}
