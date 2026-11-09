import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/clip_relay.dart';

/// MPEG-TS packets, each with its index in the bytes after the sync byte.
Uint8List packets(int from, int count) {
  final b = Uint8List(188 * count);
  for (var i = 0; i < count; i++) {
    b[i * 188] = 0x47;
    b[i * 188 + 1] = (from + i) & 0xFF;
  }
  return b;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('vrelay'));
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('buffers left by earlier runs are cleared, and this run keeps its own', () async {
    for (final name in ['111-1', '222-5', '42-7']) {
      File(p.join(dir.path, name, '0.ts'))
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([1]);
    }
    await sweepClipFolders(root: dir.path, self: 42);
    expect(dir.listSync().map((e) => p.basename(e.path)), ['42-7']);
    await sweepClipFolders(root: p.join(dir.path, 'missing'), self: 42);
  });

  group('the buffer', () {
    test('keeps only the last few minutes, in pieces that arrive over time', () async {
      var now = 0;
      final b = ClipBuffer(p.join(dir.path, 'b'), keep: const Duration(seconds: 20), pieceMs: 4000, clockMs: () => now);
      for (var s = 0; s < 60; s++) {
        now = s * 1000;
        b.add(packets(s, 10));
      }
      // The oldest piece goes once the one after it is past the limit, so at most a piece or two more is kept.
      expect(b.reach.inSeconds, lessThanOrEqualTo(20 + 2 * 4));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(Directory(p.join(dir.path, 'b')).listSync().length, lessThanOrEqualTo(8), reason: 'old pieces are deleted as new ones come');
      await b.close();
      expect(Directory(p.join(dir.path, 'b')).existsSync(), isFalse, reason: 'nothing is left on disk');
    });

    test('a clip is what arrived in its window, starting at a whole packet', () async {
      var now = 0;
      final b = ClipBuffer(p.join(dir.path, 'b'), pieceMs: 2000, clockMs: () => now);
      // A broken first half-packet, as when a piece starts mid-packet.
      now = 0;
      b.add([1, 2, 3, ...packets(0, 20)]);
      for (var s = 1; s < 30; s++) {
        now = s * 1000;
        b.add(packets(s * 20, 20));
      }
      final out = p.join(dir.path, 'clip.ts');
      expect(await b.save(10000, 19000, out), isTrue);
      final bytes = File(out).readAsBytesSync();
      expect(bytes.length % 188, 0, reason: 'whole packets only');
      expect(bytes[0], 0x47);
      // Pieces are two seconds, so the clip may run a piece either side, never short.
      expect(bytes[1], lessThanOrEqualTo(10 * 20 & 0xFF));
      expect(bytes.length, greaterThanOrEqualTo(9 * 20 * 188));
      expect(await b.save(100000, 110000, p.join(dir.path, 'none.ts')), isFalse, reason: 'nothing was kept then');
      await b.close();
    });

    test('finds the first whole packet even after a broken start', () {
      expect(firstPacket(packets(0, 3)), 0);
      expect(firstPacket([9, 9, ...packets(0, 3)]), 2);
      expect(firstPacket(List.filled(600, 0)), -1);
    });
  });

  group('the relay', () {
    late HttpServer provider;
    late List<String?> agents;
    late ClipRelay relay;
    var body = <int>[];
    var type = ContentType('video', 'mp2t');
    var status = 200;

    setUp(() async {
      agents = [];
      body = packets(0, 400);
      type = ContentType('video', 'mp2t');
      status = 200;
      provider = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      provider.listen((r) async {
        agents.add(r.headers.value('user-agent'));
        r.response.statusCode = status;
        r.response.headers.contentType = type;
        r.response.add(body);
        await r.response.close();
      });
      relay = ClipRelay(p.join(dir.path, 'relay'));
    });
    tearDown(() async {
      await relay.close();
      await provider.close(force: true);
    });

    String channel() => 'http://127.0.0.1:${provider.port}/live/viewer/secret-pass/123.ts';

    Future<HttpClientResponse> get(String url) async {
      final c = HttpClient()..userAgent = 'VesperTest/1';
      final req = await c.getUrl(Uri.parse(url))..followRedirects = false;
      return req.close();
    }

    test('passes the stream through unchanged, with the player\'s own headers, and keeps a copy', () async {
      final local = await relay.serve(channel());
      expect(local, isNot(contains('secret-pass')), reason: 'the address the player sees holds no password');
      expect(local, startsWith('http://127.0.0.1:'));
      final res = await get(local);
      final got = await res.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(got, body);
      expect(agents.single, 'VesperTest/1', reason: 'the provider sees what the player would have sent');
      expect(relay.clippable, isTrue);
      final out = p.join(dir.path, 'c.ts');
      expect(await relay.buffer!.save(0, DateTime.now().millisecondsSinceEpoch + 1000, out), isTrue);
      expect(File(out).readAsBytesSync(), body);
    });

    test('an HLS channel is sent straight to the provider, and has no clips', () async {
      body = '#EXTM3U\n#EXT-X-VERSION:3\n'.codeUnits;
      type = ContentType('application', 'vnd.apple.mpegurl');
      final local = await relay.serve(channel());
      final res = await get(local);
      expect(res.statusCode, HttpStatus.found);
      expect(res.headers.value('location'), channel());
      await res.drain<void>();
      expect(relay.clippable, isFalse);
    });

    test('a refusal from the provider reaches the player as it is', () async {
      status = 403;
      final res = await get(await relay.serve(channel()));
      expect(res.statusCode, 403);
      await res.drain<void>();
    });

    test('only the channel on screen is served, and a new one drops the last buffer', () async {
      final first = await relay.serve(channel());
      await (await get(first)).drain<void>();
      final firstDir = relay.buffer!.dir;
      await relay.serve(channel());
      expect(Directory(firstDir).existsSync(), isFalse);
      final stale = await get(first);
      expect(stale.statusCode, HttpStatus.notFound);
      await stale.drain<void>();
    });
  });
}
