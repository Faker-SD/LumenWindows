// Times a whole account import against a local fake provider the size of a very
// large real one. Not part of the normal test run, since it takes minutes:
//   flutter test test/bench/import_bench.dart --plain-name bench
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/db.dart';
import 'package:vesper/core/importer.dart';

const _channels = 57178;
const _movies = 186160;
const _shows = 42000;
const _groups = 320;
const _guideChannels = 9000;
const _perChannel = 90;

const _words = ['Night', 'River', 'Glass', 'Empire', 'Winter', 'Hollow', 'Signal', 'Harbor', 'Crown', 'Falling', 'Ember', 'Stone', 'Second', 'Last', 'Silent', 'Golden', 'Broken', 'Northern', 'House', 'Shadow'];
const _tags = ['UK', 'US', 'FR', 'DE', 'AR', 'ES', 'IT', 'NL', 'PT', 'TR'];
const _ends = ['', ' (2019)', ' (2021)', ' 4K', ' FHD', ' [Multi-Sub]', ' HEVC', ' (2023) [4K]', ' HD'];

String _name(Random r) => '${_tags[r.nextInt(_tags.length)]}: ${_words[r.nextInt(_words.length)]} ${_words[r.nextInt(_words.length)]} ${r.nextInt(900)}${_ends[r.nextInt(_ends.length)]}';

List<int> _json(Object? v) => utf8.encode(jsonEncode(v));

Map<String, List<int>> _replies() {
  final r = Random(7);
  List<Map<String, Object?>> cats(String kind) => [for (var i = 0; i < _groups; i++) {'category_id': '$i', 'category_name': '${_tags[i % _tags.length]} | $kind ${_words[i % _words.length]} $i', 'parent_id': 0}];
  return {
    '': _json({'user_info': {'auth': 1, 'status': 'Active'}, 'server_info': {'timestamp_now': 1793500000, 'time_now': '2026-11-01 12:00:00'}}),
    'get_live_categories': _json(cats('Live')),
    'get_vod_categories': _json(cats('Movies')),
    'get_series_categories': _json(cats('Series')),
    'get_live_streams': _json([
      for (var i = 0; i < _channels; i++)
        {'num': i + 1, 'name': _name(r), 'stream_type': 'live', 'stream_id': i + 1, 'stream_icon': 'http://img.fixture.test/logo/$i.png', 'epg_channel_id': 'ch$i.fixture', 'added': '1700000000', 'category_id': '${i % _groups}', 'category_ids': [i % _groups], 'custom_sid': '', 'tv_archive': i % 9 == 0 ? 1 : 0, 'direct_source': '', 'tv_archive_duration': i % 9 == 0 ? 3 : 0},
    ]),
    'get_vod_streams': _json([
      for (var i = 0; i < _movies; i++)
        {'num': i + 1, 'name': _name(r), 'stream_type': 'movie', 'stream_id': i + 1, 'stream_icon': 'http://img.fixture.test/poster/$i.jpg', 'rating': '7.1', 'rating_5based': 3.5, 'added': '${1700000000 + i}', 'category_id': '${i % _groups}', 'category_ids': [i % _groups], 'container_extension': 'mkv', 'custom_sid': '', 'direct_source': ''},
    ]),
    'get_series': _json([
      for (var i = 0; i < _shows; i++)
        {'num': i + 1, 'name': _name(r), 'series_id': i + 1, 'cover': 'http://img.fixture.test/cover/$i.jpg', 'plot': 'A quiet town keeps a secret that the next generation cannot leave alone, and nobody agrees on how it began.', 'cast': 'Mara Vell, Tobin Ashe', 'director': 'Ines Korda', 'genre': 'Drama', 'releaseDate': '2021-03-04', 'last_modified': '${1700000000 + i}', 'rating': '7.4', 'rating_5based': 3.7, 'backdrop_path': ['http://img.fixture.test/b/$i.jpg'], 'youtube_trailer': '', 'episode_run_time': '45', 'category_id': '${i % _groups}', 'category_ids': [i % _groups]},
    ]),
  };
}

List<int> _guide() {
  final b = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>\n<tv generator-info-name="fixture">\n');
  for (var i = 0; i < _guideChannels; i++) {
    b.write('<channel id="ch$i.fixture"><display-name>Channel $i</display-name><icon src="http://img.fixture.test/g/$i.png"/></channel>\n');
  }
  String t(int s) {
    final d = DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}${two(d.month)}${two(d.day)}${two(d.hour)}${two(d.minute)}00 +0000';
  }

  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  for (var i = 0; i < _guideChannels; i++) {
    for (var n = 0; n < _perChannel; n++) {
      final s = now - 3600 + n * 1800;
      b.write('<programme start="${t(s)}" stop="${t(s + 1800)}" channel="ch$i.fixture"><title lang="en">${_words[n % _words.length]} Hour &amp; More $n</title><desc lang="en">The evening programme follows a family through a difficult week in a small harbor town.</desc><category lang="en">Drama</category></programme>\n');
    }
  }
  b.write('</tv>\n');
  return utf8.encode(b.toString());
}

void main() {
  test('bench import', () async {
    final dir = Directory.systemTemp.createTempSync('vesper-bench');
    final replies = _replies();
    final guide = _guide();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((q) async {
      final body = q.uri.path == '/xmltv.php' ? guide : replies[q.uri.queryParameters['action'] ?? ''] ?? utf8.encode('[]');
      q.response.headers.contentLength = body.length;
      q.response.add(body);
      await q.response.close();
    });
    stdout.writeln('sizes MB: ${{for (final e in replies.entries) e.key: (e.value.length / 1e6).toStringAsFixed(1)}} guide ${(guide.length / 1e6).toStringAsFixed(0)}');

    Future<void> once(String label) async {
      final path = p.join(dir.path, 'bench.db');
      final db = openDb(path, profile: false);
      if (db.select('SELECT 1 FROM source').isEmpty) db.execute("INSERT INTO source (id, name, type, host, username) VALUES (1, 'Bench', 'xtream', 'x', 'u')");
      db.close();
      final watch = Stopwatch()..start();
      var mark = 0;
      var stage = 'start';
      final job = ImportJob(dbPath: path, sourceId: 1, type: 'xtream', host: 'http://127.0.0.1:${server.port}', username: 'u', password: 'p');
      String? error;
      stdout.writeln('--- $label');
      await for (final e in runImport(job)) {
        if (e.stage == stage && !e.finished) continue;
        stdout.writeln('${(watch.elapsedMilliseconds - mark).toString().padLeft(7)} ms  $stage');
        mark = watch.elapsedMilliseconds;
        stage = e.stage;
        error ??= e.error;
      }
      stdout.writeln('${watch.elapsedMilliseconds.toString().padLeft(7)} ms  TOTAL  error=$error  db ${(File(path).lengthSync() / 1e6).toStringAsFixed(0)} MB');
    }

    await once('first import');
    await once('refresh');
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 20)));
}
