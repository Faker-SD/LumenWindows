import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart' show DartSha256;

import 'lights_hub.dart' show Light;

/// A Philips Hue bridge, spoken to over the home's own network as Philips publishes it, no cloud: its round button pressed
/// once gives Lumen a name of its own there. The bridge's certificate is its own, so the one it shows when its button is
/// pressed is kept ([pin]), and only that one spoken to after. The same file on the phone and the PC; Hue.java on the TV.
class Hue {
  Hue(this.at, this.user, this.pin);

  /// Its address, a port after it when it isn't the usual one.
  final String at;

  /// Lumen's name at the bridge, a secret.
  final String user, pin;

  /// The bridges among these addresses.
  static Future<List<String>> find(List<String> hosts) async {
    final found = <String>[];
    var next = 0;
    await Future.wait([
      for (var k = 0; k < 40; k++)
        Future(() async {
          while (next < hosts.length) {
            final h = hosts[next++], p = h.split(':');
            try {
              (await Socket.connect(p[0], p.length > 1 ? int.parse(p[1]) : 443, timeout: const Duration(milliseconds: 800))).destroy();
              final (o, _) = await _ask('GET', h, '/api/0/config');
              if (o is Map && '${o['bridgeid'] ?? ''}'.isNotEmpty) found.add(h);
            } on Object {
              // nobody, or something else with a page of its own
            }
          }
        }),
    ]);
    return found;
  }

  /// Asks the bridge for a name of Lumen's own, over and over until its button is pressed. [ready]: it was asked, with what
  /// gives up.
  static Future<Hue> pair(String at, {void Function(void Function() stop)? ready, Duration press = const Duration(minutes: 3)}) async {
    final end = DateTime.now().add(press);
    var stopped = false, told = false;
    while (!stopped && DateTime.now().isBefore(end)) {
      final (o, pin) = await _ask('POST', at, '/api', body: {'devicetype': 'lumen#app'});
      final r = o is List && o.isNotEmpty ? o.first : null;
      if (r case {'success': {'username': final String user}}) return Hue(at, user, pin);
      // 101: its button hasn't been pressed
      if (r case {'error': {'type': 101}}) {
        if (!told) ready?.call(() => stopped = true);
        told = true;
      } else {
        throw const HttpException('refused');
      }
      await Future<void>.delayed(const Duration(milliseconds: 1200));
    }
    if (stopped) throw const HttpException('stopped');
    throw TimeoutException('not pressed');
  }

  /// The lights, each with its room.
  Future<List<Light>> lights() async {
    final rooms = <String, String>{};
    for (final r in (await _read('/groups')).values) {
      if (r is Map && r['type'] == 'Room' && r['lights'] is List) {
        for (final id in r['lights'] as List) {
          rooms['$id'] = '${r['name']}';
        }
      }
    }
    return [
      for (final e in (await _read('/lights')).entries)
        if (e.value case {'name': final name, 'state': final Map<String, dynamic> st}) Light('h:${e.key}', '${rooms[e.key] ?? 'Hue'} · $name', st.containsKey('bri')),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// The lights' levels now, 0 to 100; one the bridge can't reach (its lamp switched off at the wall) isn't in it.
  Future<Map<Light, int>> levels(List<Light> of) async {
    final all = await _read('/lights'), now = <Light, int>{};
    for (final l in of) {
      if (all[l.id.substring(2)] case {'state': final Map<String, dynamic> st} when st['reachable'] != false) {
        final b = st['bri'];
        now[l] = st['on'] != true ? 0 : (b is num ? (b * 100 / 254).round().clamp(1, 100) : 100);
      }
    }
    return now;
  }

  Future<void> set(Map<Light, int> to, int seconds) async {
    for (final e in to.entries) {
      final v = e.value;
      await _ask('PUT', at, '/api/$user/lights/${e.key.id.substring(2)}/state', pin: pin, body: {'on': v > 0, 'transitiontime': seconds * 10, if (v > 0 && e.key.dims) 'bri': (v * 2.54).round().clamp(1, 254)});
    }
  }

  Future<Map<String, dynamic>> _read(String what) async {
    final (o, _) = await _ask('GET', at, '/api/$user$what', pin: pin);
    // an error comes as a list
    return o is Map<String, dynamic> ? o : throw const HttpException('refused');
  }

  /// The answer, and the certificate it showed; with [pin], only that one is spoken to.
  static Future<(Object?, String)> _ask(String method, String at, String path, {Object? body, String? pin}) async {
    var shown = '';
    final c = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..connectionTimeout = const Duration(seconds: 3)
      ..findProxy = ((_) => 'DIRECT')
      // its certificate is its own, for no name on the internet: known by the certificate itself
      ..badCertificateCallback = (cert, host, port) {
        shown = base64.encode(const DartSha256().hashSync(cert.der).bytes);
        return pin == null || pin == shown;
      };
    try {
      final r = await c.openUrl(method, Uri.parse('https://$at$path'));
      if (body != null) {
        // the bridge wants its length told, not in pieces
        final b = utf8.encode(jsonEncode(body));
        r
          ..headers.contentType = ContentType.json
          ..contentLength = b.length
          ..add(b);
      }
      final a = await r.close().timeout(const Duration(seconds: 6));
      final t = await utf8.decodeStream(a).timeout(const Duration(seconds: 6));
      if (a.statusCode ~/ 100 != 2) throw HttpException('http ${a.statusCode}');
      return (jsonDecode(t), shown);
    } finally {
      c.close(force: true);
    }
  }
}
