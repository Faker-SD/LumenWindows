import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Live TV through a proxy: only Live TV, so Movies & Shows and its add-ons
/// keep the person's own connection (the owner's ask, 2026-11-10, for a VPN
/// that blocks some add-ons).
///
/// The VPN's proxy is reached through a small bridge on this computer: an
/// ordinary HTTP proxy at 127.0.0.1, which Dart's clients and the player both
/// speak, and which passes each connection on through the VPN's SOCKS5, HTTP
/// or HTTPS proxy. Addresses on this computer or the home network go direct,
/// so the clip relay and a tuner keep working.

enum ProxyKind {
  socks5('SOCKS5'),
  http('HTTP'),
  https('HTTPS');

  const ProxyKind(this.label);
  final String label;
}

class ProxySettings {
  const ProxySettings({required this.kind, required this.host, required this.port, this.user = '', this.password = ''});
  final ProxyKind kind;
  final String host;
  final int port;
  final String user;
  final String password;

  bool get valid => host.trim().isNotEmpty && port > 0 && port < 65536;
}

/// A failure in plain words, never holding the password.
class ProxyFailure implements Exception {
  const ProxyFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

const _wait = Duration(seconds: 15);

bool _local(String host) {
  final h = host.toLowerCase();
  if (h == 'localhost' || h.endsWith('.local')) return true;
  final ip = InternetAddress.tryParse(h);
  if (ip == null) return false;
  if (ip.isLoopback || ip.isLinkLocal) return true;
  final b = ip.rawAddress;
  return ip.type == InternetAddressType.IPv4 && (b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] < 32) || (b[0] == 192 && b[1] == 168));
}

// A socket read in pieces while its handshake runs, then passed on whole,
// with the pauses of whoever reads it reaching the socket.
class _Reader {
  _Reader(this.socket) {
    _sub = socket.listen(
      (d) {
        if (_out != null) return _out!.add(d);
        _buf.add(d);
        _poke();
      },
      onError: (Object e) {
        _error = e;
        _out?.addError(e);
        _poke();
      },
      onDone: () {
        _done = true;
        _out?.close();
        _poke();
      },
    );
  }

  final Socket socket;
  late final StreamSubscription<Uint8List> _sub;
  final _buf = BytesBuilder(copy: false);
  StreamController<Uint8List>? _out;
  Completer<void>? _more;
  Object? _error;
  bool _done = false;

  void _poke() {
    final c = _more;
    _more = null;
    c?.complete();
  }

  Future<void> _next() {
    if (_error != null) throw const ProxyFailure('The connection to the proxy broke off.');
    if (_done) throw const ProxyFailure('The proxy closed the connection.');
    return (_more ??= Completer<void>()).future.timeout(_wait);
  }

  Future<Uint8List> take(int n) async {
    while (_buf.length < n) {
      await _next();
    }
    final all = _buf.takeBytes();
    if (all.length > n) _buf.add(all.sublist(n));
    return Uint8List.sublistView(all, 0, n);
  }

  /// Everything up to and including the blank line that ends an HTTP head.
  Future<Uint8List> head() async {
    while (true) {
      final all = _buf.toBytes();
      for (var i = 3; i < all.length; i++) {
        if (all[i - 3] == 13 && all[i - 2] == 10 && all[i - 1] == 13 && all[i] == 10) {
          _buf.clear();
          if (all.length > i + 1) _buf.add(all.sublist(i + 1));
          return Uint8List.sublistView(all, 0, i + 1);
        }
      }
      if (all.length > 65536) throw const ProxyFailure('A reply head was too long.');
      await _next();
    }
  }

  /// What is left, then everything after, as a stream that pauses the socket.
  Stream<Uint8List> rest() {
    final out = _out = StreamController<Uint8List>(onPause: _sub.pause, onResume: _sub.resume, onCancel: _sub.cancel);
    final left = _buf.takeBytes();
    if (left.isNotEmpty) out.add(left);
    if (_done) out.close();
    return out.stream;
  }
}

/// A connection to [host]:[port] through [s], ready to carry bytes.
Future<(Socket, _Reader)> _through(ProxySettings s, String host, int port) async {
  Socket sock;
  try {
    sock = s.kind == ProxyKind.https ? await SecureSocket.connect(s.host.trim(), s.port, timeout: _wait) : await Socket.connect(s.host.trim(), s.port, timeout: _wait);
  } on Object catch (e) {
    throw ProxyFailure(e is HandshakeException ? 'The proxy answered, but its secure connection failed.' : 'Could not reach the proxy at ${s.host.trim()}:${s.port}.');
  }
  sock.setOption(SocketOption.tcpNoDelay, true);
  final r = _Reader(sock);
  try {
    if (s.kind == ProxyKind.socks5) {
      final auth = s.user.isNotEmpty;
      sock.add(auth ? [5, 2, 0, 2] : [5, 1, 0]);
      final hello = await r.take(2);
      if (hello[0] != 5) throw const ProxyFailure('That is not a SOCKS5 proxy.');
      if (hello[1] == 2) {
        final u = utf8.encode(s.user);
        final p = utf8.encode(s.password);
        sock.add([1, u.length, ...u, p.length, ...p]);
        final ok = await r.take(2);
        if (ok[1] != 0) throw const ProxyFailure('The proxy turned down the user name or password.');
      } else if (hello[1] != 0) {
        throw const ProxyFailure('The proxy wants a login this one cannot give.');
      }
      final name = utf8.encode(host);
      sock.add([5, 1, 0, 3, name.length, ...name, port >> 8, port & 255]);
      final got = await r.take(4);
      if (got[1] != 0) {
        throw ProxyFailure(switch (got[1]) {
          2 => 'The proxy does not allow that address.',
          3 || 4 => 'The proxy could not reach that address.',
          5 => 'That address refused the connection.',
          _ => 'The proxy could not connect (code ${got[1]}).',
        });
      }
      await r.take(switch (got[3]) {
        1 => 6,
        4 => 18,
        _ => (await r.take(1))[0] + 2,
      });
    } else {
      final login = s.user.isEmpty ? '' : 'Proxy-Authorization: Basic ${base64.encode(utf8.encode('${s.user}:${s.password}'))}\r\n';
      sock.add(ascii.encode('CONNECT $host:$port HTTP/1.1\r\nHost: $host:$port\r\n$login\r\n'));
      final head = ascii.decode(await r.head(), allowInvalid: true);
      final code = int.tryParse(head.split(' ').elementAtOrNull(1) ?? '') ?? 0;
      if (code == 407) throw const ProxyFailure('The proxy turned down the user name or password.');
      if (code != 200) throw ProxyFailure('The proxy answered $code.');
    }
  } on Object {
    sock.destroy();
    rethrow;
  }
  return (sock, r);
}

/// Tries [s]: through a bridge of its own, asks a page that says which
/// address the internet sees, and gives that address and its country.
///
/// Then, for each of [providers] (a name and a link of a Live TV source),
/// whether it answers through the proxy: the proxy can work while the
/// provider turns its addresses away, or the proxy will not open the
/// provider's port (the owner's case, 2026-11-10).
Future<String> testProxy(ProxySettings s, {List<(String, String)> providers = const []}) async {
  if (!s.valid) throw const ProxyFailure('Fill in the proxy\'s address and port.');
  // The proxy by itself first, so its own answer is what is shown: through the bridge, a refusal
  // only reached the test as a failed tunnel (the owner's test, 2026-12-02: "HttpException").
  try {
    final (sock, _) = await _through(s, 'ipinfo.io', 443).timeout(_wait * 2);
    sock.destroy();
  } on ProxyFailure {
    rethrow;
  } on TimeoutException {
    throw const ProxyFailure('The proxy took too long to answer.');
  } on Object {
    throw const ProxyFailure('The proxy closed the connection before it was ready.');
  }
  final bridge = await LiveBridge.start(s);
  final c = HttpClient()
    ..findProxy = ((_) => 'PROXY ${bridge.address}')
    ..connectionTimeout = _wait;
  final out = StringBuffer();
  try {
    try {
      final req = await c.getUrl(Uri.parse('https://ipinfo.io/json')).timeout(_wait);
      final res = await req.close().timeout(_wait);
      final body = await res.transform(utf8.decoder).join().timeout(_wait);
      if (res.statusCode == 502) throw ProxyFailure(body.trim().isEmpty ? 'The proxy could not connect.' : body.trim());
      final j = jsonDecode(body);
      out.write(j is Map ? 'Connected: the internet sees ${j['ip'] ?? 'another address'}${j['country'] is String ? ' in ${j['country']}' : ''}.' : 'Connected.');
    } on ProxyFailure {
      rethrow;
    } on Object catch (e) {
      throw ProxyFailure(switch (e) {
        TimeoutException() => 'The proxy took too long to answer.',
        HandshakeException() || TlsException() => 'The proxy connected, but the secure page did not come through it.',
        HttpException() => 'The proxy connected, but did not pass the test page on.',
        SocketException() => 'The connection through the proxy broke off.',
        _ => 'The proxy connected, but the test page could not be read.',
      });
    }
    for (final (name, link) in providers) {
      final u = Uri.tryParse(link);
      if (u == null || !u.hasScheme || _local(u.host)) continue;
      out.write('\n$name (port ${u.port}): ');
      try {
        final req = await c.getUrl(u).timeout(_wait);
        req.followRedirects = false;
        final res = await req.close().timeout(_wait);
        final body = res.statusCode == 502 ? (await res.transform(utf8.decoder).join().timeout(_wait)).trim() : '';
        if (res.statusCode != 502) unawaited(res.drain<void>().catchError((_) {}));
        out.write(switch (res.statusCode) {
          502 => body.isEmpty ? 'the proxy could not reach it.' : body,
          401 || 403 || 407 || 451 => 'it answered, but turned the proxy away (${res.statusCode}). Your provider likely blocks VPN addresses.',
          _ => 'it answered (${res.statusCode}).',
        });
      } on Object catch (e) {
        out.write(e is TimeoutException ? 'no answer through the proxy.' : 'it could not be reached through the proxy.');
      }
    }
    return '$out';
  } finally {
    c.close(force: true);
    await bridge.close();
  }
}

/// The bridge: an HTTP proxy on 127.0.0.1 that sends every connection on
/// through the VPN's proxy, and any to this computer or the home network direct.
class LiveBridge {
  LiveBridge._(this._server, this.settings, this.onProblem, this.onReport) {
    _server.listen(_serve, onError: (Object _) {});
  }

  /// [onProblem] hears, in words, each connection the proxy could not make.
  /// [onReport] hears a line on each connection to the provider, as it ends.
  static Future<LiveBridge> start(ProxySettings s, {void Function(String)? onProblem, void Function(String)? onReport}) async =>
      LiveBridge._(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0), s, onProblem, onReport);

  final void Function(String)? onProblem;
  final void Function(String)? onReport;

  final ServerSocket _server;
  final ProxySettings settings;
  int get port => _server.port;

  /// The proxy address the player and Dart's clients are given.
  String get address => '127.0.0.1:$port';

  Future<void> close() => _server.close();

  Future<void> _serve(Socket client) async {
    final r = _Reader(client);
    Socket? up;
    var target = '';
    try {
      final head = ascii.decode(await r.head(), allowInvalid: true);
      final lines = head.split('\r\n');
      final first = lines.first.split(' ');
      if (first.length < 3) throw const ProxyFailure('bad request');
      final method = first[0].toUpperCase();
      final String host;
      final int port;
      List<int>? send;
      if (method == 'CONNECT') {
        final at = first[1].lastIndexOf(':');
        host = at > 0 ? first[1].substring(0, at).replaceAll(RegExp(r'^\[|\]$'), '') : first[1];
        port = at > 0 ? int.tryParse(first[1].substring(at + 1)) ?? 443 : 443;
      } else {
        // A plain request names the whole address; the server gets only its path.
        final u = Uri.parse(first[1]);
        host = u.host;
        port = u.hasPort ? u.port : 80;
        final path = u.hasQuery ? '${u.path.isEmpty ? '/' : u.path}?${u.query}' : (u.path.isEmpty ? '/' : u.path);
        final keep = lines.skip(1).where((l) => l.isNotEmpty && !RegExp(r'^(proxy-[a-z-]+|connection|keep-alive)\s*:', caseSensitive: false).hasMatch(l));
        send = ascii.encode('$method $path ${first[2]}\r\n${keep.join('\r\n')}\r\nConnection: close\r\n\r\n');
      }
      target = '$host:$port';
      final began = DateTime.now();
      final _Reader ur;
      if (_local(host)) {
        up = await Socket.connect(host, port, timeout: _wait);
        ur = _Reader(up);
      } else {
        final got = await _through(settings, host, port);
        up = got.$1;
        ur = got.$2;
      }
      if (send == null) {
        client.add(ascii.encode('HTTP/1.1 200 Connection Established\r\n\r\n'));
      } else {
        up.add(send);
      }
      // When the player lets go (a channel change), the provider's end is
      // closed at once: a live stream never ends on its own, and a connection
      // left open holds one of the account's few slots, so the next channel
      // is refused (the owner's log, 2026-11-10: the first channel played,
      // the next ones did not).
      final link = up;
      var over = false;
      void end() {
        if (over) return;
        over = true;
        link.destroy();
        client.destroy();
      }

      // For the log, each connection to the provider in a line: how long the
      // proxy took, what the provider answered, how much came and who ended it.
      final linked = DateTime.now();
      var bytes = 0;
      DateTime? firstByte;
      var answer = '';
      var endedBy = 'the provider';
      final fromUp = ur.rest().map((d) {
        if (firstByte == null) {
          firstByte = DateTime.now();
          if (send != null) {
            final line = latin1.decode(d.take(200).toList()).split('\r\n').first;
            if (line.startsWith('HTTP/')) answer = ', answered ${line.substring(line.indexOf(' ') + 1)}';
          }
        }
        bytes += d.length;
        return d;
      });
      final a = link
          .addStream(r.rest())
          .then(
            (_) {
              if (!over) endedBy = 'the player';
              end();
            },
            onError: (Object _) {
              if (!over) endedBy = 'the player';
              end();
            },
          );
      final b = client.addStream(fromUp).then((_) async {
        await client.close();
        end();
      }, onError: (Object _) => end());
      await Future.wait([a, b]);
      if (!_local(host)) {
        int ms(DateTime t) => t.difference(linked).inMilliseconds;
        onReport?.call(
          'Port $port: through the proxy in ${linked.difference(began).inMilliseconds} ms$answer, '
          '${firstByte == null ? 'no data at all' : 'first data after ${ms(firstByte!)} ms, ${(bytes / 1024).toStringAsFixed(0)} KB'} '
          'in ${(ms(DateTime.now()) / 1000).toStringAsFixed(1)} s, ended by $endedBy',
        );
      }
    } on Object catch (e) {
      if (target.isNotEmpty) onProblem?.call('Could not reach $target: ${e is ProxyFailure ? e.message : 'the connection failed'}');
      try {
        client.add(ascii.encode('HTTP/1.1 502 Bad Gateway\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\n${e is ProxyFailure ? e.message : 'The proxy could not connect.'}'));
        await client.flush();
      } on Object {
        // The player has already gone.
      }
      client.destroy();
      up?.destroy();
    }
  }
}

// ── Which requests go through it ──────────────────────────────────────

/// Where the bridge listens, and the hosts whose requests go through it.
/// [everything] sends every request but local ones: the import isolate,
/// which only ever fetches Live TV.
class LiveRoute {
  const LiveRoute(this.address, this.hosts, {this.everything = false});
  final String address;
  final Set<String> hosts;
  final bool everything;
}

LiveRoute? _route;

/// The route in use in this isolate, if any.
LiveRoute? get liveRoute => _route;

/// The proxy address for the Live TV player, or null for a direct connection.
String? get liveProxyAddress => _route?.address;

/// Adds the host of [url] to the hosts that go through the bridge, for a
/// source being checked before it is saved.
void markLiveHost(String url) {
  final h = Uri.tryParse(url.trim().startsWith('http') ? url.trim() : 'http://${url.trim()}')?.host.toLowerCase();
  if (h != null && h.isNotEmpty) _route?.hosts.add(h);
}

/// Sends [route]'s requests through the bridge from now on in this isolate;
/// null sends every request direct again. Every client made in this isolate
/// asks at each request, so a switch takes effect at once.
void useLiveRoute(LiveRoute? route) {
  _route = route;
  final now = HttpOverrides.current;
  if (now is! _LiveOverrides) HttpOverrides.global = _LiveOverrides(now);
}

/// How a request to [u] goes: through the bridge, or direct.
String liveProxyFor(Uri u) {
  final r = _route;
  if (r == null) return 'DIRECT';
  final h = u.host.toLowerCase();
  if (_local(h)) return 'DIRECT';
  // A stream often moves to a bare address of the provider's; it goes the
  // same way as the sign-in, so the provider sees one address throughout.
  return r.everything || r.hosts.contains(h) || InternetAddress.tryParse(h) != null ? 'PROXY ${r.address}' : 'DIRECT';
}

/// For a client that only ever fetches Live TV (the clip relay, recordings):
/// everything through the bridge while it is on, wherever a stream moves to,
/// so the provider sees one address. A token tied to the address it was given
/// to fails otherwise (HTTP 458, the owner's log, 2026-11-10).
String liveTvProxy(Uri u) {
  final r = _route;
  return r == null || _local(u.host.toLowerCase()) ? 'DIRECT' : 'PROXY ${r.address}';
}

class _LiveOverrides extends HttpOverrides {
  _LiveOverrides(this._before);
  final HttpOverrides? _before;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final c = _before?.createHttpClient(context) ?? super.createHttpClient(context);
    try {
      c.findProxy = liveProxyFor;
    } on Object {
      // A test's stand-in client has no proxy to set.
    }
    return c;
  }
}
