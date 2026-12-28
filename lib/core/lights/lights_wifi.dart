import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'lights_hub.dart' show Govee;

/// The makes whose lights are on the Wi-Fi by themselves, with no hub and no button (the owner, 2026-12-28: "any other one
/// people use?"): Govee, WiZ and LIFX, each with its own small messages over UDP, as they publish them. The same file on the
/// phone and the PC; WifiLights.java on the TV.
abstract class WifiLights {
  /// The letter its lights' ids begin with, before a colon.
  String get letter;

  /// The lights on this network, each of [hosts] asked: id → (what to call it, its address).
  Future<Map<String, (String, String)>> find(List<String> hosts, {Duration wait = const Duration(seconds: 3)});

  /// Each one's level now, by address: 0 when off; one that doesn't answer isn't in it.
  Future<Map<String, int>> levels(Iterable<String> hosts);

  Future<void> set(Map<String, int> to, Map<String, int> was, int seconds);

  static final all = <WifiLights>[_Govee(), Wiz(), Lifx()];
}

class _Govee extends WifiLights {
  @override
  String get letter => 'g';

  @override
  Future<Map<String, (String, String)>> find(List<String> hosts, {Duration wait = const Duration(seconds: 3)}) async => {
    for (final e in (await Govee.find(hosts, wait: wait)).entries) e.key: ('Govee ${e.value.$1}', e.value.$2),
  };

  @override
  Future<Map<String, int>> levels(Iterable<String> hosts) => Govee.levels(hosts);

  @override
  Future<void> set(Map<String, int> to, Map<String, int> was, int seconds) => Govee.set(to, was, seconds);
}

/// WiZ (Philips' cheaper ones): JSON on port 38899. They dim down to 10.
class Wiz extends WifiLights {
  static const _port = 38899;
  static final _get = utf8.encode('{"method":"getPilot","params":{}}');

  @override
  String get letter => 'w';

  @override
  Future<Map<String, (String, String)>> find(List<String> hosts, {Duration wait = const Duration(seconds: 3)}) async {
    final found = <String, (String, String)>{};
    await _ask(hosts, _port, _get, 2, wait ~/ 2, (from, b) {
      final mac = _result(b)?['mac'];
      if (mac is String && mac.isNotEmpty) found[mac] = ('WiZ', from);
      return false;
    });
    return found;
  }

  @override
  Future<Map<String, int>> levels(Iterable<String> hosts) async {
    final got = <String, int>{}, want = hosts.toSet();
    await _ask(want, _port, _get, 3, const Duration(milliseconds: 500), (from, b) {
      final r = _result(b), d = r?['dimming'];
      // a plug has no "dimming"
      if (r != null && r['state'] is bool) got[from] = r['state'] == true ? (d is num ? d.round() : 100).clamp(1, 100) : 0;
      return got.length >= want.length;
    });
    return got;
  }

  /// In steps, it has no slow way of its own; the last one said three times, as a message can be lost.
  @override
  Future<void> set(Map<String, int> to, Map<String, int> was, int seconds) async {
    final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    s.listen((_) => s.receive(), onError: (Object _) {});
    try {
      final steps = max(1, seconds * 4);
      for (var k = 1; k <= steps + 2; k++) {
        final last = k >= steps;
        for (final e in to.entries) {
          final from = was[e.key] ?? e.value, v = last ? e.value : from + (e.value - from) * k ~/ steps;
          if (v <= 0 && !last) continue;
          _to(s, e.key, _port, utf8.encode(jsonEncode({'method': 'setPilot', 'params': v <= 0 ? {'state': false} : {'state': true, 'dimming': max(10, v)}})));
        }
        await Future<void>.delayed(Duration(milliseconds: last ? 80 : 250));
      }
    } finally {
      s.close();
    }
  }

  static Map<String, dynamic>? _result(Uint8List b) {
    try {
      final r = (jsonDecode(utf8.decode(b)) as Map<String, dynamic>)['result'];
      return r is Map<String, dynamic> ? r : null;
    } on Object {
      return null;
    }
  }
}

/// LIFX: its own binary messages on port 56700. It fades by itself, keeping each light's color.
class Lifx extends WifiLights {
  static const _port = 56700;

  /// Each one's color as last read (hue, saturation, kelvin), by address: a brightness is only set along with it.
  final _colors = <String, (int, int, int)>{};

  @override
  String get letter => 'l';

  @override
  Future<Map<String, (String, String)>> find(List<String> hosts, {Duration wait = const Duration(seconds: 3)}) async {
    final found = <String, (String, String)>{};
    await _ask(hosts, _port, _message(101, 0), 2, wait ~/ 2, (from, b) {
      if (!_state(from, b)) return false;
      final id = [for (final x in b.sublist(8, 14)) x.toRadixString(16).padLeft(2, '0')].join();
      final name = utf8.decode(b.sublist(48, 80).takeWhile((x) => x != 0).toList(), allowMalformed: true).trim();
      found[id] = (name.isEmpty ? 'LIFX' : 'LIFX $name', from);
      return false;
    });
    return found;
  }

  @override
  Future<Map<String, int>> levels(Iterable<String> hosts) async {
    final got = <String, int>{}, want = hosts.toSet();
    await _ask(want, _port, _message(101, 0), 3, const Duration(milliseconds: 500), (from, b) {
      if (_state(from, b)) {
        final d = ByteData.sublistView(b);
        got[from] = d.getUint16(46, Endian.little) == 0 ? 0 : max(1, (d.getUint16(40, Endian.little) * 100 / 65535).round());
      }
      return got.length >= want.length;
    });
    return got;
  }

  @override
  Future<void> set(Map<String, int> to, Map<String, int> was, int seconds) async {
    final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    s.listen((_) => s.receive(), onError: (Object _) {});
    try {
      // said three times: a message can be lost
      for (var go = 0; go < 3; go++) {
        for (final e in to.entries) {
          final c = _colors[e.key];
          if (e.value > 0 && c != null) {
            _to(s, e.key, _port, _message(102, 13, (d) {
              d
                ..setUint16(1, c.$1, Endian.little)
                ..setUint16(3, c.$2, Endian.little)
                ..setUint16(5, (e.value * 655.35).round(), Endian.little)
                ..setUint16(7, c.$3, Endian.little)
                ..setUint32(9, seconds * 1000, Endian.little);
            }));
          }
          _to(s, e.key, _port, _message(117, 6, (d) {
            d
              ..setUint16(0, e.value > 0 ? 0xffff : 0, Endian.little)
              ..setUint32(2, seconds * 1000, Endian.little);
          }));
        }
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    } finally {
      s.close();
    }
  }

  /// A light's own state heard, its color kept.
  bool _state(String from, Uint8List b) {
    final d = ByteData.sublistView(b);
    if (b.length < 88 || d.getUint16(32, Endian.little) != 107) return false;
    _colors[from] = (d.getUint16(36, Endian.little), d.getUint16(38, Endian.little), d.getUint16(42, Endian.little));
    return true;
  }

  static Uint8List _message(int type, int size, [void Function(ByteData d)? fill]) {
    final b = Uint8List(36 + size);
    ByteData.sublistView(b)
      ..setUint16(0, b.length, Endian.little)
      // 1024: its protocol; 0x1000: addressable; 0x2000: for any light, whichever is at that address
      ..setUint16(2, 1024 | 0x1000 | 0x2000, Endian.little)
      ..setUint32(4, 0x4c554d45, Endian.little)
      ..setUint16(32, type, Endian.little);
    fill?.call(ByteData.sublistView(b, 36));
    return b;
  }
}

/// Each host asked, [times] over, each time heard for [wait]; done early once [heard] says it has them all.
Future<void> _ask(Iterable<String> hosts, int port, List<int> what, int times, Duration wait, bool Function(String from, Uint8List b) heard) async {
  final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final done = Completer<void>();
  s.listen((e) {
    if (e != RawSocketEvent.read) return;
    final d = s.receive();
    if (d != null && heard(d.address.address, d.data) && !done.isCompleted) done.complete();
  }, onError: (Object _) {});
  try {
    for (var go = 0; go < times && !done.isCompleted; go++) {
      var n = 0;
      for (final h in hosts) {
        _to(s, h, port, what);
        // a few at a time: a burst is dropped
        if (++n % 16 == 0) await Future<void>.delayed(const Duration(milliseconds: 12));
      }
      await Future.any([done.future, Future<void>.delayed(wait)]);
    }
  } finally {
    s.close();
  }
}

void _to(RawDatagramSocket s, String host, int port, List<int> b) {
  try {
    s.send(b, InternetAddress(host), port);
  } on Object {
    // no way there from this network
  }
}
