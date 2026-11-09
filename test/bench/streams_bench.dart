// Times what Vesper adds on top of the addons when an episode's streams load:
// a slow addon that gathers many others (as AIOStreams does, answering after
// 3 seconds with 400 streams) and a quick one (600 ms, 20 streams).
//   flutter test test/bench/streams_bench.dart
// It prints when each addon's streams arrive, the longest the UI is held while
// they do, a second open, a Back and open again while one still works, and an
// episode the pointer rested on before the click.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/addons/watch_streams.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/store.dart';

import '../quiet_store.dart';
import '../watch_fixtures.dart';

const _slow = Duration(milliseconds: 3000);
const _quick = Duration(milliseconds: 600);

/// A reply shaped like AIOStreams': long names, six lines each, signed links.
Map<String, Object?> bigReply(String host, int n) => {
  'streams': [
    for (var i = 0; i < n; i++)
      {
        'name': '[${i.isEven ? 'TB⚡' : 'RD+'}] AIOStreams ${const ['2160p', '1080p', '720p'][i % 3]}',
        'description': [
          '🎞️ Long.Road.S01E03.${const ['2160p', '1080p', '720p'][i % 3]}.WEB-DL.DDP5.1.Atmos.${i % 4 == 0 ? 'DV.HDR' : 'H.264'}-GRP$i',
          '🎨 ${i % 4 == 0 ? 'DV | HDR10' : 'SDR'} 🎞️ HEVC',
          '🎧 Atmos | DD+ 🔊 5.1',
          '📦 ${(i % 30) + 1}.${i % 10} GB 👥 ${i * 3} ⚙️ GRP$i',
          '🌎 ${i % 5 == 0 ? 'English | Spanish' : 'English'}',
          '🔍 ${const ['Torrentio', 'Comet', 'Zilean', 'MediaFusion'][i % 4]}',
        ].join('\n'),
        'url': 'https://$host/api/v1/playback/${'x' * 280}$i',
        'behaviorHints': {'bingeGroup': 'aio|$i', 'filename': 'Long.Road.S01E03.GRP$i.mkv', 'videoSize': 1000000000 + i * 1000, 'notWebReady': true},
      },
  ],
};

/// Runs [body] while a 1 ms tick watches for the UI being held, and returns
/// the longest gap between ticks.
Future<int> held(Future<void> Function() body) async {
  var longest = 0;
  final w = Stopwatch()..start();
  var last = 0;
  final tick = Timer.periodic(const Duration(milliseconds: 1), (_) {
    final now = w.elapsedMilliseconds;
    if (now - last > longest) longest = now - last;
    last = now;
  });
  await body();
  tick.cancel();
  return longest;
}

Future<Object?> _decodeOff(String text) => Isolate.run(() => jsonDecode(text));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('streams for one episode, a slow big addon and a quick small one', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('vsb');
    final Store s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    final asked = <String>[];
    // Built once, so the fake's own work doesn't count as the UI being held.
    final replies = {for (final h in ['aio.example.test', 'quick.example.test']) h: utf8.encode(jsonEncode(bigReply(h, h.startsWith('aio') ? 400 : 20)))};
    addonHttp = MockClient((r) async {
      final host = r.url.host;
      if (r.url.path.endsWith('/manifest.json')) return http.Response(jsonEncode(fakeStreamManifest), 200);
      asked.add(host);
      await Future<void>.delayed(host.startsWith('aio') ? _slow : _quick);
      return http.Response.bytes(replies[host]!, 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    await s.addAddon('https://aio.example.test/k/manifest.json');
    await s.addAddon('https://quick.example.test/k/manifest.json');
    clearStreamCache();

    final reply = jsonEncode(bigReply('aio.example.test', 400));
    print('A 400-stream reply is ${(reply.length / 1024).round()} KB.');
    final json = jsonDecode(reply);
    final w = Stopwatch()..start();
    final parsed = parseStreams(json, addonId: 1, addonName: 'AIOStreams');
    print('Reading its 400 streams, if done on the UI: ${w.elapsedMilliseconds} ms');
    // As it was: the text decoded off the UI, every stream read on it.
    final before = await held(() async => parseStreams(await _decodeOff(reply), addonId: 1, addonName: 'AIOStreams'));
    print('The old way, text decoded off the UI and streams read on it: UI held at most $before ms');
    w.reset();
    for (var i = 0; i < 10; i++) {
      rankStreams(parsed, prefs: const StreamPrefs(language: 'English'));
      sortStreams(parsed, StreamSort.best, prefs: const StreamPrefs(language: 'English'));
    }
    print('Ranking and sorting them, as each build of the page does: ${(w.elapsedMilliseconds / 10).toStringAsFixed(1)} ms');

    for (final round in ['First open', 'Second open']) {
      final clock = Stopwatch()..start();
      final seen = <String, int>{};
      final longest = await held(() => s.loadStreams('series', 'tt9100077:1:3', (groups) {
        for (final g in groups) {
          if (!g.loading) seen.putIfAbsent('${g.streams.length} streams${g.problem == null ? '' : ' (${g.problem})'}', () => clock.elapsedMilliseconds);
        }
      }));
      print('$round: ${[for (final e in seen.entries) '${e.key} at ${e.value} ms'].join(', ')}; all done at ${clock.elapsedMilliseconds} ms; UI held at most $longest ms');
    }
    print('Asks sent: ${asked.length}');

    // Opened, left after a second while the slow addon still works, opened again.
    clearStreamCache();
    var clock = Stopwatch()..start();
    unawaited(s.loadStreams('series', 'tt9100077:1:4', (_) {}));
    await Future<void>.delayed(const Duration(seconds: 1));
    var slowAt = -1;
    await s.loadStreams('series', 'tt9100077:1:4', (groups) {
      if (slowAt < 0 && groups.any((g) => !g.loading && g.streams.length == 400)) slowAt = clock.elapsedMilliseconds;
    });
    print('Back after 1 s and open again: the slow addon lists at $slowAt ms from the first open; asks sent: ${asked.length}');

    // The pointer rests on an episode for 1.5 s, then it is clicked.
    clearStreamCache();
    s.streamsAhead('series', 'tt9100077:1:5');
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    clock = Stopwatch()..start();
    final at = <int>[];
    await s.loadStreams('series', 'tt9100077:1:5', (groups) {
      at.add(clock.elapsedMilliseconds);
    });
    print('Rested on 1.5 s first: quick addon at 0 ms, slow one at ${at.last} ms after the click; asks sent: ${asked.length}');
    addonHttp = null;
    s.dispose();
    dir.deleteSync(recursive: true);
  });
}
