import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/brain/lumen_picks.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/screens/feed_search.dart';
import 'package:vesper/screens/game_feeds.dart' show bestMatchOf;

// The channel named for the game plays before the ones the owner put by hand, which stay after it (2026-12-26).
void main() {
  test('THIS GAME first and by itself, then the owner\'s, none taken out', () {
    final dir = Directory.systemTemp.createTempSync('own');
    final s = Store(p.join(dir.path, 'v.db'), dir.path, p.join(dir.path, 'rec'));
    addTearDown(() {
      s.dispose();
      dir.deleteSync(recursive: true);
    });
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'L', 'm3u')");
    for (final (i, n) in ['SKY SPORTS MAIN EVENT', 'TNT SPORTS 1', 'PPV 07: Aston Villa vs Leeds United'].indexed) {
      s.db.execute("INSERT INTO item (id, source_id, kind, name, title, seen_at) VALUES (?, 1, 'live', ?, ?, 0)", ['c$i', n, n]);
    }
    s.db.execute(
      "INSERT INTO game (id, league, sport, kind, home, away, state, clock, start_at) VALUES ('g', 'Premier League', 'Soccer', 'team', 'Aston Villa', 'Leeds United', 'in', '30''', ?)",
      [nowS() - 1800],
    );
    s.setPref(lumenSportsPref, jsonEncode({
      'sports_order:Premier League': ['n:tnt sports 1'],
      'sports_pins': ['n:sky sports main event\tleague:Premier League'],
    }));
    final got = gameFeeds(s, s.game('g')!);
    final names = [for (final f in got) f.title];
    expect(names.first, contains('Aston Villa'), reason: '$names');
    expect(names[1], contains('TNT'), reason: '$names');
    expect(names.join(), contains('SKY'), reason: '$names');
    expect(bestMatchOf(got).title, contains('Aston Villa'));
  });
}
