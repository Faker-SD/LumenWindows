import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'demo_source.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/browse.dart';
import 'package:vesper/screens/guide.dart';
import 'package:vesper/screens/home.dart';
import 'package:vesper/screens/live.dart';
import 'package:vesper/screens/multiview.dart';
import 'package:vesper/screens/settings.dart';
import 'package:vesper/screens/sports.dart';
import 'package:vesper/ui/look.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  testWidgets('every screen lays out with demo data', (t) async {
    final dir = Directory.systemTemp.createTempSync('vs');
    t.view.physicalSize = const Size(1500, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final store = (await t.runAsync(() async {
      await _font(uiFont!, [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\seguisb.ttf', r'C:\Windows\Fonts\segoeuib.ttf']);
      await _font('MaterialIcons', [r'C:\Users\benbn\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf']);
      final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
      expect(await s.addPlaylist(await s.demoPlaylist()), isNull);
      expect(s.channelCount(), 5);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final now = nowS();
      for (final (id, league, home, away, hs, as0, h, a, net, c) in [
        ('a', 'NBA', 'Golden State Warriors', 'Los Angeles Lakers', 'GS', 'LAL', '88', '84', 'Open Sport, Daily News', 'Q3 4:10'),
        ('b', 'NBA', 'City Lights', 'Lake Kings', 'CTY', 'LKE', '88', '91', 'Open Sport', 'Q4 2:40'),
        ('c', 'Premier League', 'Northgate FC', 'Southport', 'NOR', 'SOU', '1', '1', 'Daily News', "62'"),
      ]) {
        s.db.execute("INSERT INTO game (id, league, home, away, home_short, away_short, home_score, away_score, state, clock, start_at, networks) VALUES (?,?,?,?,?,?,?,?,'in',?,?,?)", [id, league, home, away, hs, as0, h, a, c, now, net]);
      }
      s.db.execute("UPDATE game SET sport = CASE league WHEN 'NBA' THEN 'Basketball' ELSE 'Soccer' END, kind = 'team'");
      for (final (id, away, home, al, hl) in [('t1', 'Northwind Vale', 'Tomas Berg', '6,3,4', '4,6,2'), ('t2', 'Elena Moss', 'Ines Duarte', '7(4),5', '6(2),4')]) {
        s.db.execute("INSERT INTO game (id, league, sport, kind, event, round, draw, home, away, away_lines, home_lines, state, clock, start_at) VALUES (?, 'ATP', 'Tennis', 'duel', 'Harbour City Open', 'Quarterfinal', 'Singles', ?, ?, ?, ?, 'in', 'Set 3', ?)", [id, home, away, al, hl, now]);
      }
      s.db.execute("INSERT INTO game (id, league, sport, kind, event, round, state, clock, start_at, leader) VALUES ('r1', 'Formula 1', 'Racing', 'field', 'Coastal Grand Prix', 'Race', 'in', 'Lap 31', ?, 'A. Driver')", [now]);
      return s;
    }))!;

    final screens = <String, Widget>{
      'home': const HomeScreen(),
      'live': const LiveScreen(),
      'guide': const GuideScreen(),
      'movies': const MediaScreen(kind: 'movie'),
      'series': const MediaScreen(kind: 'series'),
      'sports': const SportsScreen(),
      'saved': const SavedScreen(),
      'clips': const CapturesScreen(),
      'search': const SearchScreen(),
      'answer': const SearchScreen(initial: 'dubs'),
      'multi': const MultiviewScreen(),
      'settings': const SettingsScreen(),
    };
    for (final e in screens.entries) {
      await t.pumpWidget(
        StoreScope(
          store: store,
          child: MaterialApp(
            key: ValueKey(e.key),
            debugShowCheckedModeBanner: false,
            theme: buildTheme(accentFrom(null)),
            home: Shell(path: '/${e.key}', child: e.value),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull, reason: e.key);
      // The images show the time, so they are refreshed on request and never compared.
      if (autoUpdateGoldenFiles) await expectLater(find.byType(Shell), matchesGoldenFile('previews/${e.key}.png'));
    }
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async {
      store.dispose();
    });
  });
}
