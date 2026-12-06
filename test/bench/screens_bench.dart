// Times every main screen on a fake account the size of a very large real one:
// entering it, and rebuilding it when the store changes.
//   flutter test test/bench/screens_bench.dart --plain-name bench
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/db.dart';
import 'package:vesper/core/importer.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/main.dart';
import 'package:vesper/screens/browse.dart';
import 'package:vesper/screens/guide.dart';
import 'package:vesper/screens/guide_preview.dart' show previewsOff;
import 'package:vesper/screens/home.dart';
import 'package:vesper/screens/live.dart';
import 'package:vesper/screens/sports.dart';
import 'package:vesper/ui/look.dart';
import 'package:vesper/ui/tv.dart';

const _channels = 57000;
const _movies = 186000;
const _shows = 42000;
const _groups = 320;

const _words = ['Night', 'River', 'Glass', 'Empire', 'Winter', 'Hollow', 'Signal', 'Harbor', 'Crown', 'Falling', 'Ember', 'Stone'];
const _tags = ['UK', 'US', 'FR', 'DE', 'AR', 'ES', 'IT', 'NL'];

String _name(Random r) => '${_tags[r.nextInt(_tags.length)]}: ${_words[r.nextInt(_words.length)]} ${_words[r.nextInt(_words.length)]} ${r.nextInt(900)}';
List<int> _json(Object? v) => utf8.encode(jsonEncode(v));

Map<String, List<int>> _replies() {
  final r = Random(7);
  List<Map<String, Object?>> cats(String kind) => [for (var i = 0; i < _groups; i++) {'category_id': '$i', 'category_name': '${_tags[i % _tags.length]} | $kind ${_words[i % _words.length]} $i'}];
  return {
    '': _json({'user_info': {'auth': 1, 'status': 'Active'}, 'server_info': {'timestamp_now': 1793500000, 'time_now': '2026-11-01 12:00:00'}}),
    'get_live_categories': _json(cats('Live')),
    'get_vod_categories': _json(cats('Movies')),
    'get_series_categories': _json(cats('Series')),
    'get_live_streams': _json([for (var i = 0; i < _channels; i++) {'num': i + 1, 'name': _name(r), 'stream_id': i + 1, 'epg_channel_id': 'ch$i.fixture', 'category_id': '${i % _groups}'}]),
    'get_vod_streams': _json([for (var i = 0; i < _movies; i++) {'name': _name(r), 'stream_id': i + 1, 'rating': '7.1', 'added': '${1700000000 + i}', 'category_id': '${i % _groups}', 'container_extension': 'mkv'}]),
    'get_series': _json([for (var i = 0; i < _shows; i++) {'name': _name(r), 'series_id': i + 1, 'rating': '7.4', 'last_modified': '${1700000000 + i}', 'category_id': '${i % _groups}'}]),
  };
}

List<int> _guide() {
  final b = StringBuffer('<tv>');
  String t(int s) {
    final d = DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}${two(d.month)}${two(d.day)}${two(d.hour)}${two(d.minute)}00 +0000';
  }

  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  for (var i = 0; i < 3400; i++) {
    b.write('<channel id="ch$i.fixture"><display-name>Channel $i</display-name></channel>');
    for (var n = 0; n < 57; n++) {
      final s = now - 3600 + n * 1800;
      b.write('<programme start="${t(s)}" stop="${t(s + 1800)}" channel="ch$i.fixture"><title>${_words[n % _words.length]} Hour $n</title><desc>A small harbor town.</desc></programme>');
    }
  }
  b.write('</tv>');
  return utf8.encode(b.toString());
}

Future<void> _fonts() async {
  final f = FontLoader(uiFont ?? 'Roboto');
  for (final file in [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf', if (uiFont == null) ...['/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf']]) {
    if (File(file).existsSync()) f.addFont(File(file).readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await f.load();
}

void main() {
  testWidgets('bench screens', (t) async {
    tvMode = false;
    previewsOff = true;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1500, 900);
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('vscreens');
    final path = p.join(dir.path, 'v.db');
    final store = (await t.runAsync(() async {
      await _fonts();
      final db = openDb(path, profile: false);
      db.execute("INSERT INTO source (id, name, type, host, username) VALUES (1, 'Bench', 'xtream', 'x', 'u')");
      db.close();
      final replies = _replies();
      final guide = _guide();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((q) async {
        final body = q.uri.path == '/xmltv.php' ? guide : replies[q.uri.queryParameters['action'] ?? ''] ?? utf8.encode('[]');
        q.response.headers.contentLength = body.length;
        q.response.add(body);
        await q.response.close();
      });
      await for (final _ in runImport(ImportJob(dbPath: path, sourceId: 1, type: 'xtream', host: 'http://127.0.0.1:${server.port}', username: 'u', password: 'p'))) {}
      await server.close(force: true);
      final s = Store(path, dir.path, dir.path);
      // Enough to feel: someone who stars everything they like for a year.
      for (final kind in const ['live', 'movie', 'series']) {
        for (final r in s.db.select('SELECT id FROM item WHERE kind = ? LIMIT 150', [kind])) {
          s.db.execute('INSERT OR IGNORE INTO star (item_id, at) VALUES (?, 1)', [r['id']]);
        }
      }
      return s;
    }))!;
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async => store.dispose());
    });
    const screens = <(String, Widget)>[
      ('/home', HomeScreen()),
      ('/live', LiveScreen()),
      ('/guide', GuideScreen()),
      ('/movies', MediaScreen(kind: 'movie')),
      ('/series', MediaScreen(kind: 'series')),
      ('/sports', SportsScreen()),
      ('/search', SearchScreen()),
      ('/saved', SavedScreen()),
    ];
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        ShellRoute(
          builder: (_, s, child) => Shell(path: s.uri.path, child: child),
          routes: [for (final (path, screen) in screens) GoRoute(path: path, pageBuilder: (_, s) => shellPage(s, screen))],
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp.router(theme: buildTheme(accentFrom(null)), routerConfig: router)));
    await t.pump();
    final old = FlutterError.onError;
    FlutterError.onError = (_) {};
    for (final pass in [1, 2, 3]) {
      stdout.writeln('--- pass $pass');
      for (final (path, _) in screens) {
        final w = Stopwatch()..start();
        router.go(path);
        await t.pump();
        final enter = w.elapsedMilliseconds;
        await t.pump(const Duration(milliseconds: 200));
        w.reset();
        store.changed();
        await t.pump();
        stdout.writeln('${enter.toString().padLeft(6)} ms enter  ${w.elapsedMilliseconds.toString().padLeft(6)} ms rebuild  $path');
      }
    }
    await t.runAsync(() async {
      final now = nowS();
      const leagues = [('Football', 'NFL'), ('Basketball', 'NBA'), ('Soccer', 'Premier League'), ('Hockey', 'NHL'), ('Baseball', 'MLB'), ('Tennis', 'ATP')];
      for (var i = 0; i < 570; i++) {
        final (sport, league) = leagues[i % leagues.length];
        store.db.execute("INSERT INTO game (id, sport, league, home, away, home_short, away_short, state, start_at, kind) VALUES (?, ?, ?, ?, ?, 'H', 'A', ?, ?, 'team')", ['g$i', sport, league, 'Home ${i % 30}', 'Away ${i % 30}', i % 7 == 0 ? 'in' : 'pre', now + (i % 7 == 0 ? -600 : 600 + i * 300)]);
      }
      store.changed();
    });
    Future<void> click(String what, Finder target) async {
      if (target.evaluate().isEmpty) return stdout.writeln('none   $what');
      final w = Stopwatch()..start();
      await t.tap(target.first, warnIfMissed: false);
      await t.pump();
      stdout.writeln('${w.elapsedMilliseconds.toString().padLeft(6)} ms click  $what');
      await t.pump(const Duration(milliseconds: 300));
    }

    for (final pass in [1, 2, 3]) {
      stdout.writeln('--- clicks $pass');
      router.go('/sports');
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      for (final sport in ['Basketball', 'Soccer', 'Football', 'Tennis', 'All']) {
        await click('sport $sport', find.textContaining(sport));
      }
      router.go('/live');
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await click('live group', find.textContaining('Live Night'));
      await click('live row', find.textContaining(' Hour '));
      router.go('/movies');
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await click('movie group', find.textContaining('Movies Harbor'));
    }
    FlutterError.onError = old;
  }, timeout: const Timeout(Duration(minutes: 6)));
}
