// Times what runs on the UI isolate when a game page, a Live preview or the
// player opens, on a fake account the size of a very large real one.
//   flutter test test/bench/clicks_bench.dart
// "ui" is how long the UI isolate is held. For work sent to another isolate,
// "wall" is how long until the answer is back and "ui" the longest stretch the
// UI isolate was held while waiting, which is what a click feels.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/channel_data.dart';
import 'package:vesper/core/data/for_you_data.dart';
import 'package:vesper/core/data/my_group_data.dart';
import 'package:vesper/core/data/sports_data.dart';
import 'package:vesper/core/data/title_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/importer.dart';
import 'package:vesper/screens/feed_search.dart';
import 'package:vesper/screens/live_preview.dart' show channelGuide;
import 'package:vesper/screens/live_side.dart';
import 'package:vesper/screens/player_languages.dart' show feedLanguages;

import '../quiet_store.dart';

const _channels = 35000;
const _movies = 210000;
const _shows = 45000;
const _groups = 320;
const _guides = 8000;
const _perGuide = 48;

const _words = ['Night', 'River', 'Glass', 'Empire', 'Winter', 'Hollow', 'Signal', 'Harbor', 'Crown', 'Falling', 'Ember', 'Stone'];
const _tags = ['UK', 'US', 'FR', 'DE', 'AR', 'ES', 'IT', 'NL'];
// Names a sports-heavy account carries, some naming the two games below.
const _sporty = [
  'US: ESPN', 'US: ESPN 2', 'US: NBA TV', 'UK: Sky Sports Main Event', 'UK: TNT Sports 1', 'US: Fox Sports 1', 'ES: DAZN LaLiga', 'FR: beIN Sports 1',
  'NBA 03: Los Angeles Lakers vs Boston Celtics', 'NBA: Lakers vs Celtics 19:30', 'US: Lakers TV', 'US: NBC Sports Boston Celtics',
  'EPL 05: Arsenal vs Chelsea', 'UK: Arsenal vs Chelsea 17:30', 'UK: Chelsea TV', 'Arsenal Fan TV', 'US: Peacock Premier League 04',
];

String _name(Random r, int i) => i % 40 == 0
    ? '${_sporty[(i ~/ 40) % _sporty.length]} ${i ~/ 700}'
    : '${_tags[r.nextInt(_tags.length)]}: ${_words[r.nextInt(_words.length)]} ${_words[r.nextInt(_words.length)]} ${r.nextInt(900)}';
List<int> _json(Object? v) => utf8.encode(jsonEncode(v));

Map<String, List<int>> _replies() {
  final r = Random(7);
  List<Map<String, Object?>> cats(String kind) => [for (var i = 0; i < _groups; i++) {'category_id': '$i', 'category_name': '${_tags[i % _tags.length]} | $kind ${_words[i % _words.length]} $i'}];
  return {
    '': _json({'user_info': {'auth': 1, 'status': 'Active'}, 'server_info': {'timestamp_now': 1793500000, 'time_now': '2026-11-01 12:00:00'}}),
    'get_live_categories': _json(cats('Live')),
    'get_vod_categories': _json(cats('Movies')),
    'get_series_categories': _json(cats('Series')),
    'get_live_streams': _json([for (var i = 0; i < _channels; i++) {'num': i + 1, 'name': _name(r, i), 'stream_id': i + 1, 'epg_channel_id': i < _guides ? 'ch$i.fixture' : '', 'category_id': '${i % _groups}'}]),
    'get_vod_streams': _json([for (var i = 0; i < _movies; i++) {'name': _name(r, 1), 'stream_id': i + 1, 'rating': '7.1', 'added': '${1700000000 + i}', 'category_id': '${i % _groups}', 'container_extension': 'mkv'}]),
    'get_series': _json([for (var i = 0; i < _shows; i++) {'name': _name(r, 1), 'series_id': i + 1, 'rating': '7.4', 'last_modified': '${1700000000 + i}', 'category_id': '${i % _groups}'}]),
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
  for (var i = 0; i < _guides; i++) {
    b.write('<channel id="ch$i.fixture"><display-name>Channel $i</display-name></channel>');
    for (var n = 0; n < _perGuide; n++) {
      final s = now - 3600 + n * 1800;
      final title = i % 97 == 0 && n < 6 ? (i.isEven ? 'NBA Basketball: Lakers at Celtics' : 'Premier League: Arsenal v Chelsea') : '${_words[n % _words.length]} Hour $n';
      b.write('<programme start="${t(s)}" stop="${t(s + 1800)}" channel="ch$i.fixture"><title>$title</title><desc>A small harbor town.</desc></programme>');
    }
  }
  b.write('</tv>');
  return utf8.encode(b.toString());
}

/// How long [f] holds the UI isolate, best of three.
int _ui(void Function() f) {
  var best = 1 << 30;
  for (var i = 0; i < 3; i++) {
    final w = Stopwatch()..start();
    f();
    best = min(best, w.elapsedMilliseconds);
  }
  return best;
}

/// For work that may go to another isolate: until the answer, and the longest
/// the UI isolate was held meanwhile, measured by a 1 ms timer.
Future<(int, int)> _away(Future<void> Function() f) async {
  var gap = 0;
  var last = DateTime.now();
  final tick = Timer.periodic(const Duration(milliseconds: 1), (_) {
    final now = DateTime.now();
    gap = max(gap, now.difference(last).inMilliseconds);
    last = now;
  });
  final w = Stopwatch()..start();
  final held = Stopwatch()..start();
  final pending = f();
  // Whatever ran before the first await held the UI the whole time.
  gap = max(gap, held.elapsedMilliseconds);
  await pending;
  final wall = w.elapsedMilliseconds;
  tick.cancel();
  return (wall, gap);
}

void _say(String what, int ui, [int? wall]) => stdout.writeln('${'$ui'.padLeft(6)} ms ui${wall == null ? '          ' : '${'$wall'.padLeft(6)} ms wall'}  $what');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bench clicks', () async {
    final dir = Directory.systemTemp.createTempSync('vclicks');
    final path = p.join(dir.path, 'v.db');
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
    final w = Stopwatch()..start();
    await for (final _ in runImport(ImportJob(dbPath: path, sourceId: 1, type: 'xtream', host: 'http://127.0.0.1:${server.port}', username: 'u', password: 'p'))) {}
    await server.close(force: true);
    final s = quietStore(path, dir.path);
    stdout.writeln('imported in ${w.elapsedMilliseconds} ms: ${s.sql('SELECT count(*) n FROM item').first['n']} items, ${s.sql('SELECT count(*) n FROM listing').first['n']} programmes');
    for (final kind in const ['live', 'movie']) {
      for (final r in s.db.select('SELECT id FROM item WHERE kind = ? LIMIT 150', [kind])) {
        s.db.execute('INSERT OR IGNORE INTO star (item_id, at) VALUES (?, 1)', [r['id']]);
      }
    }
    for (final r in s.db.select("SELECT id FROM item WHERE kind = 'live' ORDER BY id DESC LIMIT 300")) {
      s.db.execute('INSERT OR IGNORE INTO watched (item_id, at) VALUES (?, 1)', [r['id']]);
    }
    final now = nowS();
    final games = [
      {'id': 'NBA:1', 'sport': 'Basketball', 'league': 'NBA', 'home': 'Boston Celtics', 'away': 'Los Angeles Lakers', 'home_short': 'BOS', 'away_short': 'LAL', 'state': 'in', 'start_at': now - 1200, 'kind': 'team', 'networks': 'ESPN,NBA TV'},
      {'id': 'EPL:1', 'sport': 'Soccer', 'league': 'Premier League', 'home': 'Arsenal', 'away': 'Chelsea', 'home_short': 'ARS', 'away_short': 'CHE', 'state': 'in', 'start_at': now - 1800, 'kind': 'team', 'networks': 'Peacock'},
    ];
    const leagues = [('Football', 'NFL'), ('Basketball', 'NBA'), ('Soccer', 'Premier League'), ('Hockey', 'NHL'), ('Baseball', 'MLB'), ('Tennis', 'ATP')];
    for (var i = 0; i < 570; i++) {
      final (sport, league) = leagues[i % leagues.length];
      games.add({'id': 'g$i', 'sport': sport, 'league': league, 'home': 'Home ${i % 30}', 'away': 'Away ${i % 30}', 'home_short': 'H', 'away_short': 'A', 'state': i % 7 == 0 ? 'in' : 'pre', 'start_at': now + (i % 7 == 0 ? -600 : 600 + i * 300), 'kind': 'team'});
    }
    s.storeGames(games);

    for (final id in ['NBA:1', 'EPL:1']) {
      stdout.writeln('--- game page $id');
      final g = s.game(id)!;
      final cold = Stopwatch()..start();
      gameFeeds(s, g);
      _say('all feeds (gameFeeds), sync, first time', cold.elapsedMilliseconds);
      _say('game row', _ui(() => s.game(id)));
      _say('brain feeds (scout.feeds)', _ui(() => s.scout.feeds(g, gameKeys(g))));
      final found = s.scout.feeds(g, gameKeys(g));
      _say('both-teams search (withTeamSearch)', _ui(() => withTeamSearch(s.db, g, found)));
      _say('one team search, 60 (searchChannels)', _ui(() => s.searchChannels(teamWords('${g['home']}').first, limit: 60)));
      _say('all feeds (gameFeeds), sync', _ui(() => gameFeeds(s, g)));
      final (wall, ui) = await _away(() => gameFeedsAway(s, g));
      _say('all feeds (gameFeedsAway)', ui, wall);
      expect([for (final f in await gameFeedsAway(s, g)) f.id], [for (final f in gameFeeds(s, g)) f.id], reason: 'the same feeds either way');
      _say('also on now (otherLive)', _ui(() => s.otherLive(id)));
      _say('this round (sameRound)', _ui(() => s.sameRound(g)));
      _say('coming up (nextFor)', _ui(() => s.nextFor(g)));
      final feeds = gameFeeds(s, g);
      _say('feed languages, player open (${feeds.length} feeds)', _ui(() => feedLanguages(s, feeds)));
    }

    stdout.writeln('--- live page and preview');
    final some = s.channelPage(const ChannelView(), limit: 200, offset: 4000);
    final c = some[37];
    final id = c['id'] as String;
    _say('sidebar counts (LiveSide)', _ui(() => LiveSide(s)));
    _say('channel total', _ui(() => s.channelTotal(const ChannelView())));
    _say('one page of 200 (channelPage)', _ui(() => s.channelPage(const ChannelView(), limit: 200, offset: 4000)));
    _say('is the pick visible (isVisible)', _ui(() => s.isVisible(id)));
    _say('preview row (channelRow)', _ui(() => s.channelRow(id)));
    _say('preview guide list (On this channel)', _ui(() => channelGuide(s, id, 8)));
    _say('preview start, before the stream (item + watched)', _ui(() {
      s.item(id);
      s.db.execute('INSERT OR REPLACE INTO watched (item_id, at) VALUES (?, ?)', [id, nowS()]);
      s.db.execute('DELETE FROM watched WHERE item_id = ?', [id]);
    }));
    final (lw, lu) = await _away(() async => s.refreshLiveSports());
    _say('Live sports now opened, all at once (refreshLiveSports)', lu, lw);
    final held = [for (final r in s.sql('SELECT item_id FROM my_group_item WHERE group_id = ? ORDER BY pos', [s.newMyGroup(liveSportsGroup)])) r['item_id']];
    final (aw, au) = await _away(() async {
      final group = s.newMyGroup(liveSportsGroup)!;
      await s.refillLiveSportsAway(group);
    });
    _say('Live sports now opened, filled after (refillLiveSportsAway)', au, aw);
    expect([for (final r in s.sql('SELECT item_id FROM my_group_item WHERE group_id = ? ORDER BY pos', [s.newMyGroup(liveSportsGroup)])) r['item_id']], held, reason: 'the same channels either way');
    s.setForYouPlace(const ForYouPlace('US', city: 'San Francisco', state: 'CA'));
    final (fw, fu) = await _away(() => s.ensureForYou());
    _say('For You check on Live open, up to date (ensureForYou)', fu, fw);
    s.dispose();
    dir.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 8)));
}
