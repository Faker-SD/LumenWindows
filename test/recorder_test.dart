import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/recorder.dart';

void main() {
  late HttpServer server;
  late Directory dir;
  late String base;
  Future<void> Function(HttpRequest) handle = (_) async {};

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('vr');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((r) => handle(r));
  });
  tearDown(() async {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });

  Future<void> send(HttpRequest r, String body) async {
    r.response.write(body);
    await r.response.close();
  }

  test('reads a media playlist', () {
    final m = parseMedia('#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:7\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n#EXT-X-ENDLIST\n');
    expect(m.firstSequence, 7);
    expect(m.segments, ['a.ts', 'b.ts']);
    expect(m.target, 4);
    expect(m.ended, isTrue);
    expect(parseMedia('#EXT-X-KEY:METHOD=AES-128,URI="k"\n').locked, isTrue);
    expect(parseMedia('#EXT-X-KEY:METHOD=NONE\n').locked, isFalse);
  });

  test('picks the best variant', () {
    expect(bestVariant('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=100\nlow.m3u8\n#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=9,BANDWIDTH=900\nhigh.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=300\nmid.m3u8\n'), 'high.m3u8');
  });

  test('copies a plain stream until stopped', () async {
    handle = (r) async {
      r.response.bufferOutput = false;
      r.response.add([1, 2, 3]);
      await r.response.flush();
      await Future<void>.delayed(const Duration(seconds: 30));
    };
    final file = p.join(dir.path, 'a.ts');
    final g = StreamGrab('$base/live/stream.ts', file);
    expect(await g.start(), isTrue);
    await g.stop();
    expect(File(file).readAsBytesSync(), [1, 2, 3]);
    expect(g.wrote, isTrue);
  });

  test('follows a master playlist to its segments and stops at the end', () async {
    handle = (r) async {
      switch (r.uri.path) {
        case '/m.m3u8':
          await send(r, '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=10\nlow/a.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=90\nhi/a.m3u8\n');
        case '/hi/a.m3u8':
          await send(r, '#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXT-X-MEDIA-SEQUENCE:1\n#EXTINF:1,\none.ts\n#EXTINF:1,\ntwo.ts\n#EXT-X-ENDLIST\n');
        default:
          await send(r, r.uri.path);
      }
    };
    final file = p.join(dir.path, 'b.ts');
    final g = StreamGrab('$base/m.m3u8', file);
    expect(await g.start(), isTrue);
    while (!g.dead) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(File(file).readAsStringSync(), '/hi/one.ts/hi/two.ts');
  });

  test('a live playlist starts near the edge and picks up new segments once', () async {
    var round = 0;
    handle = (r) async {
      if (r.uri.path == '/l.m3u8') {
        round++;
        final seg = [for (var i = 0; i < 5; i++) '#EXTINF:1,\ns${i + round}.ts'].join('\n');
        await send(r, '#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXT-X-MEDIA-SEQUENCE:$round\n$seg\n');
      } else {
        await send(r, r.uri.path.substring(1, r.uri.path.length - 3));
      }
    };
    final file = p.join(dir.path, 'c.ts');
    final g = StreamGrab('$base/l.m3u8', file);
    expect(await g.start(), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    await g.stop();
    expect(File(file).readAsStringSync(), startsWith('s3s4s5s6'));
  });

  test('gives up on encrypted streams rather than saving noise', () async {
    handle = (r) => send(r, '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k"\n#EXTINF:1,\none.ts\n');
    final g = StreamGrab('$base/s.m3u8', p.join(dir.path, 'd.ts'));
    expect(await g.start(), isFalse);
    expect(g.dead, isTrue);
    expect(g.wrote, isFalse);
  });

  test('a refused stream reports failure', () async {
    handle = (r) async {
      r.response.statusCode = 403;
      await r.response.close();
    };
    final g = StreamGrab('$base/x.ts', p.join(dir.path, 'e.ts'));
    final got = g.start();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await g.stop();
    expect(await got, isFalse);
  });
}
