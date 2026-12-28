import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vesper/core/lights/lights.dart';
import 'package:vesper/core/lights/lights_monkey.dart';

// The room's lights with a film (the owner, 2026-12-27), against two pretend Govee lights on this machine.

class _Bulb {
  _Bulb(this.on, this.level);
  int on, level;
  int get now => on == 0 ? 0 : level;
  late RawDatagramSocket s;
  Future<void> open(String ip) async {
    s = await RawDatagramSocket.bind(ip, 4003);
    s.listen((_) {
      final d = s.receive();
      if (d == null) return;
      final m = (jsonDecode(utf8.decode(d.data)) as Map)['msg'] as Map;
      if (m['cmd'] == 'turn') on = (m['data'] as Map)['value'] as int;
      if (m['cmd'] == 'brightness') level = (m['data'] as Map)['value'] as int;
      if (m['cmd'] == 'devStatus') {
        s.send(utf8.encode(jsonEncode({'msg': {'cmd': 'devStatus', 'data': {'onOff': on, 'brightness': level}}})), d.address, 4002);
      }
    });
  }
}

void main() {
  test('the hours', () {
    expect(Lights.inHours(18, 18, 6), isTrue);
    expect(Lights.inHours(2, 18, 6), isTrue);
    expect(Lights.inHours(6, 18, 6), isFalse);
    expect(Lights.inHours(12, -1, 6), isTrue, reason: 'any time');
    expect(Lights.inHours(13, 12, 20), isTrue);
    expect(lightsHour(18), '6:00 PM');
    expect(lightsHour(0), '12:00 AM');
  });

  test('down with a film, up in a pause, back at the end; one that is off stays off', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues({
      'lights': jsonEncode({
        'govee': [
          ['g:A', 'Govee A', true],
          ['g:B', 'Govee B', true],
        ],
        'govee_at': {'g:A': '127.0.0.2', 'g:B': '127.0.0.3'},
        'use': ['g:A', 'g:B'],
      }),
    });
    final a = _Bulb(1, 80), b = _Bulb(0, 30);
    await a.open('127.0.0.2');
    await b.open('127.0.0.3');
    final l = Lights();
    await l.put('home_only', false);
    final first = Object(), next = Object();
    Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

    await l.playing(first, film: false);
    await wait(600);
    expect(a.now, 80, reason: 'a game, not asked for');

    await l.playing(first, film: true);
    await wait(3000);
    expect((a.now, b.now), (0, 0));
    l.paused(first);
    await wait(1900);
    expect((a.now, b.now), (20, 0));

    // the next episode opens before the last one's player goes: nothing flickers
    await l.playing(next, film: true);
    l.over(first);
    await wait(3000);
    expect(a.now, 0);
    l.over(next);
    await wait(3600);
    expect((a.now, b.now), (80, 0), reason: 'as they were');

    // the switch at the top: nothing moves, and nothing is forgotten
    await l.put('on', false);
    final off = Object();
    await l.playing(off, film: true);
    await wait(1500);
    expect(a.now, 80, reason: 'switched off');
    expect(l.all.where(l.uses).length, 2);
    await l.put('on', true);
    await l.playing(off, film: true);
    await wait(3000);
    expect(a.now, 0);
    l.over(off);
    await wait(3600);
    expect(a.now, 80);
    a.s.close();
    b.s.close();
  }, skip: Platform.isLinux ? false : 'needs more than one local address');

  test('Alexa: the token tried, the buttons by their names, one pressed at each moment', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues({});
    final pressed = <String>[];
    Monkey.client = MockClient((r) async {
      expect(r.url.query, isEmpty, reason: 'no token in an address');
      if (r.headers['Authorization'] != 'Bearer right') return http.Response('{"success":false,"error":"INVALID_TOKEN"}', 401);
      if (r.url.path == '/trigger') {
        pressed.add('${(jsonDecode(r.body) as Map)['device']}');
        return http.Response('{"success":true,"data":"OK"}', 200);
      }
      return http.Response(jsonEncode({'success': true, 'data': [
        {'id': 'echo', 'name': 'Kitchen end', 'capability': 'speakers'},
        {'id': 'c', 'name': 'Movie ends', 'capability': 'routines'},
        {'id': 'b', 'name': 'Pelicula en pausa', 'capability': 'routines'},
        {'id': 'a', 'name': 'Movie starts', 'capability': 'routines'},
      ]}), 200);
    });
    addTearDown(() => Monkey.client = null);
    final l = Lights();
    await l.put('home_only', false);
    expect(await l.connectAlexa('wrong'), contains('did not take that token'));
    expect(l.alexa, isFalse);
    expect(await l.connectAlexa('right'), isNull);
    expect([for (var k = 0; k < 3; k++) l.button(k)], ['a', 'b', 'c']);

    Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
    final p = Object();
    await l.playing(p, film: true);
    await l.playing(p, film: true);
    await wait(100);
    l.paused(p);
    await wait(100);
    await l.playing(p, film: true);
    await wait(100);
    l.over(p);
    await wait(1800);
    expect(pressed, ['a', 'b', 'a', 'c']);

    // the app closed over a film: the end said before it goes; and a player gone before it was looked up takes nothing
    final q = Object(), r = Object();
    await l.playing(q, film: true);
    await wait(100);
    await l.closing();
    expect(pressed.skip(4), ['a', 'c']);
    final late = l.playing(r, film: true);
    l.over(r);
    await late;
    await wait(200);
    expect(pressed.length, 6);

    // away from home
    await l.put('home_only', true);
    await l.put('home', ['1.2.3']);
    expect(await l.atHome(), isFalse);
    await l.playing(Object(), film: true);
    await wait(200);
    expect(pressed.length, 6);
  });
}
