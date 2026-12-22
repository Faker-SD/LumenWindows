import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'data/settings_data.dart';
import 'log.dart';
import 'sync/vesper_account.dart' show usernameProblem;

export 'pair_page.dart';

/// Adding an account from a phone, with nothing but this device on the way.
///
/// The app shows a QR code holding `http://<ip>:<port>/<token>#<key>`. The
/// phone opens the page, and the part after # never leaves the phone, so the
/// key stays off the network even though the page is plain http. The page
/// encrypts the form with that key and posts it here. The person then confirms
/// on the app, and it takes the same route as the typed form.
///
/// Rule 3 holds here: nothing in this file logs, and no error quotes a request.
/// Dart strings can't be wiped, so secrets are only dropped as soon as possible.

const pairLife = Duration(minutes: 10);
const pairMaxBody = 16 * 1024;
const pairMaxBadTries = 5;
const _readLimit = Duration(seconds: 10);
const _nonceSize = 12;
const _tagSize = 32;

// No i, l, o or u, because the address may have to be typed by hand.
const _letters = '0123456789abcdefghjkmnpqrstvwxyz';

/// Lowercase base 32. 128 bits come to 26 letters and 256 bits to 52.
String pairText(List<int> bytes) {
  final out = StringBuffer();
  var value = 0;
  var bits = 0;
  for (final b in bytes) {
    value = value << 8 | b;
    bits += 8;
    while (bits >= 5) {
      bits -= 5;
      out.write(_letters[value >> bits & 31]);
    }
    value &= (1 << bits) - 1;
  }
  if (bits > 0) out.write(_letters[value << (5 - bits) & 31]);
  return out.toString();
}

int _turn(int v, int n) => v << n | v >> (32 - n);

void _quarter(Uint32List x, int a, int b, int c, int d) {
  x[a] += x[b];
  x[d] = _turn(x[d] ^ x[a], 16);
  x[c] += x[d];
  x[b] = _turn(x[b] ^ x[c], 12);
  x[a] += x[b];
  x[d] = _turn(x[d] ^ x[a], 8);
  x[c] += x[d];
  x[b] = _turn(x[b] ^ x[c], 7);
}

/// One 64 byte block, as in RFC 8439.
Uint8List chacha20Block(Uint8List key, int counter, Uint8List nonce) {
  final k = ByteData.sublistView(key);
  final n = ByteData.sublistView(nonce);
  final start = Uint32List(16)
    ..[0] = 0x61707865
    ..[1] = 0x3320646e
    ..[2] = 0x79622d32
    ..[3] = 0x6b206574
    ..[12] = counter;
  for (var i = 0; i < 8; i++) {
    start[4 + i] = k.getUint32(i * 4, Endian.little);
  }
  for (var i = 0; i < 3; i++) {
    start[13 + i] = n.getUint32(i * 4, Endian.little);
  }
  final x = Uint32List.fromList(start);
  for (var i = 0; i < 10; i++) {
    _quarter(x, 0, 4, 8, 12);
    _quarter(x, 1, 5, 9, 13);
    _quarter(x, 2, 6, 10, 14);
    _quarter(x, 3, 7, 11, 15);
    _quarter(x, 0, 5, 10, 15);
    _quarter(x, 1, 6, 11, 12);
    _quarter(x, 2, 7, 8, 13);
    _quarter(x, 3, 4, 9, 14);
  }
  final out = ByteData(64);
  for (var i = 0; i < 16; i++) {
    out.setUint32(i * 4, x[i] + start[i] & 0xffffffff, Endian.little);
  }
  return out.buffer.asUint8List();
}

/// Encrypting and decrypting are the same operation.
Uint8List chacha20(Uint8List key, Uint8List nonce, List<int> data, {int counter = 1}) {
  final out = Uint8List(data.length);
  for (var at = 0, block = counter; at < data.length; at += 64, block++) {
    final pad = chacha20Block(key, block, nonce);
    for (var i = 0; i < 64 && at + i < data.length; i++) {
      out[at + i] = data[at + i] ^ pad[i];
    }
  }
  return out;
}

Uint8List _derive(List<int> key, String label) => Uint8List.fromList(Hmac(sha256, key).convert(utf8.encode(label)).bytes);

/// The key in the QR code is never used directly, so encryption and the MAC
/// don't share one.
({Uint8List encrypt, Uint8List sign}) pairSubkeys(List<int> key) => (encrypt: _derive(key, 'vesper pair enc'), sign: _derive(key, 'vesper pair mac'));

/// Takes the same time however many bytes match.
bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// Reads nonce + ciphertext + tag. Null unless the tag is right, and the
/// ciphertext is not touched before that.
Uint8List? openPairMessage(List<int> key, Uint8List message) {
  if (message.length < _nonceSize + _tagSize) return null;
  final keys = pairSubkeys(key);
  final end = message.length - _tagSize;
  final tag = Hmac(sha256, keys.sign).convert(Uint8List.sublistView(message, 0, end)).bytes;
  if (!_same(tag, Uint8List.sublistView(message, end))) return null;
  return chacha20(keys.encrypt, Uint8List.sublistView(message, 0, _nonceSize), Uint8List.sublistView(message, _nonceSize, end));
}

/// 10.x, 172.16-31.x and 192.168.x: the only ranges a home network uses.
bool isPrivateIPv4(InternetAddress a) {
  if (a.type != InternetAddressType.IPv4) return false;
  final b = a.rawAddress;
  return b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 192 && b[1] == 168);
}

// Tunnels and virtual machine switches: a phone on the Wi-Fi can't reach these.
final _notTheLan = RegExp(
  r'vpn|wireguard|tailscale|zerotier|hamachi|nordlynx|proton|mullvad|surfshark|cisco|fortinet|globalprotect|virtual|vmware|vmnet|vbox|hyper-v|vethernet|wsl|docker|bluetooth|loopback|\b(tun|tap|wg|utun|ppp|ipsec|veth|br)[-_]?\d*\b',
  caseSensitive: false,
);
final _wifi = RegExp(r'wi-?fi|wlan|wlp|wireless', caseSensitive: false);
final _wired = RegExp(r'ethernet|^eth|^en[po\d]|\blan\b', caseSensitive: false);

/// The address a phone on the same network is most likely to reach, if any.
InternetAddress? pickPairAddress(Iterable<({String name, InternetAddress address})> found) {
  int rank(({String name, InternetAddress address}) c) {
    final kind = _wifi.hasMatch(c.name) ? 0 : (_wired.hasMatch(c.name) ? 1 : 2);
    final b = c.address.rawAddress;
    return kind * 10 + (b[0] == 192 ? 0 : (b[0] == 10 ? 1 : 2));
  }

  final fit = found.where((c) => isPrivateIPv4(c.address) && !_notTheLan.hasMatch(c.name)).toList()..sort((a, b) => rank(a) - rank(b));
  return fit.isEmpty ? null : fit.first.address;
}

/// Null when this device has no usable network.
Future<InternetAddress?> findPairAddress() async {
  try {
    final all = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false, includeLinkLocal: false);
    return pickPairAddress([
      for (final i in all)
        for (final a in i.addresses) (name: i.name, address: a),
    ]);
  } on SocketException {
    return null;
  }
}

/// What arrived from the phone, ready for `checkGuess` and `addChecked`.
class PairForm {
  const PairForm._(this.guess, this.guide) : account = null;
  const PairForm._account(String name, String password) : guess = const SourceGuess(GuessKind.empty), guide = null, account = (name: name, password: password);
  final SourceGuess guess;
  final String? guide;

  /// A Vesper account's username and password, from the sign-in page (the
  /// owner's ask, 2026-11-24), instead of a source.
  final ({String name, String password})? account;
  String get server => guess.hostName;
  String? get username => guess.username;

  // Never prints what it holds, whatever ends up formatting it.
  @override
  String toString() => 'PairForm';
}

String _field(Map<dynamic, dynamic> data, String name) {
  final v = data[name];
  return v is String ? v : '';
}

const _fileFromPhone = 'Lumen needs a link that starts with http or https.';

// A bad percent sign in a login throws, and that error would quote the text.
SourceGuess _guess(String text) {
  try {
    return guessSource(text);
  } catch (_) {
    return const SourceGuess(GuessKind.unknown, problem: 'That does not look like a link or a server address.');
  }
}

/// Applies the rules of `AddSourceForm` to what the phone sent. A file path
/// is refused: the phone has no business pointing at this device's files. The
/// words in `fix` are fixed text and never quote the form.
({PairForm? form, String? fix}) readPairForm(Object? data) {
  if (data is! Map) return (form: null, fix: 'Lumen could not read that. Try again.');
  if (_field(data, 'kind') == 'account') {
    final name = _field(data, 'name').trim(), pass = _field(data, 'pass');
    if (name.isEmpty || pass.isEmpty) return (form: null, fix: 'Enter your username and password.');
    if (usernameProblem(name) != null) return (form: null, fix: 'A username is 3 to 30 letters or digits, and may have . _ or -.');
    return (form: PairForm._account(name, pass), fix: null);
  }
  final link = _field(data, 'link').trim();
  var g = _guess(link.isNotEmpty ? link : _field(data, 'server'));
  switch (g.kind) {
    case GuessKind.empty:
      return (form: null, fix: 'Paste a link, or enter your server, username and password.');
    case GuessKind.unknown || GuessKind.portal || GuessKind.tuner:
      return (form: null, fix: g.problem ?? 'That does not look like a link or a server address.');
    case GuessKind.file:
      return (form: null, fix: _fileFromPhone);
    case GuessKind.server:
      final user = _field(data, 'user');
      final pass = _field(data, 'pass');
      if (user.trim().isEmpty || pass.isEmpty) return (form: null, fix: 'Enter your username and password.');
      g = g.withLogin(user, pass);
    case GuessKind.account || GuessKind.playlist:
      break;
  }
  final guideText = g.kind == GuessKind.playlist ? _field(data, 'guide').trim() : '';
  if (guideText.isEmpty) return (form: PairForm._(g, null), fix: null);
  final guide = _guess(guideText);
  return switch (guide.kind) {
    GuessKind.account => (form: null, fix: 'That guide link has a login in it. Leave it out: an account brings its own guide.'),
    GuessKind.playlist || GuessKind.server => (form: PairForm._(g, guide.url ?? guide.host), fix: null),
    _ => (form: null, fix: 'That guide link does not look right.'),
  };
}

enum PairEnd { received, expired, tooManyTries, closed }

class PairResult {
  const PairResult(this.end, [this.form]);
  final PairEnd end;
  final PairForm? form;
}

/// Lives only while the pairing screen is open. It ends on the first accepted
/// form, after [pairLife], after [pairMaxBadTries] bad posts, or on [close].
class PairServer {
  PairServer._(this._http, this._token, this._key, this._page, this._allowLoopback, Duration life) : _where = '${_http.address.address}:${_http.port}', expiresAt = DateTime.now().add(life) {
    _timer = Timer(life, () => _finish(PairEnd.expired));
  }

  final HttpServer _http;
  final String _where;
  final String _token;
  final Uint8List _key;
  final List<int> _page;
  final bool _allowLoopback;
  final DateTime expiresAt;
  late final Timer _timer;
  final _done = Completer<PairResult>();
  int _badTries = 0;
  bool _taken = false;
  bool _over = false;

  /// Whether a phone has loaded the page yet. While it hasn't, the screen can
  /// say what usually stands in the way.
  bool get opened => _opened;
  bool _opened = false;
  bool _heard = false;

  /// [allowLoopback] exists for tests. A real session never turns it on.
  static Future<PairServer> start(InternetAddress address, {required String page, Duration life = pairLife, bool allowLoopback = false}) async {
    final random = Random.secure();
    Uint8List secret(int n) => Uint8List.fromList(List.generate(n, (_) => random.nextInt(256)));
    final http = await HttpServer.bind(address, 0);
    http.idleTimeout = const Duration(seconds: 20);
    http.defaultResponseHeaders.clear();
    final s = PairServer._(http, pairText(secret(16)), secret(32), utf8.encode(page), allowLoopback, life);
    // A browser trying https first sends bytes that aren't http. Dropping them is right.
    http.listen(s._handle, onError: (Object _) {});
    // the network it waits on, by kind only, never the address (the owner's phone couldn't reach the PC, 2026-12-22)
    vlog.info('pair', 'Waiting for the phone on a ${address.rawAddress.first == 192 ? '192.168' : address.rawAddress.first == 10 ? '10.x' : 'other'} network');
    return s;
  }

  /// Finishes once, with what ended the session.
  Future<PairResult> get done => _done.future;

  String get _path => '$_where/$_token#${pairText(_key)}';

  /// What the QR code holds.
  String get url => 'http://$_path';

  /// The same address for typing. A browser adds the http itself.
  String get typedAddress => _path;

  Future<void> close() => _finish(PairEnd.closed);

  Future<void> _finish(PairEnd end, [PairForm? form]) async {
    if (_over) return;
    _over = true;
    _timer.cancel();
    _key.fillRange(0, _key.length, 0);
    try {
      await _http.close(force: true);
    } on Exception {
      // It was going away anyway.
    }
    _done.complete(PairResult(end, form));
  }

  bool _allowed(InternetAddress? from) => from != null && (isPrivateIPv4(from) || (_allowLoopback && from.isLoopback));

  Future<void> _handle(HttpRequest r) async {
    final res = r.response..persistentConnection = false;
    try {
      if (!_heard) {
        _heard = true;
        vlog.info('pair', 'A device reached the sign-in page${_allowed(r.connectionInfo?.remoteAddress) ? ' from the home network' : ', but not from the home network'}');
      }
      if (_over || !_allowed(r.connectionInfo?.remoteAddress)) return await _nothing(res);
      final right = _same(utf8.encode(r.uri.path), utf8.encode('/$_token'));
      if (r.method == 'POST') return await _post(r, right);
      if (r.method == 'GET' && right && !_taken) {
        _opened = true;
        return await _send(res, _page, 'text/html; charset=utf-8');
      }
      await _nothing(res);
    } catch (_) {
      // Usually the other side went away. Whatever it was, it stays unquoted,
      // because an error from here would reach the app's error output.
      await res.close().then((_) {}, onError: (Object _) {});
    }
  }

  Future<void> _post(HttpRequest r, bool right) async {
    final res = r.response;
    final body = right && !_taken ? await _readBody(r) : null;
    // The session may have ended while the body arrived.
    if (_over || _taken) return _nothing(res);
    final plain = body == null ? null : openPairMessage(_key, body);
    if (plain == null) return _strike(res);
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(plain));
    } on FormatException {
      return _strike(res);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
    final read = readPairForm(data);
    final form = read.form;
    // Fixing a typo is not a bad try, and the code stays good for the next send.
    if (form == null) return _reply(res, {'ok': false, 'fix': read.fix});
    _taken = true;
    try {
      await _reply(res, {'ok': true});
    } finally {
      // The form is here even if the phone left before hearing so.
      await _finish(PairEnd.received, form);
    }
  }

  /// A wrong path on a GET is not counted: browsers ask for icons on their own.
  Future<void> _strike(HttpResponse res) async {
    _badTries++;
    try {
      await _nothing(res);
    } finally {
      if (_badTries >= pairMaxBadTries) await _finish(PairEnd.tooManyTries);
    }
  }

  Future<Uint8List?> _readBody(HttpRequest r) async {
    if (r.contentLength > pairMaxBody) return null;
    final out = BytesBuilder(copy: false);
    try {
      await for (final part in r.timeout(_readLimit)) {
        out.add(part);
        if (out.length > pairMaxBody) return null;
      }
    } on Exception {
      return null;
    }
    return out.takeBytes();
  }

  Future<void> _nothing(HttpResponse res) async {
    res.statusCode = HttpStatus.notFound;
    res.headers.contentLength = 0;
    await res.close();
  }

  Future<void> _reply(HttpResponse res, Map<String, Object?> answer) => _send(res, utf8.encode(jsonEncode(answer)), 'application/json');

  Future<void> _send(HttpResponse res, List<int> body, String type) async {
    res.headers
      ..set(HttpHeaders.contentTypeHeader, type)
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set('referrer-policy', 'no-referrer')
      ..set('x-content-type-options', 'nosniff')
      ..set('x-frame-options', 'DENY')
      // Nothing outside this page can load, and without the script nothing can be sent.
      ..set('content-security-policy', "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; img-src data:; form-action 'none'; base-uri 'none'; frame-ancestors 'none'");
    res.headers.contentLength = body.length;
    res.add(body);
    await res.close();
  }
}
