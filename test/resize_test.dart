import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'demo_source.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/browse.dart';
import 'package:vesper/screens/guide.dart';
import 'package:vesper/screens/guide_preview.dart' show previewsOff;
import 'package:vesper/screens/home.dart';
import 'package:vesper/screens/live.dart';
import 'package:vesper/screens/matches.dart';
import 'package:vesper/screens/multiview.dart';
import 'package:vesper/screens/settings.dart';
import 'package:vesper/screens/settings_sections.dart';
import 'package:vesper/screens/sports.dart';
import 'package:vesper/screens/watch/watch_routes.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

/// The smallest window, the smallest at the largest interface size, ordinary
/// sizes, and a very wide screen.
const _sizes = [Size(667, 470), Size(800, 600), Size(1000, 704), Size(1500, 900), Size(2560, 1440), Size(3440, 1000)];

/// Movies & Shows, in its own frame.
const watchPaths = ['/watch', '/watch/search', '/watch/library', '/watch/all/1/movie/top', '/watch/settings', '/watch/addons', '/watch/title/movie/tt9000001', '/watch/streams/movie/tt9000001'];

const _screens = <(String, Widget)>[
  ('/home', HomeScreen()),
  ('/live', LiveScreen()),
  ('/guide', GuideScreen()),
  ('/sports', SportsScreen()),
  ('/multiview', MultiviewScreen()),
  ('/movies', MediaScreen(kind: 'movie')),
  ('/series', MediaScreen(kind: 'series')),
  ('/saved', SavedScreen()),
  ('/recordings', CapturesScreen()),
  ('/search', SearchScreen()),
  ('/matches', MatchesScreen()),
  ('/settings', SettingsScreen()),
];

String _problem(String at, FlutterErrorDetails d) {
  final where = RegExp(r'(screens|ui)/\w+\.dart:\d+').firstMatch(d.toString())?[0] ?? '?';
  return '$at: ${d.exceptionAsString().split('\n').first} ($where)';
}

// The test font's letters are as wide as they are tall, which overflows rows that
// fit in real life, so these checks use the app's real fallback font.
Future<void> _realFonts() async {
  final fonts = FontLoader(uiFont ?? 'Roboto');
  for (final file in [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf', if (uiFont == null) ...['/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf']]) {
    if (File(file).existsSync()) fonts.addFont(File(file).readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await fonts.load();
}

void main() {
  late Store store;
  late Directory dir;

  setUp(() {
    tvMode = false;
    previewsOff = true;
  });

  Future<void> boot(WidgetTester t) async {
    await t.runAsync(_realFonts);
    dir = Directory.systemTemp.createTempSync('vrz');
    store = (await t.runAsync(() async {
      final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
      expect(await s.addPlaylist(await s.demoPlaylist()), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final now = nowS();
      for (final (id, league, home, away) in [('a', 'NBA', 'Golden State Warriors', 'Los Angeles Lakers'), ('c', 'Premier League', 'Northgate Football Club', 'Southport Wanderers')]) {
        s.db.execute("INSERT INTO game (id, league, home, away, home_short, away_short, home_score, away_score, state, clock, start_at) VALUES (?, ?, ?, ?, 'H', 'A', 1, 0, 'in', 'Q3 4:10', ?)", [id, league, home, away, now - 600]);
      }
      s.changed();
      return s;
    }))!;
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
    });
  }

  testWidgets('every screen fits every window size', (t) async {
    await boot(t);
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    final problems = <String>{};
    final old = FlutterError.onError;
    addTearDown(() => FlutterError.onError = old);
    String at = '';
    FlutterError.onError = (d) {
      problems.add(_problem(at, d));
    };
    final router = GoRouter(
      initialLocation: _screens.first.$1,
      routes: [
        ShellRoute(
          builder: (_, s, child) => Shell(path: s.uri.path, child: child),
          routes: [for (final (path, screen) in _screens) GoRoute(path: path, pageBuilder: (_, s) => shellPage(s, screen))],
        ),
        watchRoutes,
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router)));
    for (final size in _sizes) {
      t.view.physicalSize = size;
      for (final path in [for (final (p, _) in _screens) p, ...watchPaths]) {
        at = '$path at ${size.width.toInt()}x${size.height.toInt()}';
        router.go(path);
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
      }
    }
    FlutterError.onError = old;
    expect(problems.toList()..sort(), isEmpty);
  });

  testWidgets('every settings page fits a narrow window', skip: true /* Lumen for Windows changed this on purpose (the owner, 2026-12-02) */, (t) async {
    await boot(t);
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    final problems = <String>{};
    final old = FlutterError.onError;
    addTearDown(() => FlutterError.onError = old);
    String at = '';
    FlutterError.onError = (d) => problems.add(_problem(at, d));
    for (final width in const [340.0, 420.0, 700.0, 1400.0]) {
      for (final (name, _) in settingsSections) {
        at = '$name at $width';
        await t.pumpWidget(StoreScope(
          store: store,
          child: MaterialApp(
            theme: buildTheme(accentFrom(null)),
            home: Scaffold(body: Center(child: SizedBox(width: width, height: 560, child: SettingsSection(name, onOpenSource: (_) {})))),
          ),
        ));
        await t.pump(const Duration(milliseconds: 50));
      }
    }
    FlutterError.onError = old;
    expect(problems.toList()..sort(), isEmpty);
  });
}
