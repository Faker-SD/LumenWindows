import 'dart:convert';

import 'package:http/http.dart' as http;

/// The account's parts, read from their times: only those changed since this PC last read them come down, the rest
/// from the copy kept in memory, as the TV and the phone do. All of it came down every two minutes, and was read
/// again on the thread that draws (2026-12-26).
class AccountParts {
  AccountParts({http.Client? client}) : _client = client;
  final http.Client? _client;

  String _user = '';
  final _at = <String, String>{};
  final _kept = <String, Object?>{};

  /// Whether the last [read] brought anything new.
  bool moved = true;

  Future<http.Response> _get(Uri u, Map<String, String> head) => (_client?.get(u, headers: head) ?? http.get(u, headers: head)).timeout(const Duration(seconds: 30));

  /// Every part by its name. Throws the server's code, in words, when it refuses.
  Future<Map<String, Object?>> read(String user, String server, Map<String, String> head) async {
    if (user != _user) forget();
    _user = user;
    // each device's own copy and its last time here aren't this PC's to read
    final res = await _get(Uri.parse('$server/rest/v1/lumen_state?select=key,updated_at&key=not.like.snap:*&key=not.like.device:*'), head);
    if (res.statusCode >= 300) throw 'The Lumen server answered ${res.statusCode}.';
    final times = {for (final x in jsonDecode(utf8.decode(res.bodyBytes)) as List) '${x['key']}': '${x['updated_at']}'};
    final fresh = [for (final e in times.entries) if (_at[e.key] != e.value) e.key];
    final gone = _at.keys.where((k) => !times.containsKey(k)).toList();
    if (fresh.isNotEmpty) {
      final names = fresh.map((k) => '"${k.replaceAll('"', '')}"').join(',');
      final got = await _get(Uri.parse('$server/rest/v1/lumen_state?select=key,value,updated_at&key=in.(${Uri.encodeComponent(names)})'), head);
      if (got.statusCode >= 300) throw 'The Lumen server answered ${got.statusCode}.';
      for (final x in jsonDecode(utf8.decode(got.bodyBytes)) as List) {
        _kept['${x['key']}'] = x['value'];
        _at['${x['key']}'] = '${x['updated_at']}';
      }
    }
    for (final k in gone) {
      _kept.remove(k);
      _at.remove(k);
    }
    moved = fresh.isNotEmpty || gone.isNotEmpty;
    return {..._kept};
  }

  /// Everything read again next time, as after signing out.
  void forget() {
    _at.clear();
    _kept.clear();
    moved = true;
  }
}
