import 'dart:convert';

import 'package:http/http.dart' as http;

import 'lights.dart';

/// Alexa, by way of Voice Monkey (voicemonkey.io): a button of the person's own there starts the Alexa routine they tied to
/// it (the owner, 2026-12-27: everything at home is in Alexa). Only the button's id goes, with the person's own token: never
/// what plays. Amazon lets no app speak to Alexa by itself. The same file on the phone and the PC; Monkey.java on the TV.
class Monkey {
  static http.Client? client;
  static const _at = 'https://api-v3.voicemonkey.io';

  /// The words that say which button is which: started, paused, over.
  static const _words = [
    ['start', 'begin', 'empie', 'empez', 'inici', 'play'],
    ['paus'],
    ['end', 'over', 'stop', 'termin', 'final', 'fin '],
  ];

  /// The person's Routine Triggers: (id, name).
  static Future<List<(String, String)>> buttons(String token) async {
    final l = (await _ask('/devices', token, null))['data'];
    return [
      for (final d in l is List ? l : const <Object?>[])
        if (d is Map && d['capability'] == 'routines' && '${d['id'] ?? ''}'.isNotEmpty) ('${d['id']}', '${d['name'] ?? d['id']}'),
    ];
  }

  static Future<void> press(String token, String id) => _ask('/trigger', token, {'device': id});

  /// The button named for moment [k] (0 started, 1 paused, 2 over); empty when none is.
  static String named(List<(String, String)> of, int k) {
    for (final b in of) {
      final n = '${b.$2.toLowerCase()} ';
      if (_words[k].any(n.contains)) return b.$1;
    }
    return '';
  }

  static Future<Map<String, dynamic>> _ask(String path, String token, Object? body) async {
    final c = client ?? http.Client();
    try {
      // the token in the header, not the address: addresses end up in logs
      final head = {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};
      final u = Uri.parse('$_at$path');
      final r = await (body == null ? c.get(u, headers: head) : c.post(u, headers: head, body: jsonEncode(body))).timeout(const Duration(seconds: 12));
      if (r.statusCode == 401 || r.statusCode == 403) throw const MonkeyRefused();
      if (r.statusCode ~/ 100 != 2) throw StateError('http ${r.statusCode}');
      final m = jsonDecode(utf8.decode(r.bodyBytes));
      return m is Map<String, dynamic> ? m : const {};
    } finally {
      if (client == null) c.close();
    }
  }
}

/// The token isn't taken: mistyped, or taken back on their site.
class MonkeyRefused implements Exception {
  const MonkeyRefused();
}

/// The Alexa of another device, from the account ({token, start, pause, end}): its token and its buttons as they are there.
extension TakeAlexa on Lights {
  /// Null when it went well, else what went wrong, in plain words.
  Future<String?> takeAlexa(Map of) async {
    final bad = await connectAlexa('${of['token'] ?? ''}');
    if (bad != null) return bad.contains('take that token') ? 'The token on your account no longer works. Connect Alexa with a new one.' : bad;
    // an empty one is "nothing at that moment", not one to be guessed
    for (final (k, name) in const [(0, 'start'), (1, 'pause'), (2, 'end')]) {
      await put(Lights.moments[k], '${of[name] ?? ''}');
    }
    return null;
  }
}
