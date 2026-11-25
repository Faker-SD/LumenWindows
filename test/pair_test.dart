import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:qr/qr.dart';
import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/pair.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/core/sync/vesper_account.dart';
import 'package:vesper/screens/pair_screen.dart';
import 'package:vesper/ui/look.dart';

// Made-up values. Rule 4: nothing here is a real login.
const _fakeUser = 'fixture-viewer';
const _fakePass = 'fixture-p4ss';
const _server = 'http://fixture.test:8080';

Uint8List _hex(String s) {
  final t = s.replaceAll(RegExp(r'\s'), '');
  return Uint8List.fromList([for (var i = 0; i < t.length; i += 2) int.parse(t.substring(i, i + 2), radix: 16)]);
}

String _toHex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

Uint8List _bytes(int n, [int from = 0]) => Uint8List.fromList(List.generate(n, (i) => from + i));

/// What the phone does, written separately from the app's own code.
Uint8List _seal(List<int> key, Uint8List nonce, List<int> plain) {
  final keys = pairSubkeys(key);
  final head = [...nonce, ...chacha20(keys.encrypt, nonce, plain)];
  return Uint8List.fromList([...head, ...Hmac(sha256, keys.sign).convert(head).bytes]);
}

Uint8List _fromText(String s) {
  const letters = '0123456789abcdefghjkmnpqrstvwxyz';
  final out = <int>[];
  var value = 0, bits = 0;
  for (final c in s.split('')) {
    value = value << 5 | letters.indexOf(c);
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      out.add(value >> bits & 255);
      value &= (1 << bits) - 1;
    }
  }
  return Uint8List.fromList(out);
}

const _page = '<html>the page</html>';

/// One session on loopback, and a phone that talks to it.
class _Phone {
  _Phone(this.s) : uri = Uri.parse(s.url.split('#').first), key = _fromText(s.url.split('#').last);
  final PairServer s;
  final Uri uri;
  final Uint8List key;
  final _web = HttpClient();

  static Future<_Phone> start({Duration life = pairLife}) async => _Phone(await PairServer.start(InternetAddress.loopbackIPv4, page: _page, allowLoopback: true, life: life));

  Uint8List form(Map<String, String> f) => _seal(key, _bytes(12, 7), utf8.encode(jsonEncode(f)));

  Uint8List get good => form({'server': _server, 'user': _fakeUser, 'pass': _fakePass});

  /// The status and body, or null when the connection itself went away.
  Future<(int, String)?> post(List<int> body, {Uri? to}) async {
    try {
      final q = await _web.postUrl(to ?? uri);
      q.add(body);
      final r = await q.close();
      return (r.statusCode, await utf8.decodeStream(r));
    } on IOException {
      return null;
    }
  }

  Future<(int, String)?> get({Uri? to}) async {
    try {
      final r = await (await _web.getUrl(to ?? uri)).close();
      return (r.statusCode, await utf8.decodeStream(r));
    } on IOException {
      return null;
    }
  }

  Future<void> close() async {
    await s.close();
    _web.close(force: true);
  }
}

void main() {
  // flutter_test swaps in an HttpClient that answers 400 to everything. These
  // tests talk to a real server on loopback, so they need the real one.
  setUp(() => HttpOverrides.global = null);

  group('the cipher', () {
    test('the block function matches RFC 8439 section 2.3.2', () {
      final block = chacha20Block(_bytes(32), 1, _hex('000000090000004a00000000'));
      expect(
        _toHex(block),
        '10f1e7e4d13b5915500fdd1fa32071c4c7d1f4c733c068030422aa9ac3d46c4e'
        'd2826446079faa0914c2d705d98b02a2b5129cd1de164eb9cbd083e8a2503c4e',
      );
    });

    const ladies = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
    const rfc =
        '6e2e359a2568f98041ba0728dd0d6981e97e7aec1d4360c20a27afccfd9fae0b'
        'f91b65c5524733ab8f593dabcd62b3571639d624e65152ab8f530c359f0861d8'
        '07ca0dbf500d6a6156a38e088a22b65e52bc514d16ccf806818ce91ab7793736'
        '5af90bbf74a35be6b40b8eedf2785e42874d';

    test('encryption matches RFC 8439 section 2.4.2, and undoes itself', () {
      final nonce = _hex('000000000000004a00000000');
      expect(_toHex(chacha20(_bytes(32), nonce, utf8.encode(ladies))), rfc);
      expect(utf8.decode(chacha20(_bytes(32), nonce, _hex(rfc))), ladies);
    });

    test('a fixed message opens, one written by node when this was made', () {
      // Generated with node's own chacha20 and hmac, not with the code in pair.dart.
      final message = _hex(_nodeVector);
      expect(utf8.decode(openPairMessage(_bytes(32), message)!), 'Vesper pairing vector: pässword');
    });

    test('anything altered is refused, wherever the change is', () {
      final key = _bytes(32);
      final good = _seal(key, _bytes(12), utf8.encode('hello'));
      expect(openPairMessage(key, good), isNotNull);
      for (var i = 0; i < good.length; i++) {
        final bad = Uint8List.fromList(good)..[i] ^= 1;
        expect(openPairMessage(key, bad), isNull, reason: 'byte $i');
      }
      expect(openPairMessage(_bytes(32, 1), good), isNull);
      expect(openPairMessage(key, Uint8List(43)), isNull);
    });

    test('an empty message still needs its tag', () {
      expect(openPairMessage(_bytes(32), _seal(_bytes(32), _bytes(12), const [])), isEmpty);
    });

    test('encryption and signing use different keys', () {
      final k = pairSubkeys(_bytes(32));
      expect(k.encrypt, isNot(k.sign));
      expect(k.encrypt, hasLength(32));
    });

    test('secrets come out at the promised length, in letters that type cleanly', () {
      expect(pairText(_bytes(16)), hasLength(26));
      expect(pairText(_bytes(32)), hasLength(52));
      expect(_fromText(pairText(_bytes(32, 200))), _bytes(32, 200));
      expect(pairText(_bytes(32, 200)), matches(RegExp(r'^[0-9a-hjkmnp-tv-z]+$')));
    });
  });

  group('the page script agrees with Dart', () {
    final hasNode = Process.runSync('node', ['--version'], runInShell: true).exitCode == 0;

    Future<List<String>> run(String tail, Directory d) async {
      final f = File(p.join(d.path, 'check.js'))..writeAsStringSync('$pairCryptoJs\n$tail');
      final r = await Process.run('node', [f.path], runInShell: true);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      return (r.stdout as String).trim().split(RegExp(r'\r?\n'));
    }

    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('vpair'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('what the page seals, Dart opens, for every length around a block edge', () async {
      const lengths = [0, 1, 63, 64, 65, 127, 128, 512, 1000, 12288];
      final out = await run('''
var hex=function(b){return Array.from(b).map(function(x){return x.toString(16).padStart(2,'0')}).join('')};
var key=new Uint8Array(32).map(function(_,i){return i*3&255});
${lengths.map((n) => "console.log(hex(seal(key,new Uint8Array(12).map(function(_,i){return i+$n&255}),new Uint8Array($n).map(function(_,i){return i*7&255}))));").join('\n')}
''', dir);
      final key = Uint8List.fromList(List.generate(32, (i) => i * 3 & 255));
      for (var i = 0; i < lengths.length; i++) {
        final plain = openPairMessage(key, _hex(out[i]));
        expect(plain, isNotNull, reason: 'length ${lengths[i]}');
        expect(plain, List.generate(lengths[i], (x) => x * 7 & 255));
      }
    }, skip: hasNode ? false : 'node is not installed');

    test('the page\'s hash and cipher match node\'s own, so neither side only agrees with itself', () async {
      final out = await run('''
var c=require('crypto'),hex=function(b){return Buffer.from(b).toString('hex')};
var m=new Uint8Array(1000).map(function(_,i){return i&255}),bad=0;
for(var n=0;n<300;n+=7){
  var t=m.subarray(0,n),k=new Uint8Array(32).fill(n&255),no=new Uint8Array(12).fill(9);
  if(hex(sha256(t))!==c.createHash('sha256').update(t).digest('hex'))bad++;
  if(hex(hmac(k,t))!==c.createHmac('sha256',k).update(t).digest('hex'))bad++;
  var iv=Buffer.concat([Buffer.from([1,0,0,0]),Buffer.from(no)]);
  if(hex(chacha(k,no,t))!==c.createCipheriv('chacha20',k,iv).update(t).toString('hex'))bad++;
}
console.log(bad);
var ok=fromText('${pairText(_bytes(32))}');console.log(hex(ok));
console.log(pad(new Uint8Array(0)).length,pad(new Uint8Array(511)).length,pad(new Uint8Array(512)).length);
''', dir);
      expect(out[0], '0');
      expect(out[1], _toHex(_bytes(32)));
      expect(out[2], '512 512 1024');
    }, skip: hasNode ? false : 'node is not installed');

    test('padding leaves valid JSON', () {
      final padded = [...utf8.encode('{"link":"x"}'), ...List.filled(40, 32)];
      expect(jsonDecode(utf8.decode(padded)), {'link': 'x'});
    });
  });

  group('choosing the address', () {
    InternetAddress ip(String s) => InternetAddress(s);

    test('private ranges only', () {
      for (final a in ['10.0.0.1', '172.16.0.1', '172.31.255.1', '192.168.1.2']) {
        expect(isPrivateIPv4(ip(a)), isTrue, reason: a);
      }
      for (final a in ['8.8.8.8', '172.15.0.1', '172.32.0.1', '192.169.0.1', '127.0.0.1', '169.254.1.1', '100.64.0.1', '::1']) {
        expect(isPrivateIPv4(ip(a)), isFalse, reason: a);
      }
    });

    test('takes the Wi-Fi over VPNs, virtual switches and everything public', () {
      final picked = pickPairAddress([
        (name: 'vEthernet (WSL)', address: ip('172.20.0.1')),
        (name: 'Tailscale', address: ip('10.1.2.3')),
        (name: 'ProtonVPN', address: ip('10.2.0.2')),
        (name: 'tun0', address: ip('10.8.0.2')),
        (name: 'VirtualBox Host-Only Network', address: ip('192.168.56.1')),
        (name: 'Ethernet', address: ip('8.8.4.4')),
        (name: 'Wi-Fi', address: ip('192.168.1.20')),
      ]);
      expect(picked?.address, '192.168.1.20');
    });

    test('prefers Wi-Fi, then wired, then whatever private address is left', () {
      expect(pickPairAddress([(name: 'Ethernet 2', address: ip('10.0.0.5')), (name: 'wlan0', address: ip('10.0.0.6'))])?.address, '10.0.0.6');
      expect(pickPairAddress([(name: 'odd0', address: ip('192.168.1.5')), (name: 'eth0', address: ip('10.0.0.5'))])?.address, '10.0.0.5');
      expect(pickPairAddress([(name: 'odd0', address: ip('172.16.1.5')), (name: 'odd1', address: ip('192.168.1.5'))])?.address, '192.168.1.5');
    });

    test('finds nothing when only tunnels and public addresses are up', () {
      expect(pickPairAddress([]), isNull);
      expect(pickPairAddress([(name: 'wg0', address: ip('10.0.0.2')), (name: 'Wi-Fi', address: ip('8.8.8.8'))]), isNull);
    });
  });

  group('reading the form', () {
    String? fix(Map<String, String> f) => readPairForm(f).fix;

    test('server, username and password become an account', () {
      final r = readPairForm({'server': 'fixture.test:8080', 'user': ' $_fakeUser ', 'pass': ' $_fakePass '});
      expect(r.form!.guess.kind, GuessKind.account);
      expect(r.form!.server, 'fixture.test');
      expect(r.form!.username, _fakeUser);
      expect(r.form!.guess.password, ' $_fakePass ', reason: 'a password is kept exactly as typed');
    });

    test('a pasted account link splits as it does on the app', () {
      final r = readPairForm({'link': '$_server/get.php?username=$_fakeUser&password=$_fakePass&type=m3u_plus'});
      expect(r.form!.guess.kind, GuessKind.account);
      expect(r.form!.guess.host, _server);
    });

    test('a playlist keeps its guide, and an account ignores one', () {
      final list = readPairForm({'link': 'http://fixture.test/list.m3u', 'guide': 'http://fixture.test/guide.xml'});
      expect(list.form!.guess.kind, GuessKind.playlist);
      expect(list.form!.guide, 'http://fixture.test/guide.xml');
      expect(list.form!.username, isNull);
      expect(readPairForm({'server': _server, 'user': 'a', 'pass': 'b', 'guide': 'nonsense here'}).form!.guide, isNull);
    });

    test('what to fix is plain, and never repeats the form', () {
      expect(fix({}), contains('Paste a link'));
      expect(fix({'server': _server}), 'Enter your username and password.');
      expect(fix({'server': _server, 'user': 'a'}), 'Enter your username and password.');
      expect(fix({'link': 'hello there'}), contains('does not look like'));
      expect(fix({'link': 'http://fixture.test/list.m3u', 'guide': '$_server/xmltv.php?username=a&password=$_fakePass'}), contains('has a login in it'));
      expect(fix({'link': 'http://fixture.test/list.m3u', 'guide': 'not a link'}), contains('does not look right'));
      expect(fix({'link': 'http://fixture.test/list.m3u?password=$_fakePass'}), isNot(contains(_fakePass)));
    });

    test('a phone can\'t point the app at a file on this device', () {
      for (final path in [r'C:\Users\me\secret.m3u', '/etc/passwd', 'file:///etc/passwd', 'list.m3u']) {
        expect(readPairForm({'link': path}).form, isNull, reason: path);
      }
    });

    test('junk reads as a problem instead of an error', () {
      expect(readPairForm('a string').form, isNull);
      expect(readPairForm(null).form, isNull);
      expect(readPairForm({'link': 12}).form, isNull);
      expect(readPairForm({'link': 'http://a:%zz@fixture.test'}).fix, isNot(contains('%zz')));
    });

    test('the form prints nothing it holds', () {
      final f = readPairForm({'server': _server, 'user': _fakeUser, 'pass': _fakePass}).form!;
      expect('$f', isNot(contains(_fakePass)));
      expect('$f', isNot(contains(_fakeUser)));
    });
  });

  group('the local server', () {
    late _Phone phone;
    setUp(() async => phone = await _Phone.start());
    tearDown(() => phone.close());

    test('the address carries a 128 bit token, and a 256 bit key after the #', () {
      final parts = phone.s.url.split('#');
      expect(parts[0], startsWith('http://127.0.0.1:'));
      expect(phone.uri.pathSegments.single, hasLength(26));
      expect(parts[1], hasLength(52));
      expect(phone.s.typedAddress, phone.s.url.replaceFirst('http://', ''));
    });

    test('every session gets its own secrets', () async {
      final other = await _Phone.start();
      expect(other.s.url, isNot(phone.s.url));
      await other.close();
    });

    test('the right token gets the page, with nothing the browser may keep or share', () async {
      final q = await HttpClient().getUrl(phone.uri);
      final r = await q.close();
      expect(r.statusCode, 200);
      expect(await utf8.decodeStream(r), _page);
      expect(r.headers.value('cache-control'), 'no-store');
      expect(r.headers.value('referrer-policy'), 'no-referrer');
      expect(r.headers.value('content-security-policy'), contains("default-src 'none'"));
      expect(r.headers.value('content-security-policy'), contains("form-action 'none'"));
    });

    test('anything else gets an empty 404', () async {
      for (final path in ['/', '/favicon.ico', '/${'0' * 26}', '${phone.uri.path}/x', '${phone.uri.path}x']) {
        final r = await phone.get(to: phone.uri.replace(path: path));
        expect(r, (404, ''), reason: path);
      }
      final other = await (await HttpClient().putUrl(phone.uri)).close();
      expect(other.statusCode, 404);
      await other.drain<void>();
    });

    test('it knows when a phone has opened the page, and a wrong path does not count', () async {
      expect(phone.s.opened, isFalse);
      await phone.get(to: phone.uri.replace(path: '/favicon.ico'));
      expect(phone.s.opened, isFalse);
      await phone.get();
      expect(phone.s.opened, isTrue);
    });

    test('a wrong path on a GET costs nothing, so a browser\'s icon request is harmless', () async {
      for (var i = 0; i < pairMaxBadTries + 2; i++) {
        await phone.get(to: phone.uri.replace(path: '/favicon.ico'));
      }
      expect((await phone.get())?.$1, 200);
    });

    test('a good post is accepted, says so, and ends the session with the form', () async {
      final r = await phone.post(phone.good);
      expect(r?.$1, 200);
      expect(jsonDecode(r!.$2), {'ok': true});
      final end = await phone.s.done;
      expect(end.end, PairEnd.received);
      expect(end.form!.username, _fakeUser);
      expect(end.form!.guess.password, _fakePass);
    });

    test('the page\'s padded form is read the same', () async {
      final body = [...utf8.encode(jsonEncode({'server': _server, 'user': _fakeUser, 'pass': _fakePass})), ...List.filled(300, 32)];
      await phone.post(_seal(phone.key, _bytes(12), body));
      expect((await phone.s.done).form?.username, _fakeUser);
    });

    test('a replay finds the code gone', () async {
      final body = phone.good;
      expect((await phone.post(body))?.$1, 200);
      await phone.s.done;
      expect(await phone.post(body), isNull, reason: 'the server has closed');
      expect(await phone.get(), isNull);
    });

    test('two posts at once: one is accepted', () async {
      final body = phone.good;
      final both = await Future.wait([phone.post(body), phone.post(body)]);
      expect(both.where((r) => r?.$1 == 200), hasLength(1));
      expect((await phone.s.done).end, PairEnd.received);
    });

    test('a wrong token is refused even with a good MAC', () async {
      final r = await phone.post(phone.good, to: phone.uri.replace(path: '/${'0' * 26}'));
      expect(r, (404, ''));
      expect((await phone.get())?.$1, 200, reason: 'one bad try does not end it');
    });

    test('a bad MAC gets a 404 with no detail, and the session carries on', () async {
      final bad = Uint8List.fromList(phone.good)..[20] ^= 1;
      expect(await phone.post(bad), (404, ''));
      expect(await phone.post(_seal(_bytes(32), _bytes(12), utf8.encode('{}'))), (404, ''));
      expect(await phone.post(const [1, 2, 3]), (404, ''));
      expect((await phone.post(phone.good))?.$1, 200);
    });

    test('a form with something to fix says what, and the code still works', () async {
      final r = await phone.post(phone.form({'server': _server}));
      expect(r?.$1, 200);
      expect(jsonDecode(r!.$2), {'ok': false, 'fix': 'Enter your username and password.'});
      expect((await phone.post(phone.good))?.$1, 200);
      expect((await phone.s.done).end, PairEnd.received);
    });

    test('correct encryption of something unreadable is a bad try', () async {
      expect(await phone.post(_seal(phone.key, _bytes(12), [0xff, 0xfe])), (404, ''));
      expect(await phone.post(_seal(phone.key, _bytes(12), utf8.encode('not json'))), (404, ''));
    });

    test('too large is refused without being read', () async {
      // Sealed properly, so the size is the only thing wrong with it.
      final huge = phone.form({'server': _server, 'user': _fakeUser, 'pass': 'x' * pairMaxBody});
      expect(huge.length, greaterThan(pairMaxBody));
      final r = await phone.post(huge);
      expect(r == null || r.$1 == 404, isTrue);
      expect((await phone.post(phone.good))?.$1, 200, reason: 'it counts as one bad try and no more');
    });

    test('too large with no declared length is cut off as it arrives', () async {
      final q = await HttpClient().postUrl(phone.uri);
      q.headers.chunkedTransferEncoding = true;
      q.add(phone.form({'pass': 'x' * pairMaxBody}));
      final r = await q.close().then<int?>((r) => r.statusCode, onError: (Object _) => null);
      expect(r == null || r == 404, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((await phone.post(phone.good))?.$1, 200);
    });

    test('a form just under the limit is still read', () async {
      final r = await phone.post(phone.form({'server': _server, 'user': _fakeUser, 'pass': 'x' * (pairMaxBody - 200)}));
      expect(r?.$1, 200);
    });

    test('five bad tries end it, even for the real form after', () async {
      final bad = Uint8List.fromList(phone.good)..[20] ^= 1;
      for (var i = 0; i < pairMaxBadTries; i++) {
        expect(await phone.post(bad), anyOf(isNull, (404, '')));
      }
      expect((await phone.s.done).end, PairEnd.tooManyTries);
      expect(await phone.post(phone.good), isNull);
    });

    test('wrong tokens count toward those five', () async {
      for (var i = 0; i < pairMaxBadTries; i++) {
        await phone.post(const [1], to: phone.uri.replace(path: '/x'));
      }
      expect((await phone.s.done).end, PairEnd.tooManyTries);
    });

    test('closing ends it at once, and closing twice is fine', () async {
      await phone.s.close();
      await phone.s.close();
      expect((await phone.s.done).end, PairEnd.closed);
      expect(await phone.get(), isNull);
      expect(await phone.post(phone.good), isNull);
    });

    test('a closed session has no key left in it', () async {
      final url = phone.s.url;
      await phone.s.close();
      expect(phone.s.url, isNot(url));
    });

    test('a connection that hangs up partway leaves the server running', () async {
      final raw = await Socket.connect(phone.uri.host, phone.uri.port);
      raw.write('POST ${phone.uri.path} HTTP/1.1\r\nHost: x\r\nContent-Length: 500\r\n\r\nabc');
      await raw.flush();
      raw.destroy();
      final junk = await Socket.connect(phone.uri.host, phone.uri.port);
      junk.add([0x16, 0x03, 0x01, 0, 0, 0, 0]); // What a browser trying https sends.
      await junk.flush();
      junk.destroy();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((await phone.get())?.$1, 200);
    });

    test('nothing is printed, whatever arrives', () async {
      final printed = <String>[];
      await runZoned(
        () async {
          await phone.post(phone.form({'link': 'nonsense here'}));
          await phone.post(const [1, 2, 3]);
          await phone.post(phone.good);
          await phone.s.done;
        },
        zoneSpecification: ZoneSpecification(print: (_, _, _, line) => printed.add(line)),
      );
      expect(printed, isEmpty);
    });
  });

  test('expiry closes the session', () async {
    final phone = await _Phone.start(life: const Duration(milliseconds: 120));
    expect((await phone.get())?.$1, 200);
    final start = DateTime.now();
    expect(phone.s.expiresAt.isAfter(start.subtract(const Duration(milliseconds: 200))), isTrue);
    expect((await phone.s.done).end, PairEnd.expired);
    expect(await phone.get(), isNull);
    expect(await phone.post(phone.good), isNull);
    await phone.close();
  });

  test('loopback clients are turned away unless a test asks otherwise', () async {
    final s = await PairServer.start(InternetAddress.loopbackIPv4, page: _page);
    final phone = _Phone(s);
    expect(await phone.get(), (404, ''));
    expect(await phone.post(phone.good), (404, ''));
    await phone.close();
  });

  test('the sign-in page sends a Vesper username and password, read as an account and not a source', () {
    final page = pairPage(bg: '#000000', card: '#111111', field: '#222222', text: '#ffffff', dim: '#999999', bad: '#ff0000', account: true);
    expect(page, contains('Sign in to Vesper'));
    expect(page, contains("kind:'account'"));
    expect(page, isNot(contains('Server address')));
    expect(RegExp(r'https?:').hasMatch(page), isFalse);
    expect(RegExp(r'<input[^>]*\bname=').hasMatch(page), isFalse);
    final r = readPairForm({'kind': 'account', 'name': ' stefa ', 'pass': 'secret1'});
    expect(r.form!.account, (name: 'stefa', password: 'secret1'));
    expect(readPairForm({'kind': 'account', 'name': 'stefa', 'pass': ''}).fix, 'Enter your username and password.');
    expect(readPairForm({'kind': 'account', 'name': 'a b', 'pass': 'x'}).form, isNull);
    expect(readPairForm({'server': _server, 'user': 'a', 'pass': 'b'}).form!.account, isNull);
  });

  test('the real page holds no outside address and no named input', () {
    final page = pairPage(bg: '#000000', card: '#111111', field: '#222222', text: '#ffffff', dim: '#999999', bad: '#ff0000');
    expect(RegExp(r'https?:').hasMatch(page), isFalse);
    expect(RegExp(r'<(link|script|img|iframe)[^>]+(src|href)="(?!data:)').hasMatch(page), isFalse);
    expect(RegExp(r'<input[^>]*\bname=').hasMatch(page), isFalse);
    expect(page, isNot(contains('Math.random')));
    expect(page, contains('crypto.getRandomValues'));
    expect(page, isNot(contains('crypto.subtle')));
    expect(page, isNot(contains('console.')));
  });

  test('the core file stays free of widgets and of anything that logs', () {
    final source = File('lib/core/pair.dart').readAsStringSync();
    expect(source, isNot(contains('package:flutter/')));
    expect(RegExp(r'\bprint\(|debugPrint|stderr|stdout|developer\.log').hasMatch(source), isFalse);
  });

  group('the screen', () {
    Future<Store> open(WidgetTester t, Directory d) async => (await t.runAsync(() async => Store(p.join(d.path, 's.db'), d.path, p.join(d.path, 'rec'))))!;

    Future<void> shut(WidgetTester t, Store s) async {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        s.dispose();
      });
    }

    // Started outside the test's fake clock, so the server runs on real time.
    Future<_Phone> phoneFor(WidgetTester t) async => (await t.runAsync(_Phone.start))!;

    Widget host(Store s, Widget child) => StoreScope(store: s, child: MaterialApp(theme: buildTheme(Color(accents[defaultAccent]!)), home: child));

    Widget opener(Widget screen) => Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => screen)), child: const Text('open'))));

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 3; i++) {
        await t.pump();
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump();
      }
    }

    testWidgets('shows the code, then what arrived and never the password, and Cancel closes it', (t) async {
      t.view.physicalSize = const Size(1280, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      final phone = await phoneFor(t);
      await t.pumpWidget(host(s, opener(PairScreen(onAdded: (_) {}, open: (_) async => phone.s))));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await settle(t);
      expect(find.bySemanticsLabel('QR code to scan with your phone'), findsOneWidget);
      expect(find.text(phone.s.typedAddress), findsOneWidget);
      expect(find.textContaining('same Wi-Fi'), findsOneWidget);
      expect(find.textContaining('closes in'), findsNothing);
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<Action0>()?.label, 'Cancel');

      await t.runAsync(() => phone.post(phone.good));
      await settle(t);
      expect(find.text('Received from your phone'), findsOneWidget);
      expect(find.text('fixture.test'), findsOneWidget);
      expect(find.text(_fakeUser), findsOneWidget);
      expect(find.textContaining(_fakePass), findsNothing);
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<Action0>()?.label, 'Cancel');
      expect(s.sourceList(), isEmpty, reason: 'nothing is saved before Add');

      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.text('Received from your phone'), findsNothing);
      await t.runAsync(phone.close);
      await shut(t, s);
    });

    testWidgets('the account code signs in with what the phone sends, and a wrong password says so', (t) async {
      t.view.physicalSize = const Size(1280, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      FlutterSecureStorage.setMockInitialValues({});
      forgetAccountSession();
      final sent = <String>[];
      accountHttp = MockClient((r) async {
        final body = jsonDecode(r.body) as Map;
        sent.add('${body['email']}');
        if (body['password'] != 'secret1') return http.Response(jsonEncode({'error_description': 'Invalid login credentials'}), 400);
        return http.Response(jsonEncode({'access_token': 'tok', 'refresh_token': 'ref', 'expires_in': 3600, 'user': {'id': 'u1', 'email': 'stefa@users.vesper.invalid'}}), 200);
      });
      addTearDown(() => accountHttp = null);
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      s.setSyncServer('https://x.supabase.co', 'k' * 40);
      var signedIn = 0;
      var phone = await phoneFor(t);
      await t.pumpWidget(host(s, opener(PairScreen(onAdded: (_) {}, account: true, onSignedIn: () => signedIn++, open: (_) async => phone.s))));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await settle(t);
      expect(find.text('Sign in with your phone'), findsOneWidget);

      await t.runAsync(() => phone.post(phone.form({'kind': 'account', 'name': 'stefa', 'pass': 'wrong'})));
      for (var i = 0; i < 4; i++) {
        await settle(t);
      }
      expect(find.text('That username and password do not match an account.'), findsOneWidget);
      expect(signedIn, 0);
      await t.runAsync(phone.close);

      phone = await phoneFor(t);
      await t.tap(find.text('Show a new code'));
      await settle(t);
      await t.runAsync(() => phone.post(phone.form({'kind': 'account', 'name': 'Stefa', 'pass': 'secret1'})));
      for (var i = 0; i < 4; i++) {
        await settle(t);
      }
      await t.pumpAndSettle();
      expect(signedIn, 1);
      expect(find.text('Sign in with your phone'), findsNothing, reason: 'the screen closes once signed in');
      expect(sent, ['stefa@users.vesper.invalid', 'stefa@users.vesper.invalid']);
      expect(s.sourceList(), isEmpty, reason: 'an account form is never a source');
      await t.runAsync(phone.close);
      await shut(t, s);
    });

    testWidgets('the code is drawn square by square, sharp, inside its quiet zone', (t) async {
      t.view.physicalSize = const Size(1280, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      final phone = await phoneFor(t);
      await t.pumpWidget(host(s, PairScreen(onAdded: (_) {}, open: (_) async => phone.s)));
      await settle(t);
      final plate = find.ancestor(of: find.byWidgetPredicate((w) => w is CustomPaint && '${w.painter.runtimeType}' == '_QrPainter'), matching: find.byType(RepaintBoundary)).first;
      final box = t.renderObject<RenderRepaintBoundary>(plate);
      final side = box.size.width.toInt();
      expect(side, greaterThan(500), reason: 'large enough to read across a room');
      final rgba = (await t.runAsync(() async {
        final image = await box.toImage();
        final bytes = await image.toByteData();
        image.dispose();
        return bytes;
      }))!;
      bool dark(int x, int y) => rgba.getUint8((y * side + x) * 4) < 128;
      final code = QrImage(QrCode(payload: QrPayload.fromTypedData(Uint8List.fromList(utf8.encode(phone.s.url)))));
      final n = code.moduleCount;
      final cell = side ~/ (n + 8);
      expect(cell, greaterThanOrEqualTo(8));
      final origin = ((side - cell * n) / 2).round();
      expect(origin, greaterThanOrEqualTo(cell * 4), reason: 'four squares of quiet zone');
      for (var row = 0; row < n; row++) {
        for (var col = 0; col < n; col++) {
          final x = origin + col * cell, y = origin + row * cell;
          // Both ends of each square, so a soft edge or a shifted grid shows up.
          for (final (px, py) in [(x, y), (x + cell - 1, y + cell - 1)]) {
            expect(dark(px, py), code.isDark(row, col), reason: 'square $row, $col');
          }
        }
      }
      for (var i = cell; i < side - cell; i++) {
        expect(dark(i, origin - 1) || dark(origin - 1, i), isFalse, reason: 'quiet zone at $i');
      }
      await t.runAsync(phone.close);
      await shut(t, s);
    });

    testWidgets('fits a small window, a narrow one and a TV', (t) async {
      addTearDown(t.view.reset);
      t.view.devicePixelRatio = 1;
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      for (final size in const [Size(1000, 600), Size(400, 800), Size(1920, 1080)]) {
        t.view.physicalSize = size;
        final phone = await phoneFor(t);
        await t.pumpWidget(host(s, PairScreen(onAdded: (_) {}, open: (_) async => phone.s)));
        await settle(t);
        expect(find.bySemanticsLabel('QR code to scan with your phone'), findsOneWidget, reason: '$size');
        expect(t.takeException(), isNull, reason: '$size');
        await t.pumpWidget(const SizedBox());
        await t.runAsync(phone.close);
      }
      await shut(t, s);
    });

    testWidgets('on Windows it says to allow Vesper on both kinds of network', (t) async {
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      final phone = await phoneFor(t);
      await t.pumpWidget(host(s, PairScreen(onAdded: (_) {}, open: (_) async => phone.s)));
      await settle(t);
      expect(find.textContaining('tick both boxes and press Allow'), Platform.isWindows ? findsOneWidget : findsNothing);
      expect(find.textContaining('private networks'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(phone.close);
      await shut(t, s);
    });

    testWidgets('when no phone opens the page for $pairHintAfter seconds, it says what usually stands in the way, and fits a TV', (t) async {
      addTearDown(t.view.reset);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1200, 675);
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      final phone = await phoneFor(t);
      await t.pumpWidget(host(s, PairScreen(onAdded: (_) {}, open: (_) async => phone.s)));
      await settle(t);
      await t.pump(const Duration(seconds: pairHintAfter - 2));
      expect(find.text('Phone can\'t open the page?'), findsNothing);
      await t.pump(const Duration(seconds: 3));
      expect(find.text('Phone can\'t open the page?'), findsOneWidget);
      expect(find.textContaining('not mobile data or a guest network'), findsOneWidget);
      expect(find.textContaining('Allow an app through firewall'), Platform.isWindows ? findsOneWidget : findsNothing);
      expect(t.takeException(), isNull);

      // Once the phone has it, the help goes away.
      expect((await t.runAsync(phone.get))?.$1, 200);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Phone can\'t open the page?'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(phone.close);
      await shut(t, s);
    });

    testWidgets('a phone that opens the page in time never sees the help', (t) async {
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      final phone = await phoneFor(t);
      await t.pumpWidget(host(s, PairScreen(onAdded: (_) {}, open: (_) async => phone.s)));
      await settle(t);
      expect((await t.runAsync(phone.get))?.$1, 200);
      await t.pump(const Duration(seconds: pairHintAfter + 5));
      expect(find.text('Phone can\'t open the page?'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(phone.close);
      await shut(t, s);
    });

    testWidgets('the countdown appears only near the end', (t) async {
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      final phone = (await t.runAsync(() => _Phone.start(life: const Duration(seconds: 30))))!;
      await t.pumpWidget(host(s, PairScreen(onAdded: (_) {}, open: (_) async => phone.s)));
      await settle(t);
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('closes in'), findsOneWidget);
      await t.runAsync(phone.close);
      await shut(t, s);
    });

    testWidgets('leaving while the code is up closes the server', (t) async {
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      final phone = await phoneFor(t);
      await t.pumpWidget(host(s, PairScreen(onAdded: (_) {}, open: (_) async => phone.s)));
      await settle(t);
      expect((await t.runAsync(phone.get))?.$1, 200);
      await t.pumpWidget(const SizedBox());
      await settle(t);
      expect((await t.runAsync(() => phone.s.done))?.end, PairEnd.closed);
      expect(await t.runAsync(phone.get), isNull);
      await t.runAsync(phone.close);
      await shut(t, s);
    });

    testWidgets('an expired code says so and offers another', (t) async {
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      final phone = (await t.runAsync(() => _Phone.start(life: const Duration(milliseconds: 150))))!;
      await t.pumpWidget(host(s, PairScreen(onAdded: (_) {}, open: (_) async => phone.s)));
      await settle(t);
      await t.runAsync(() => phone.s.done);
      await settle(t);
      expect(find.text('This code has expired.'), findsOneWidget);
      expect(find.text('Show a new code'), findsOneWidget);
      await t.runAsync(phone.close);
      await shut(t, s);
    });

    testWidgets('no network says so, and can try again', (t) async {
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      await t.pumpWidget(host(s, PairScreen(onAdded: (_) {}, open: (_) async => null)));
      await settle(t);
      expect(find.textContaining('can\'t find a network'), findsOneWidget);
      expect(find.text('Show a new code'), findsOneWidget);
      await shut(t, s);
    });

    testWidgets('a failed check explains itself, saves nothing, and offers a new code', (t) async {
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      final phone = await phoneFor(t);
      final client = MockClient((_) async => http.Response('', 401));
      await t.pumpWidget(host(s, PairScreen(onAdded: (_) {}, open: (_) async => phone.s, client: client)));
      await settle(t);
      await t.runAsync(() => phone.post(phone.form({'link': 'http://fixture.test/list.m3u'})));
      await settle(t);
      expect(find.text('Username'), findsNothing);
      await t.tap(find.text('Add'));
      await settle(t);
      expect(find.textContaining('refused this link'), findsOneWidget);
      expect(find.text('Show a new code'), findsOneWidget);
      expect(s.sourceList(), isEmpty);
      await t.runAsync(phone.close);
      await shut(t, s);
    });

    testWidgets('Add takes the same road as the form', (t) async {
      final d = Directory.systemTemp.createTempSync('vps');
      final s = await open(t, d);
      // A local playlist, so the import stays on this machine.
      final list = (await t.runAsync(() => HttpServer.bind(InternetAddress.loopbackIPv4, 0)))!;
      list.listen((r) {
        r.response.write('#EXTM3U\n#EXTINF:-1,One\nhttp://fixture.test/1.ts\n');
        r.response.close();
      });
      final phone = await phoneFor(t);
      final client = MockClient((_) async => http.Response('#EXTM3U\n', 200));
      var finished = false;
      Future<String?>? import;
      await t.pumpWidget(
        host(
          s,
          opener(
            PairScreen(
              open: (_) async => phone.s,
              client: client,
              onAdded: (x) {
                import = x;
                x.whenComplete(() => finished = true);
              },
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await settle(t);
      final link = 'http://127.0.0.1:${list.port}/list.m3u';
      await t.runAsync(() => phone.post(phone.form({'link': link})));
      await settle(t);
      await t.tap(find.text('Add'));
      await settle(t);
      expect(import, isNotNull);
      await t.pumpAndSettle();
      expect(find.text('Received from your phone'), findsNothing);
      for (var i = 0; i < 100 && !finished; i++) {
        await settle(t);
      }
      expect(finished, isTrue);
      expect(s.sourceList().single['url'], link);
      await t.runAsync(() async {
        await list.close(force: true);
        await phone.close();
      });
      await shut(t, s);
    });
  });
}

const _nodeVector = '0123456789ab0123456789abb28db3873e783cb155615a9a0227db4e6a391b15cb3d05697f96b4d2adee9831eb3bd76f597d5f11c3c02597abe10576f716dfdbd60f55ff86f124469e75ec15';
