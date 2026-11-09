import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../knobs.dart';
import 'failure.dart';

class XtreamAuthFailure implements Exception {
  XtreamAuthFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class XtreamRequestFailure implements Exception {
  XtreamRequestFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

// Reads the bytes straight into objects, with no text copy on the way.
final _json = const Utf8Decoder(allowMalformed: true).fuse(const JsonDecoder());

class XtreamClient {
  XtreamClient({required String base, required this.user, required this.password, this.userAgent, http.Client? client, this.firstByte = const Duration(minutes: 3), this.stall = const Duration(seconds: 60)})
    : base = base.replaceAll(RegExp(r'/+$'), ''),
      _http = client ?? http.Client();

  final String base;
  final String user;
  final String password;
  final String? userAgent;
  final http.Client _http;

  /// How long a provider may think before it starts answering. A big account's
  /// series list can take minutes to build.
  final Duration firstByte;

  /// How long a reply may stop moving. There is no limit on the whole download,
  /// so a slow list that keeps arriving always finishes.
  final Duration stall;

  Uri _api([Map<String, String> extra = const {}]) => Uri.parse('$base/player_api.php').replace(
    queryParameters: {'username': user, 'password': password, ...extra},
  );

  Future<dynamic> _get(Map<String, String> params) async {
    final req = http.Request('GET', _api(params))..headers['User-Agent'] = userAgent ?? agentOr('VLC/3.0.20');
    final res = await _http.send(req).timeout(firstByte);
    final bytes = await res.stream.timeout(stall).fold(BytesBuilder(copy: false), (b, chunk) => b..add(chunk));
    final body = bytes.takeBytes();
    String text() => utf8.decode(body, allowMalformed: true);
    if (res.statusCode == 401 || res.statusCode == 402) throw XtreamAuthFailure(replyProblem(res.statusCode, body: text(), headers: res.headers));
    if (res.statusCode != 200) throw XtreamRequestFailure(replyProblem(res.statusCode, body: text(), headers: res.headers));
    if (body.length < 4096 && text().trim().isEmpty) return null;
    try {
      return _json.convert(body);
    } on FormatException {
      // Read as text only now: a marked UTF-8 file ends up here too.
      final reply = text();
      try {
        return jsonDecode(reply);
      } on FormatException {
        // A block page often arrives as a normal reply.
        throw XtreamRequestFailure(blockReason(reply.length > 4096 ? reply.substring(0, 4096) : reply) ?? (reply.trimLeft().startsWith('<') ? webPage : notIptv));
      }
    }
  }

  Future<Map<String, dynamic>> login() async {
    final info = await _get({});
    if (info is! Map || info['user_info'] == null) {
      throw XtreamAuthFailure(notAccount);
    }
    final user = info['user_info'] as Map;
    if ('${user['auth']}' == '0') throw XtreamAuthFailure(blockReason('${user['status'] ?? ''} ${user['message'] ?? ''}') ?? wrongLogin);
    return info.cast<String, dynamic>();
  }

  Future<List<Map<String, dynamic>>> _list(String action, [Map<String, String> extra = const {}]) async {
    final data = await _get({'action': action, ...extra});
    if (data is! List) return const [];
    return data.whereType<Map<String, dynamic>>().toList();
  }

  Future<List<Map<String, dynamic>>> liveCategories() => _list('get_live_categories');
  Future<List<Map<String, dynamic>>> liveStreams() => _list('get_live_streams');
  Future<List<Map<String, dynamic>>> vodCategories() => _list('get_vod_categories');
  Future<List<Map<String, dynamic>>> vodStreams() => _list('get_vod_streams');
  Future<List<Map<String, dynamic>>> seriesCategories() => _list('get_series_categories');
  Future<List<Map<String, dynamic>>> seriesList() => _list('get_series');

  Future<Map<String, dynamic>> seriesInfo(String id) async {
    final d = await _get({'action': 'get_series_info', 'series_id': id});
    return d is Map ? d.cast<String, dynamic>() : const {};
  }

  Future<Map<String, dynamic>> vodInfo(String id) async {
    final d = await _get({'action': 'get_vod_info', 'vod_id': id});
    return d is Map ? d.cast<String, dynamic>() : const {};
  }

  String xmltvUrl() => Uri.parse('$base/xmltv.php').replace(queryParameters: {'username': user, 'password': password}).toString();

  void close() => _http.close();
}

/// How far the provider's clock runs ahead of UTC, to the nearest quarter hour.
/// Past programmes are asked for in its time, and the login reply gives both.
int serverClockS(Map<String, dynamic> login) {
  final info = login['server_info'];
  if (info is! Map) return 0;
  final utc = int.tryParse('${info['timestamp_now']}');
  final shown = DateTime.tryParse('${info['time_now']}'.replaceFirst(' ', 'T'));
  if (utc == null || shown == null) return 0;
  final at = DateTime.utc(shown.year, shown.month, shown.day, shown.hour, shown.minute, shown.second);
  final gap = at.millisecondsSinceEpoch ~/ 1000 - utc;
  return gap.abs() > 86400 ? 0 : (gap / 900).round() * 900;
}

/// Stream URLs carry the login, so they are built only when playback asks.
class XtreamUrls {
  XtreamUrls({required this.base, required this.user, required this.password});
  final String base;
  final String user;
  final String password;

  String live(String id, {String ext = 'ts'}) => '$base/live/$user/$password/$id.$ext';
  String movie(String id, String ext) => '$base/movie/$user/$password/$id.$ext';
  String episode(String id, String ext) => '$base/series/$user/$password/$id.$ext';

  String catchup(String id, DateTime startUtc, int minutes, {int offsetS = 0}) {
    final t = startUtc.add(Duration(seconds: offsetS));
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${t.year}-${two(t.month)}-${two(t.day)}:${two(t.hour)}-${two(t.minute)}';
    return '$base/timeshift/$user/$password/$minutes/$stamp/$id.ts';
  }
}
