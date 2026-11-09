import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/data/title_data.dart';
import 'package:vesper/core/sources/normalize.dart';
import 'package:vesper/core/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('hasWords', () {
    test('every word must be there, in any column', () {
      expect(hasWords('lakers warriors', ['Golden State Warriors', 'Los Angeles Lakers']), isTrue);
      expect(hasWords('lakers celtics', ['Golden State Warriors', 'Los Angeles Lakers']), isFalse);
    });
    test('ignores case and accents, and nothing asked matches all', () {
      expect(hasWords('atletico', ['Atlético Madrid']), isTrue);
      expect(hasWords('', ['anything']), isTrue);
      expect(hasWords('fox', [null, 'FOX Sports 1']), isTrue);
    });
  });

  test('a board narrows by team, league, event and who shows it', () {
    Map<String, Object?> game(String home, String away, String league, {String? event, String? networks}) => {'home': home, 'away': away, 'league': league, 'event': event, 'networks': networks, 'sport': 'Basketball'};
    final b = Board([game('Golden State Warriors', 'Los Angeles Lakers', 'NBA', networks: 'TNT')], [game('Boston Celtics', 'Miami Heat', 'NBA')], [], [game('Sinner', 'Alcaraz', 'ATP', event: 'Paris Masters')]);
    expect(b.matching('warriors').all.length, 1);
    expect(b.matching('nba').all.length, 2);
    expect(b.matching('tnt').all.length, 1);
    expect(b.matching('paris').all.length, 1);
    expect(b.matching('warriors').live.length, 1, reason: 'a game stays in its own section');
    expect(b.matching('nobody').all, isEmpty);
  });

  group('mediaFind', () {
    late Directory dir;
    late Store s;

    void title(String id, String name, {String kind = 'movie', int cat = 1, String? key}) {
      s.db.execute("INSERT INTO item (id, source_id, kind, category_id, name, title, title_key, seen_at) VALUES (?, 1, ?, ?, ?, ?, ?, 0)", [id, kind, cat, name, name, key]);
      s.db.execute('INSERT INTO find (kind, ref, text) VALUES (?, ?, ?)', [kind, id, name]);
    }

    setUpAll(() {
      dir = Directory.systemTemp.createTempSync('vfind');
      s = Store(p.join(dir.path, 'v.db'), dir.path, p.join(dir.path, 'rec'));
      s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'Test', 'm3u')");
      s.db.execute("INSERT INTO category (id, source_id, kind, name, pos) VALUES (1, 1, 'movie', 'One', 0), (2, 1, 'movie', 'Two', 1), (3, 1, 'series', 'Three', 2)");
      title('a', 'The Long Road Home');
      title('b', 'Long Road', cat: 2);
      title('c', 'Long Road 4K', key: 'long road|0');
      title('d', 'Long Road HD', key: 'long road|0');
      title('e', 'Long Road', kind: 'series', cat: 3);
    });

    tearDownAll(() async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      s.dispose();
      dir.deleteSync(recursive: true);
    });

    test('finds one kind, shortest names first, with art columns', () {
      final rows = s.mediaFind('movie', 'long road');
      expect(rows.first['title'], 'Long Road');
      expect(rows.last['title'], 'The Long Road Home');
      expect(rows.first.containsKey('logo'), isTrue);
      expect(rows.any((r) => r['id'] == 'e'), isFalse, reason: 'series stay on Series');
    });

    test('copies of one title count once', () {
      expect(s.mediaFind('movie', 'long road').where((r) => r['title_key'] == 'long road|0').length, 1);
    });

    test('stays inside the group that is open', () {
      expect([for (final r in s.mediaFind('movie', 'long road', category: 2)) r['id']], ['b']);
    });

    test('nothing asked and nothing found are both empty', () {
      expect(s.mediaFind('movie', ''), isEmpty);
      expect(s.mediaFind('movie', 'nothing like this'), isEmpty);
    });
  });
}
