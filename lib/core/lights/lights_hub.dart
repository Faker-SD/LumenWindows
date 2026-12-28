import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/dart.dart' show DartSha256;

// The makes of lights Lumen can reach on the home's own network, with no cloud. The same file on the phone (lumen-tv,
// mobile/lib) and the PC (LumenWindows, lib/core/lights); the TV has them as Lutron.java and Govee.java.

/// A light: its zone's number at the Lutron hub, or its make's letter and its own id; whether it dims or only goes on and off.
class Light {
  const Light(this.id, this.name, this.dims);
  final String id, name;
  final bool dims;

  /// On the Wi-Fi by itself, with no hub.
  bool get wifi => const ['g:', 'w:', 'l:'].any(id.startsWith);
}

/// What pairing with a hub gives: Lumen's key, its certificate from the hub, who signed the hub's, and the hub's own
/// certificate, known again by it.
class HubPass {
  const HubPass(this.key, this.cert, this.ca, this.hub);
  final String key, cert, ca, hub;
}

/// A Lutron Smart Hub (Caseta, RA2 Select, RadioRA 3): one JSON object a line over TLS, both sides with a certificate. The
/// messages, and the pairing certificate below (published, the same for everyone; it opens nothing until the hub's button
/// is pressed), are as pylutron-caseta has them (github.com/gurumitts/pylutron-caseta, Apache License 2.0).
class LutronHub {
  LutronHub._(this._s) {
    _in = StreamIterator(utf8.decoder.bind(_s).transform(const LineSplitter()));
  }
  final SecureSocket _s;
  late final StreamIterator<String> _in;
  int _asked = 0;

  static const pairPort = 8083, port = 8081;

  /// Asks the hub for a certificate of Lumen's own. [ready]: the hub waits for its button, with what gives that up.
  static Future<HubPass> pair(String host, {void Function(void Function() stop)? ready, Duration press = const Duration(minutes: 3), int pairAt = pairPort, int at = port}) async {
    final (key, request) = await Isolate.run(_keyAndRequest);
    final c = await _open(host, pairAt, _pairCert, _pairKey, null);
    try {
      ready?.call(c.close);
      final end = DateTime.now().add(press);
      while (true) {
        final m = await c._line(end.difference(DateTime.now()));
        final can = _at(m, ['Body', 'Status', 'Permissions']);
        if ('${_at(m, ['Header', 'ContentType']) ?? ''}'.startsWith('status;') && can is List && can.contains('PhysicalAccess')) break;
      }
      c._send({
        'Header': {'RequestType': 'Execute', 'Url': '/pair', 'ClientTag': 'get-cert'},
        'Body': {
          'CommandType': 'CSR',
          'Parameters': {'CSR': request, 'DisplayName': 'Lumen', 'DeviceUID': '000000000000', 'Role': 'Admin'},
        },
      });
      while (true) {
        final m = await c._line(const Duration(seconds: 10));
        if (_at(m, ['Header', 'ClientTag']) != 'get-cert') continue;
        final got = _at(m, ['Body', 'SigningResult']);
        if (got is! Map) throw const HttpException('no certificate');
        final cert = '${got['Certificate']}', ca = '${got['RootCertificate']}';
        // who the hub is from now on: the certificate it shows at its own door, right after its button
        final first = await _open(host, at, cert, key, null);
        final hub = first._shown;
        first.close();
        return HubPass(key, cert, ca, hub);
      }
    } finally {
      c.close();
    }
  }

  /// The hub paired with, and only that one.
  static Future<LutronHub> connect(String host, HubPass p, {int at = port}) => _open(host, at, p.cert, p.key, p.hub);

  String get _shown => base64.encode(const DartSha256().hashSync(_s.peerCertificate?.der ?? Uint8List(0)).bytes);

  static Future<LutronHub> _open(String host, int port, String cert, String key, String? hub) async {
    final ctx = SecurityContext(withTrustedRoots: false)
      ..useCertificateChainBytes(utf8.encode(cert))
      ..usePrivateKeyBytes(utf8.encode(key));
    // its certificate is its own, for no name on the internet: it's known by that certificate itself, below
    final s = await SecureSocket.connect(host, port, context: ctx, timeout: const Duration(seconds: 5), onBadCertificate: (_) => true);
    final c = LutronHub._(s);
    unawaited(s.done.then((_) {}, onError: (_) {}));
    if (hub != null && c._shown != hub) {
      c.close();
      throw const HandshakeException('not the hub paired with');
    }
    return c;
  }

  /// The lights: dimmers and switches, not the shades, the fans or the remotes.
  Future<List<Light>> lights() async {
    final l = <Light>[];
    for (final d in await _list('/device', 'Devices')) {
      final z = d['LocalZones'];
      final kind = kindOf('${d['DeviceType']}');
      if (z is! List || z.isEmpty || kind == 0) continue;
      final full = d['FullyQualifiedName'];
      l.add(Light(_id(z.first), full is List && full.isNotEmpty ? full.join(' · ') : '${d['Name']}', kind == 2));
    }
    if (l.isNotEmpty) return l;
    // the bigger systems (RadioRA 3) list them by room
    for (final r in await _list('/area', 'Areas')) {
      for (final z in await _list('/area/${_id(r)}/associatedzone', 'Zones')) {
        final kind = kindOf('${z['ControlType']}');
        if (kind != 0) l.add(Light(_id(z), '${r['Name']} · ${z['Name']}', kind == 2));
      }
    }
    return l;
  }

  /// 2 a dimmer, 1 a switch, 0 not a light.
  static int kindOf(String type) {
    final t = type.toLowerCase();
    if (const ['shade', 'fan', 'blind', 'drape', 'keypad', 'pico', 'remote'].any(t.contains)) return 0;
    if (t.contains('dimm') || t == 'whitetune' || t == 'powpak0-10v') return 2;
    return t.contains('switch') ? 1 : 0;
  }

  /// The lights' levels now, 0 to 100; one the hub doesn't say isn't in it.
  Future<Map<Light, int>> levels(List<Light> of) async {
    final tags = {for (final l in of) _put('ReadRequest', '/zone/${l.id}/status'): l};
    final got = await _wait(tags.keys);
    return {
      for (final e in tags.entries)
        if (_at(got[e.key], ['ZoneStatus', 'Level']) case final num v) e.value: v.round(),
    };
  }

  /// Each light to its level, together, taking [seconds] when it dims.
  Future<void> set(Map<Light, int> to, int seconds) async {
    Map<String, Object> go(int v) => {
      'Command': {
        'CommandType': 'GoToLevel',
        'Parameter': [
          {'Type': 'Level', 'Value': v},
        ],
      },
    };
    String url(Light l) => '/zone/${l.id}/commandprocessor';
    final dimmed = {
      for (final e in to.entries)
        if (e.key.dims)
          _put('CreateRequest', url(e.key), {
            'Command': {
              'CommandType': 'GoToDimmedLevel',
              'DimmedLevelParameters': {'Level': e.value, 'FadeTime': '00:00:${'$seconds'.padLeft(2, '0')}'},
            },
          }): e.key,
    };
    final plain = [
      for (final e in to.entries)
        if (!e.key.dims) _put('CreateRequest', url(e.key), go(e.value)),
    ];
    final got = await _wait(dimmed.keys);
    // one that won't dim with a time: put there plainly
    for (final e in dimmed.entries) {
      if (!got.containsKey(e.key)) plain.add(_put('CreateRequest', url(e.value), go(to[e.value]!)));
    }
    await _wait(plain);
  }

  /// Asked now and then, so the line stays open through a film.
  Future<void> ping() => _wait([_put('ReadRequest', '/server/1/status/ping')]);

  void close() => _s.destroy();

  // ---- the lines ----

  Future<List<Map<String, dynamic>>> _list(String url, String of) async {
    final tag = _put('ReadRequest', url);
    final l = _at((await _wait([tag]))[tag], [of]);
    return l is List ? l.whereType<Map<String, dynamic>>().toList() : const [];
  }

  String _put(String what, String url, [Object? body]) {
    final tag = 'lumen-${++_asked}';
    final m = <String, Object>{
      'CommuniqueType': what,
      'Header': {'ClientTag': tag, 'Url': url},
    };
    if (body != null) m['Body'] = body;
    _send(m);
    return tag;
  }

  final _early = <String, Map<String, dynamic>>{};

  /// The answers to all of these, by tag; one refused isn't in it.
  Future<Map<String, Map<String, dynamic>>> _wait(Iterable<String> tags) async {
    final left = tags.toSet(), got = <String, Map<String, dynamic>>{};
    void take(String tag, Map<String, dynamic> m) {
      left.remove(tag);
      if (!'${_at(m, ['Header', 'StatusCode']) ?? 200}'.startsWith('2')) return;
      final b = m['Body'];
      got[tag] = b is Map<String, dynamic> ? b : {};
    }

    for (final t in left.toList()) {
      if (_early.remove(t) case final m?) take(t, m);
    }
    while (left.isNotEmpty) {
      final m = await _line(const Duration(seconds: 6));
      final tag = '${_at(m, ['Header', 'ClientTag']) ?? ''}';
      if (left.contains(tag)) {
        take(tag, m);
      } else if (tag.startsWith('lumen-')) {
        // the answer to another one sent with these, waited for next
        _early[tag] = m;
      }
    }
    return got;
  }

  void _send(Object o) => _s.write('${jsonEncode(o)}\r\n');

  Future<Map<String, dynamic>> _line(Duration wait) async {
    while (true) {
      if (!await _in.moveNext().timeout(wait)) throw const SocketException('the hub closed the line');
      final t = _in.current.trim();
      if (t.isEmpty) continue;
      if (jsonDecode(t) case final Map<String, dynamic> m) return m;
    }
  }

  static Object? _at(Object? o, List<String> path) {
    for (final k in path) {
      if (o is! Map) return null;
      o = o[k];
    }
    return o;
  }

  static String _id(Object? o) => o is Map ? '${o['href']}'.split('/').last : '';
}

/// Govee lights with "LAN Control" on in Govee's own app: small JSON messages over UDP, as Govee publishes them. Asked for on
/// port 4001, told on 4003, they answer on 4002.
class Govee {
  /// The lights on this network: id → (model, address). Each of [hosts] is asked too: a message to everyone often doesn't
  /// get through a Wi-Fi repeater, and an iPhone doesn't let an app send one.
  static Future<Map<String, (String, String)>> find(List<String> hosts, {Duration wait = const Duration(seconds: 3)}) async {
    final found = <String, (String, String)>{};
    final s = await _socket((from, cmd, d) {
      final id = d['device'];
      if (cmd == 'scan' && id is String && id.isNotEmpty) found[id] = ('${d['sku'] ?? 'light'}', from);
    });
    try {
      final ask = _message('scan', {'account_topic': 'reserve'});
      for (var go = 0; go < 2; go++) {
        _to(s, '239.255.255.250', 4001, ask);
        for (var i = 0; i < hosts.length; i++) {
          _to(s, hosts[i], 4001, ask);
          // a few at a time: a burst is dropped
          if (i % 16 == 15) await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        await Future<void>.delayed(wait ~/ 2);
      }
    } finally {
      s.close();
    }
    return found;
  }

  /// Each one's level now, by address: 0 when off; one that doesn't answer isn't in it.
  static Future<Map<String, int>> levels(Iterable<String> hosts) async {
    final got = <String, int>{};
    final want = hosts.toSet();
    final s = await _socket((from, cmd, d) {
      if (cmd != 'devStatus') return;
      final b = d['brightness'];
      got[from] = d['onOff'] == 0 ? 0 : (b is num ? b.round() : 100).clamp(1, 100);
    });
    try {
      for (var go = 0; go < 30 && !got.keys.toSet().containsAll(want); go++) {
        if (go % 10 == 0) {
          for (final h in want) {
            if (!got.containsKey(h)) _to(s, h, 4003, _message('devStatus', const {}));
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    } finally {
      s.close();
    }
    return got;
  }

  /// Each to its level, by address, stepping there from [was]: they have no slow way of their own.
  static Future<void> set(Map<String, int> to, Map<String, int> was, int seconds) async {
    final s = await _socket((from, cmd, data) {});
    void turn(String h, bool on) => _to(s, h, 4003, _message('turn', {'value': on ? 1 : 0}));
    void bright(String h, int v) => _to(s, h, 4003, _message('brightness', {'value': v}));
    try {
      final steps = max(1, seconds * 5);
      for (var k = 1; k <= steps; k++) {
        for (final e in to.entries) {
          final from = was[e.key] ?? e.value, v = from + (e.value - from) * k ~/ steps;
          // lit first, or a brightness told to one that's off is lost
          if (k == 1 && from == 0 && e.value > 0) turn(e.key, true);
          if (v > 0) bright(e.key, v);
        }
        if (k < steps) await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      // said three times at the end: a message can be lost and no one answers these
      for (var go = 0; go < 3; go++) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        for (final e in to.entries) {
          turn(e.key, e.value > 0);
          if (e.value > 0) bright(e.key, e.value);
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    } finally {
      s.close();
    }
  }

  static Future<RawDatagramSocket> _socket(void Function(String from, String cmd, Map<String, dynamic> data) hear) async {
    final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 4002);
    s.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = s.receive();
      if (d == null) return;
      try {
        final m = (jsonDecode(utf8.decode(d.data)) as Map<String, dynamic>)['msg'] as Map<String, dynamic>;
        if (m['data'] case final Map<String, dynamic> data) hear(d.address.address, '${m['cmd']}', data);
      } on Object {
        // something else's
      }
    }, onError: (Object _) {});
    return s;
  }

  static void _to(RawDatagramSocket s, String host, int port, List<int> b) {
    try {
      s.send(b, InternetAddress(host), port);
    } on Object {
      // no way there from this network
    }
  }

  static List<int> _message(String cmd, Map<String, Object> data) => utf8.encode(jsonEncode({
    'msg': {'cmd': cmd, 'data': data},
  }));
}

/// Every other address of this device's own home network.
Future<List<String>> neighbours() async => [for (final e in (await networks()).entries) for (var i = 1; i < 255; i++) if ('$i' != e.value) '${e.key}.$i'];

/// The home networks this device is on now: the first three numbers of its address there, and its last. None away from any
/// Wi-Fi.
Future<Map<String, String>> networks() async {
  final nets = <String, String>{};
  try {
    for (final n in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      // a virtual machine's, or a private tunnel's
      if (RegExp('^(utun|tun|ppp|ipsec|pdp_ip|rmnet|docker|br-)|vEthernet|WSL|VirtualBox|VMware', caseSensitive: false).hasMatch(n.name)) continue;
      for (final a in n.addresses) {
        final p = a.address.split('.');
        final home = p[0] == '10' || p[0] == '192' && p[1] == '168' || p[0] == '172' && int.parse(p[1]) >= 16 && int.parse(p[1]) < 32;
        if (home && nets.length < 3) nets[p.take(3).join('.')] = p[3];
      }
    }
  } on Object {
    // no network
  }
  return nets;
}

/// The Lutron hubs on this network: each address knocked on at the hub's own two doors.
Future<List<String>> findHubs() async {
  final all = await neighbours(), found = <String>[];
  var at = 0;
  Future<bool> answers(String h, int port) async {
    try {
      (await Socket.connect(h, port, timeout: const Duration(milliseconds: 800))).destroy();
      return true;
    } on Object {
      return false;
    }
  }

  await Future.wait([
    for (var k = 0; k < 40; k++)
      Future(() async {
        while (at < all.length) {
          final h = all[at++];
          if (await answers(h, LutronHub.pairPort) && await answers(h, LutronHub.port)) found.add(h);
        }
      }),
  ]);
  return found;
}

// ---- a key and a request for a certificate, written out by hand: Dart has nothing for them -------------------------

/// A new RSA key (PKCS #8) and a request for a certificate in the name "Lumen" (PKCS #10), both as PEM.
(String, String) _keyAndRequest() {
  final r = Random.secure(), e = BigInt.from(65537);
  late BigInt p, q, n, d;
  do {
    p = _prime(r, e);
    q = _prime(r, e);
    n = p * q;
  } while (p == q || n.bitLength != 2048);
  if (p < q) (p, q) = (q, p);
  final phi = (p - BigInt.one) * (q - BigInt.one);
  d = e.modInverse(phi);
  const oid = [0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01];
  final rsa = [...oid, 0x01, 0x05, 0x00], signed = [...oid, 0x0b, 0x05, 0x00];
  final key = _der(0x30, [
    [2, 1, 0],
    rsa,
    _der(4, [
      _der(0x30, [
        for (final v in [BigInt.zero, n, e, d, p, q, d % (p - BigInt.one), d % (q - BigInt.one), q.modInverse(p)]) _int(v),
      ]),
    ]),
  ]);
  final name = _der(0x30, [
    _der(0x31, [
      _der(0x30, [
        [0x06, 0x03, 0x55, 0x04, 0x03],
        _der(0x0c, [utf8.encode('Lumen')]),
      ]),
    ]),
  ]);
  final public = _der(0x30, [
    rsa,
    _der(3, [
      [0],
      _der(0x30, [_int(n), _int(e)]),
    ]),
  ]);
  final info = _der(0x30, [
    [2, 1, 0],
    name,
    public,
    [0xa0, 0],
  ]);
  // PKCS #1 v1.5: the hash, named, padded to the key's length
  final hash = _der(0x30, [
    [0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00],
    _der(4, [const DartSha256().hashSync(info).bytes]),
  ]);
  final block = [0, 1, ...List.filled(256 - 3 - hash.length, 0xff), 0, ...hash];
  final sig = _bytes(_number(block).modPow(d, n), 256);
  final request = _der(0x30, [
    info,
    signed,
    _der(3, [
      [0],
      sig,
    ]),
  ]);
  return (_pem('PRIVATE KEY', key), _pem('CERTIFICATE REQUEST', request));
}

BigInt _prime(Random r, BigInt e) {
  // small primes tried first: most numbers fall there, without the slow test
  final small = <int>[];
  for (var i = 3; i < 4000; i += 2) {
    if (small.every((p) => i % p != 0)) small.add(i);
  }
  BigInt random(int bytes) => _number([for (var i = 0; i < bytes; i++) r.nextInt(256)]);
  while (true) {
    // 1024 bits, the top two set, so two of them make 2048
    final from = random(128) | (BigInt.from(3) << 1022) | BigInt.one;
    final rest = [for (final p in small) (from % BigInt.from(p)).toInt()];
    for (var step = 0; step < 4000; step += 2) {
      var bad = false;
      for (var i = 0; i < small.length && !bad; i++) {
        bad = (rest[i] + step) % small[i] == 0;
      }
      if (bad) continue;
      final n = from + BigInt.from(step);
      if (n.bitLength != 1024) break;
      if ((n - BigInt.one).gcd(e) == BigInt.one && _isPrime(n, random)) return n;
    }
  }
}

/// Miller and Rabin's test, ten times over.
bool _isPrime(BigInt n, BigInt Function(int bytes) random) {
  final m = n - BigInt.one;
  var s = 0;
  while ((m >> s).isEven) {
    s++;
  }
  final d = m >> s;
  for (var i = 0; i < 10; i++) {
    final a = BigInt.two + random(120);
    var x = a.modPow(d, n);
    if (x == BigInt.one || x == m) continue;
    var maybe = false;
    for (var k = 1; k < s && !maybe; k++) {
      x = x * x % n;
      maybe = x == m;
    }
    if (!maybe) return false;
  }
  return true;
}

BigInt _number(List<int> b) => BigInt.parse([for (final x in b) x.toRadixString(16).padLeft(2, '0')].join(), radix: 16);

List<int> _bytes(BigInt v, int length) {
  final h = v.toRadixString(16).padLeft(length * 2, '0');
  return [for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];
}

List<int> _int(BigInt v) {
  final b = _bytes(v, max(1, (v.bitLength + 7) ~/ 8));
  return _der(2, [if (b.first >= 0x80) [0], b]);
}

/// One DER element: its tag, its length, then the parts.
List<int> _der(int tag, List<List<int>> parts) {
  final body = [for (final p in parts) ...p], n = body.length;
  return [tag, if (n >= 256) ...[0x82, n >> 8, n & 255] else if (n >= 128) ...[0x81, n] else n, ...body];
}

String _pem(String what, List<int> der) {
  final b = base64.encode(der);
  return '-----BEGIN $what-----\n${[for (var i = 0; i < b.length; i += 64) b.substring(i, min(b.length, i + 64))].join('\n')}\n-----END $what-----\n';
}

const _pairCert = '''
-----BEGIN CERTIFICATE-----
MIIECjCCAvKgAwIBAgIBAzANBgkqhkiG9w0BAQ0FADCBlzELMAkGA1UEBhMCVVMx
FTATBgNVBAgTDFBlbm5zeWx2YW5pYTElMCMGA1UEChMcTHV0cm9uIEVsZWN0cm9u
aWNzIENvLiwgSW5jLjEUMBIGA1UEBxMLQ29vcGVyc2J1cmcxNDAyBgNVBAMTK0Nh
c2V0YSBMb2NhbCBBY2Nlc3MgUHJvdG9jb2wgQ2VydCBBdXRob3JpdHkwHhcNMTUx
MDMxMDAwMDAwWhcNMzUxMDMxMDAwMDAwWjB+MQswCQYDVQQGEwJVUzEVMBMGA1UE
CBMMUGVubnN5bHZhbmlhMSUwIwYDVQQKExxMdXRyb24gRWxlY3Ryb25pY3MgQ28u
LCBJbmMuMRQwEgYDVQQHEwtDb29wZXJzYnVyZzEbMBkGA1UEAxMSQ2FzZXRhIEFw
cGxpY2F0aW9uMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAyAOELqTw
WNkF8ofSYJ9QkOHAYMmkVSRjVvZU2AqFfaZYCfWLoors7EBeQrsuGyojqxCbtRUd
l2NQrkPrGVw9cp4qsK54H8ntVadNsYi7KAfDW8bHQNf3hzfcpe8ycXcdVPZram6W
pM9P7oS36jV2DLU59A/OGkcO5AkC0v5ESqzab3qaV3ZvELP6qSt5K4MaJmm8lZT2
6deHU7Nw3kR8fv41qAFe/B0NV7IT+hN+cn6uJBxG5IdAimr4Kl+vTW9tb+/Hh+f+
pQ8EzzyWyEELRp2C72MsmONarnomei0W7dVYbsgxUNFXLZiXBdtNjPCMv1u6Znhm
QMIu9Fhjtz18LwIDAQABo3kwdzAJBgNVHRMEAjAAMB0GA1UdDgQWBBTiN03yqw/B
WK/jgf6FNCZ8D+SgwDAfBgNVHSMEGDAWgBSB7qznOajKywOtZypVvV7ECAsgZjAL
BgNVHQ8EBAMCBaAwHQYDVR0lBBYwFAYIKwYBBQUHAwEGCCsGAQUFBwMCMA0GCSqG
SIb3DQEBDQUAA4IBAQABdgPkGvuSBCwWVGO/uzFEIyRius/BF/EOZ7hMuZluaF05
/FT5PYPWg+UFPORUevB6EHyfezv+XLLpcHkj37sxhXdDKB4rrQPNDY8wzS9DAqF4
WQtGMdY8W9z0gDzajrXRbXkYLDEXnouUWA8+AblROl1Jr2GlUsVujI6NE6Yz5JcJ
zDLVYx7pNZkhYcmEnKZ30+ICq6+0GNKMW+irogm1WkyFp4NHiMCQ6D2UMAIMfeI4
xsamcaGquzVMxmb+Py8gmgtjbpnO8ZAHV6x3BG04zcaHRDOqyA4g+Xhhbxp291c8
B31ZKg0R+JaGyy6ZpE5UPLVyUtLlN93V2V8n66kR
-----END CERTIFICATE-----
''';

const _pairKey = '''
-----BEGIN RSA PRIVATE KEY-----
MIIEpQIBAAKCAQEAyAOELqTwWNkF8ofSYJ9QkOHAYMmkVSRjVvZU2AqFfaZYCfWL
oors7EBeQrsuGyojqxCbtRUdl2NQrkPrGVw9cp4qsK54H8ntVadNsYi7KAfDW8bH
QNf3hzfcpe8ycXcdVPZram6WpM9P7oS36jV2DLU59A/OGkcO5AkC0v5ESqzab3qa
V3ZvELP6qSt5K4MaJmm8lZT26deHU7Nw3kR8fv41qAFe/B0NV7IT+hN+cn6uJBxG
5IdAimr4Kl+vTW9tb+/Hh+f+pQ8EzzyWyEELRp2C72MsmONarnomei0W7dVYbsgx
UNFXLZiXBdtNjPCMv1u6ZnhmQMIu9Fhjtz18LwIDAQABAoIBAQCXDtDNyZQcBgwP
17RzdN8MDPOWJbQO+aRtES2S3J9k/jSPkPscj3/QDe0iyOtRaMn3cFuor4HhzAgr
FPCB/sAJyJrFRX9DwuWUQv7SjkmLOhG5Rq9FsdYoMXBbggO+3g8xE8qcX1k2r7vW
kDW2lRnLDzPtt+IYxoHgh02yvIYnPn1VLuryM0+7eUrTVmdHQ1IGS5RRAGvtoFjf
4QhkkwLzZzCBly/iUDtNiincwRx7wUG60c4ZYu/uBbdJKT+8NcDLnh6lZyJIpGns
jjZvvYA9kgCB2QgQ0sdvm0rA31cbc72Y2lNdtE30DJHCQz/K3X7T0PlfR191NMiX
E7h2I/oBAoGBAPor1TqsQK0tT5CftdN6j49gtHcPXVoJQNhPyQldKXADIy8PVGnn
upG3y6wrKEb0w8BwaZgLAtqOO/TGPuLLFQ7Ln00nEVsCfWYs13IzXjCCR0daOvcF
3FCb0IT/HHym3ebtk9gvFY8Y9AcV/GMH5WkAufWxAbB7J82M//afSghPAoGBAMys
g9D0FYO/BDimcBbUBpGh7ec+XLPaB2cPM6PtXzMDmkqy858sTNBLLEDLl+B9yINi
FYcxpR7viNDAWtilVGKwkU3hM514k+xrEr7jJraLzd0j5mjp55dnmH0MH0APjEV0
qum+mIJmWXlkfKKIiIDgr6+FwIiF5ttSbX1NwnYhAoGAMRvjqrXfqF8prEk9xzra
7ZldM7YHbEI+wXfADh+En+FtybInrvZ3UF2VFMIQEQXBW4h1ogwfTkn3iRBVje2x
v4rHRbzykjwF48XPsTJWPg2E8oPK6Wz0F7rOjx0JOYsEKm3exORRRhru5Gkzdzk4
lok29/z8SOmUIayZHo+cV88CgYEAgPsmhoOLG19A9cJNWNV83kHBfryaBu0bRSMb
U+6+05MtpG1pgaGVNp5o4NxsdZhOyB0DnBL5D6m7+nF9zpFBwH+s0ftdX5sg/Rfs
1Eapmtg3f2ikRvFAdPVf7024U9J4fzyqiGsICQUe1ZUxxetsumrdzCrpzh80AHrN
bO2X4oECgYEAxoVXNMdFH5vaTo3X/mOaCi0/j7tOgThvGh0bWcRVIm/6ho1HXk+o
+kY8ld0vCa7VvqT+iwPt+7x96qesVPyWQN3+uLz9oL3hMOaXCpo+5w8U2Qxjinod
uHnNjMTXCVxNy4tkARwLRwI+1aV5PMzFSi+HyuWmBaWOe19uz3SFbYs=
-----END RSA PRIVATE KEY-----
''';
