import 'dart:convert';

import 'package:http/http.dart' as http;

import 'failure.dart';

// A Stalker style portal, the middleware behind MAG set-top boxes. Nothing here
// has met a real portal: it follows the public protocol and was tested against
// a fake server written from the same notes. See docs/adr/0006-more-sources.md.
//
// The MAC address does the job of a password, so it travels only in the Cookie
// header. A failed request's error quotes the URL, and the URL never holds it.

const _agent = 'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3';
const _wait = Duration(seconds: 60);
const _mostPages = 2000;

/// `00:1a:79-12 34 56` in any common spelling, as `00:1A:79:12:34:56`. Null if
/// it is not six pairs of hex digits.
String? cleanMac(String text) {
  final bare = text.trim().replaceAll(RegExp(r'[\s:.\-]'), '').toUpperCase();
  if (!RegExp(r'^[0-9A-F]{12}$').hasMatch(bare)) return null;
  return [for (var i = 0; i < 12; i += 2) bare.substring(i, i + 2)].join(':');
}

/// The portal's address with the page a browser would show taken off:
/// `http://host/stalker_portal/c/` becomes `http://host/stalker_portal`.
String portalBase(String address) {
  final text = address.trim();
  final full = RegExp(r'^https?://', caseSensitive: false).hasMatch(text) ? text : 'http://$text';
  return full
      .replaceAll(RegExp(r'[?#].*$'), '')
      .replaceAll(RegExp(r'/+$'), '')
      .replaceFirst(RegExp(r'/(index\.html?|server/load\.php|portal\.php)$', caseSensitive: false), '')
      .replaceFirst(RegExp(r'/c$', caseSensitive: false), '')
      .replaceAll(RegExp(r'/+$'), '');
}

/// A channel's command, when it is safe to keep. `ffmpeg http://localhost/ch/12_`
/// names a channel on the portal's side and nothing else. One holding a real
/// address or a query can hold a token, so it stays out of the database and is
/// fetched again when needed.
String? keepableCommand(String command, String mac) {
  final text = command.trim();
  if (text.isEmpty || text.toUpperCase().contains(mac.toUpperCase())) return null;
  final u = Uri.tryParse(text.split(' ').last);
  if (u == null || u.hasQuery || u.userInfo.isNotEmpty) return null;
  return u.host == 'localhost' || u.host == '127.0.0.1' ? text : null;
}

/// The link inside what `create_link` returns, without the player's name in front.
String? bareLink(String command) {
  final link = command.trim().split(' ').last;
  return RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false).hasMatch(link) ? link : null;
}

class PortalProfile {
  const PortalProfile({this.expiresAt});
  final int? expiresAt;
}

class PortalChannel {
  const PortalChannel({required this.id, required this.name, required this.command, this.number, this.genre, this.logo, this.guideId});
  final String id;
  final String name;
  final String command;
  final int? number;
  final String? genre;
  final String? logo;
  final String? guideId;
}

String? _text(Object? v) {
  final t = v?.toString().trim();
  return t == null || t.isEmpty || t == 'null' ? null : t;
}

class PortalClient {
  PortalClient({required String address, required this.mac, http.Client? client}) : base = portalBase(address), _http = client ?? http.Client();

  final String base;
  final String mac;
  final http.Client _http;
  Uri? _door;
  String? _token;

  // Held in memory only, for a portal whose commands can't be kept.
  Map<String, String>? _commands;

  List<Uri> get _doors => [
    Uri.parse('$base/portal.php'),
    Uri.parse('$base/server/load.php'),
    if (!base.toLowerCase().endsWith('/stalker_portal')) Uri.parse('$base/stalker_portal/server/load.php'),
  ];

  Future<dynamic> _get(Uri door, Map<String, String> params) async {
    final res = await _http.get(
      door.replace(queryParameters: {...params, 'JsHttpRequest': '1-xml'}),
      headers: {
        'User-Agent': _agent,
        'X-User-Agent': 'Model: MAG250; Link: WiFi',
        'Accept': '*/*',
        'Referer': '$base/c/',
        'Cookie': 'mac=$mac; stb_lang=en; timezone=UTC',
        if (_token != null) 'Authorization': 'Bearer $_token',
      },
    ).timeout(_wait);
    if (res.statusCode == 401) throw const SourceFailure(portalRefused);
    if (res.statusCode == 404) throw const SourceFailure(portalNotFound);
    if (res.statusCode != 200) throw SourceFailure(replyProblem(res.statusCode, body: res.body, headers: res.headers));
    final body = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    return body is Map ? body['js'] : null;
  }

  /// A signed-in request. A portal that drops a token answers with plain text,
  /// which reads as losing the conversation.
  Future<dynamic> _ask(Map<String, String> params) async {
    if (_door == null) await signIn();
    try {
      return await _get(_door!, params);
    } on FormatException {
      throw const SourceFailure(portalLost);
    }
  }

  Future<void> _handshake() async {
    _token = null;
    _door = null;
    for (final door in _doors) {
      final Object? js;
      try {
        js = await _get(door, const {'type': 'stb', 'action': 'handshake', 'token': '', 'prehash': '0'});
      } on FormatException {
        continue;
      } on SourceFailure catch (e) {
        if (e.message == portalRefused) rethrow;
        continue;
      }
      final token = js is Map ? _text(js['token']) : null;
      if (token == null) continue;
      _door = door;
      _token = token;
      return;
    }
    throw const SourceFailure(portalNotFound);
  }

  /// Gets a token and has the portal confirm this MAC address.
  Future<PortalProfile> signIn() async {
    await _handshake();
    final Object? js;
    try {
      js = await _get(_door!, const {'type': 'stb', 'action': 'get_profile', 'hd': '1', 'stb_type': 'MAG250', 'sn': '', 'device_id': '', 'device_id2': '', 'signature': '', 'auth_second_step': '1', 'not_valid_token': '0'});
    } on FormatException {
      throw const SourceFailure(portalRefused);
    }
    if (js is! Map || _text(js['id']) == null) throw const SourceFailure(portalRefused);
    final status = '${js['status'] ?? 0}';
    if (status == '1') throw const SourceFailure(portalBlocked);
    if (status == '2') throw const SourceFailure(portalLogin);
    final ends = DateTime.tryParse('${js['expire_billing_date'] ?? ''}');
    final known = ends != null && ends.year >= 2000;
    return PortalProfile(expiresAt: known ? ends.millisecondsSinceEpoch ~/ 1000 : null);
  }

  /// Genre id to name, without the portal's own "all" entry.
  Future<Map<String, String>> genres() async {
    final js = await _ask(const {'type': 'itv', 'action': 'get_genres'});
    return {
      if (js is List)
        for (final g in js.whereType<Map>())
          if (_text(g['id']) != null && _text(g['id']) != '*') _text(g['id'])!: _text(g['title']) ?? 'Other',
    };
  }

  PortalChannel? _channel(Map r) {
    final id = _text(r['id']);
    final command = _text(r['cmd']);
    if (id == null || command == null) return null;
    final logo = _text(r['logo']);
    final origin = Uri.parse(base).origin;
    return PortalChannel(
      id: id,
      name: _text(r['name']) ?? 'Channel $id',
      command: command,
      number: int.tryParse('${r['number']}'),
      genre: _text(r['tv_genre_id']),
      guideId: _text(r['xmltv_id']),
      logo: logo == null ? null : (logo.startsWith('http') ? logo : (logo.startsWith('/') ? '$origin$logo' : null)),
    );
  }

  List<Map> _rows(Object? js) {
    final data = js is Map ? js['data'] : js;
    return data is List ? data.whereType<Map>().toList() : const [];
  }

  /// Every channel. Most portals hand them over at once. The rest page through
  /// the ordered list, which is what a set-top box itself reads.
  Future<List<PortalChannel>> channels() async {
    var rows = _rows(await _ask(const {'type': 'itv', 'action': 'get_all_channels'}));
    if (rows.isEmpty) {
      rows = [];
      for (var page = 1; page <= _mostPages; page++) {
        final js = await _ask({'type': 'itv', 'action': 'get_ordered_list', 'genre': '*', 'force_ch_link_check': '', 'fav': '0', 'sortby': 'number', 'hd': '0', 'p': '$page'});
        final part = _rows(js);
        if (part.isEmpty) break;
        rows.addAll(part);
        final total = js is Map ? int.tryParse('${js['total_items']}') : null;
        if (total != null && rows.length >= total) break;
      }
    }
    return rows.map(_channel).whereType<PortalChannel>().toList();
  }

  Future<String?> _create(String command) async {
    final js = await _ask({'type': 'itv', 'action': 'create_link', 'cmd': command, 'series': '', 'forced_storage': '0', 'disable_ad': '0', 'download': '0', 'force_ch_link_check': '0'});
    final out = js is Map ? _text(js['cmd']) : null;
    return out == null ? null : bareLink(out);
  }

  /// A fresh stream link for one channel. It is made here, when playback asks,
  /// and never stored. A token can run out while the app stays open, so a
  /// refused request gets one new sign-in before giving up.
  Future<String?> linkFor(String id, String? command) async {
    Future<String?> once() async {
      final c = command ?? (_commands ??= {for (final x in await channels()) x.id: x.command})[id];
      return c == null ? null : _create(c);
    }

    try {
      final link = await once();
      if (link != null) return link;
    } on SourceFailure {
      // Fall through to a new sign-in.
    }
    _commands = null;
    await signIn();
    return once();
  }

  void close() => _http.close();
}
