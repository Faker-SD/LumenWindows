import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/live_proxy_data.dart';
import 'package:vesper/core/net/live_proxy.dart';

import 'quiet_store.dart';

// Everything here runs on this computer: a page, and stand-ins for a VPN's
// SOCKS5 and HTTP proxies that send "tv.example.test" to that page.
void main() {
  late HttpServer page;
  late ServerSocket socks;
  late ServerSocket httpProxy;
  final asked = <String>[];
  var open = 0; // connections the SOCKS stand-in holds to the page

  Future<Socket> toPage(String host, int port) {
    asked.add('$host:$port');
    return Socket.connect(InternetAddress.loopbackIPv4, page.port);
  }

  setUp(() async {
    asked.clear();
    page = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    page.listen((r) async {
      if (r.uri.path == '/forever') {
        // A live stream: it never ends on its own.
        r.response.bufferOutput = false;
        try {
          while (true) {
            r.response.add(List.filled(1880, 71));
            await r.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        } on Object {
          return;
        }
      }
      r.response.write('channel list for ${r.uri.path}');
      await r.response.close();
    });
    socks = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    socks.listen((c) async {
      final buf = <int>[];
      final got = StreamController<void>.broadcast();
      final sub = c.listen((d) {
        buf.addAll(d);
        got.add(null);
      });
      Future<List<int>> take(int n) async {
        while (buf.length < n) {
          await got.stream.first;
        }
        final out = buf.sublist(0, n);
        buf.removeRange(0, n);
        return out;
      }

      final hello = await take(2);
      await take(hello[1]);
      c.add([5, 2]);
      await take(1);
      final user = utf8.decode(await take((await take(1))[0]));
      final pass = utf8.decode(await take((await take(1))[0]));
      if (user != 'me' || pass != 'secret') {
        c.add([1, 1]);
        await c.close();
        return;
      }
      c.add([1, 0]);
      final req = await take(5);
      final host = utf8.decode(await take(req[4]));
      final port = (await take(2)).fold<int>(0, (a, b) => a * 256 + b);
      final up = await toPage(host, port);
      open++;
      c.add([5, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
      sub.onData(up.add);
      sub.onDone(() {
        open--;
        up.destroy();
      });
      if (buf.isNotEmpty) up.add(buf);
      up.listen(c.add, onDone: c.destroy);
    });
    httpProxy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    httpProxy.listen((c) async {
      final head = StringBuffer();
      late StreamSubscription<List<int>> sub;
      Socket? up;
      sub = c.listen((d) async {
        if (up != null) return up!.add(d);
        head.write(latin1.decode(d));
        if (!head.toString().contains('\r\n\r\n')) return;
        sub.pause();
        final target = head.toString().split(' ')[1];
        if (!head.toString().contains('Proxy-Authorization: Basic ${base64.encode(utf8.encode('me:secret'))}')) {
          c.add(ascii.encode('HTTP/1.1 407 Login\r\n\r\n'));
          await c.close();
          return;
        }
        up = await toPage(target.split(':')[0], int.parse(target.split(':')[1]));
        c.add(ascii.encode('HTTP/1.1 200 OK\r\n\r\n'));
        up!.listen(c.add, onDone: c.destroy);
        sub.resume();
      });
    });
  });

  tearDown(() async {
    useLiveRoute(null);
    await page.close(force: true);
    await socks.close();
    await httpProxy.close();
  });

  Future<String> get(String url, String proxy) async {
    final c = HttpClient()..findProxy = (_) => 'PROXY $proxy';
    try {
      final res = await (await c.getUrl(Uri.parse(url))).close();
      return '${res.statusCode} ${await res.transform(utf8.decoder).join()}';
    } finally {
      c.close(force: true);
    }
  }

  for (final kind in [ProxyKind.socks5, ProxyKind.http]) {
    test('a ${kind.label} proxy carries plain requests and tunnels', () async {
      final b = await LiveBridge.start(ProxySettings(kind: kind, host: '127.0.0.1', port: kind == ProxyKind.socks5 ? socks.port : httpProxy.port, user: 'me', password: 'secret'));
      addTearDown(b.close);
      expect(await get('http://tv.example.test:8080/live', b.address), '200 channel list for /live');
      expect(asked, ['tv.example.test:8080']);

      // A tunnel, as the player asks for an https stream.
      final s = await Socket.connect(InternetAddress.loopbackIPv4, b.port);
      s.add(ascii.encode('CONNECT tv.example.test:443 HTTP/1.1\r\nHost: tv.example.test:443\r\n\r\n'));
      final reply = StringBuffer();
      final done = Completer<void>();
      s.listen((d) {
        reply.write(latin1.decode(d));
        if (reply.toString().startsWith('HTTP/1.1 200') && !reply.toString().contains('channel list')) {
          if (reply.toString().endsWith('\r\n\r\n')) s.add(ascii.encode('GET /tunnel HTTP/1.1\r\nHost: tv.example.test\r\nConnection: close\r\n\r\n'));
        }
      }, onDone: done.complete);
      await done.future.timeout(const Duration(seconds: 5));
      expect(reply.toString(), contains('channel list for /tunnel'));
    });
  }

  test('a wrong password is said plainly, and the page never reached', () async {
    final b = await LiveBridge.start(ProxySettings(kind: ProxyKind.socks5, host: '127.0.0.1', port: socks.port, user: 'me', password: 'nope'));
    addTearDown(b.close);
    final got = await get('http://tv.example.test/live', b.address);
    expect(got, startsWith('502'));
    expect(got, contains('turned down the user name or password'));
    expect(got, isNot(contains('nope')));
    expect(asked, isEmpty);
  });

  test('only Live TV hosts go through, local addresses never, and off is off at once', () async {
    final b = await LiveBridge.start(ProxySettings(kind: ProxyKind.socks5, host: '127.0.0.1', port: socks.port, user: 'me', password: 'secret'));
    addTearDown(b.close);
    final made = HttpClient(); // made before the route, as long-lived clients are
    addTearDown(() => made.close(force: true));
    useLiveRoute(LiveRoute(b.address, {'tv.example.test'}));
    expect(liveProxyFor(Uri.parse('http://tv.example.test/x')), 'PROXY ${b.address}');
    expect(liveProxyFor(Uri.parse('https://bingecat.com/x')), 'DIRECT', reason: 'Movies & Shows keeps its own connection');
    expect(liveProxyFor(Uri.parse('http://127.0.0.1:9/relay')), 'DIRECT');
    expect(liveProxyFor(Uri.parse('http://192.168.1.20/tuner')), 'DIRECT');
    markLiveHost('new.example.test:8000');
    expect(liveProxyFor(Uri.parse('http://new.example.test:8000/x')), 'PROXY ${b.address}', reason: 'a source being checked goes through too');
    final c = HttpClient();
    addTearDown(() => c.close(force: true));
    final res = await (await c.getUrl(Uri.parse('http://tv.example.test:81/guide'))).close();
    expect(await res.transform(utf8.decoder).join(), 'channel list for /guide', reason: 'a plain client goes through the bridge by itself');
    useLiveRoute(null);
    expect(liveProxyFor(Uri.parse('http://tv.example.test/x')), 'DIRECT', reason: 'switched off is off at once');
    useLiveRoute(LiveRoute(b.address, const {}, everything: true));
    expect(liveProxyFor(Uri.parse('http://anything.example.test/x')), 'PROXY ${b.address}');
  });

  test('the switch in Settings starts the bridge for Live TV\'s hosts only, and off is direct again', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('vproxy');
    final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
    addTearDown(() {
      s.dispose();
      dir.deleteSync(recursive: true);
    });
    s.db.execute("INSERT INTO source (name, type, host, username) VALUES ('tv', 'xtream', 'http://tv.example.test:8080', 'me')");
    s.db.execute("INSERT INTO source_guide (source_id, url) VALUES (1, 'https://guide.example.test/epg.xml.gz')");
    await s.saveLiveProxy(
      ProxySettings(kind: ProxyKind.socks5, host: '127.0.0.1', port: socks.port, user: 'me'),
      password: 'secret',
    );
    expect(liveRoute, isNull, reason: 'saved, but not switched on');
    await s.setLiveProxyOn(true);
    expect(liveRoute!.hosts, containsAll(['tv.example.test', 'guide.example.test']));
    expect(liveProxyFor(Uri.parse('http://tv.example.test:8080/live/me/x/1.ts')), startsWith('PROXY 127.0.0.1:'));
    expect(liveProxyFor(Uri.parse('https://v3-cinemeta.strem.io/manifest.json')), 'DIRECT');
    expect(liveProxyState.value, startsWith('On: Live TV goes through SOCKS5'));
    // The stand-in sends the test's page to a plain one, so the test fails here: in words, with no password.
    await expectLater(s.testLiveProxy(), throwsA(isA<ProxyFailure>().having((e) => e.message, 'message', isNot(contains('secret')))));
    expect(asked.toSet(), {'ipinfo.io:443'}, reason: 'the test went through the proxy, with the saved password');
    await s.setLiveProxyOn(false);
    expect(liveRoute, isNull);
    expect(liveProxyState.value, 'Off');
    expect(s.liveProxySaved.host, '127.0.0.1', reason: 'off keeps the proxy saved');
  });

  test('when the player lets go of a live stream, the provider\'s end is closed too', () async {
    final b = await LiveBridge.start(ProxySettings(kind: ProxyKind.socks5, host: '127.0.0.1', port: socks.port, user: 'me', password: 'secret'));
    addTearDown(b.close);
    for (var i = 0; i < 3; i++) {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, b.port);
      s.add(ascii.encode('GET http://tv.example.test:8080/forever HTTP/1.1\r\nHost: tv.example.test:8080\r\n\r\n'));
      var got = 0;
      final enough = Completer<void>();
      s.listen((d) {
        got += d.length;
        if (got > 20000 && !enough.isCompleted) enough.complete();
      }, onError: (Object _) {});
      await enough.future.timeout(const Duration(seconds: 5));
      expect(open, 1, reason: 'one channel holds one connection');
      s.destroy(); // a channel change
      for (var t = 0; t < 50 && open > 0; t++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(open, 0, reason: 'the slot is free for the next channel');
    }
  });

  test('a stream moved to a bare address of the provider goes through as well', () {
    useLiveRoute(LiveRoute('127.0.0.1:1', {'tv.example.test'}));
    expect(liveProxyFor(Uri.parse('http://45.12.33.4:8080/live/1.ts')), 'PROXY 127.0.0.1:1');
    expect(liveProxyFor(Uri.parse('http://10.0.0.5/tuner')), 'DIRECT');
    expect(liveProxyFor(Uri.parse('https://torrentio.strem.fun/x')), 'DIRECT');
  });
}
