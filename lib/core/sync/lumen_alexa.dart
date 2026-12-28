part of 'lumen_sync.dart';

/// Settings → Lights' Alexa on the account: Voice Monkey's token with the button for each moment, locked as the lists are, with
/// a key the server never has. Pasted on one device, taken by the others (the owner, 2026-12-28). The row "alexa",
/// shared with the TV (LumenSync.java) and the phone (sync.dart).
extension LumenAlexa on LumenSync {
  Future<String> _alexaCode() async => (await s.readSecret(lumenCodeSecret))?.trim() ?? '';

  /// Connected here before the account kept it: up with the rest.
  Future<void> _alexaUp(Map<String, Object?> remote, List<Map<String, Object?>> up) async {
    if (remote['alexa'] is Map) return;
    await Lights.i.load();
    final code = await _alexaCode();
    if (Lights.i.alexa && code.length >= 6) up.add({'key': 'alexa', 'value': await LumenLists._lock(jsonEncode(Lights.i.alexaForTv), code)});
  }

  /// This PC's Alexa up to the account; quiet: the next sync sends it when the account has none.
  Future<void> alexaKeep() async {
    try {
      final code = await _alexaCode(), a = await s.freshSession();
      if (!Lights.i.alexa || code.length < 6 || a == null) return;
      final row = {'key': 'alexa', 'value': await LumenLists._lock(jsonEncode(Lights.i.alexaForTv), code), 'updated_at': DateTime.now().toUtc().toIso8601String()};
      await http
          .post(Uri.parse('${s.syncUrl}/rest/v1/lumen_state?on_conflict=user_id,key'), headers: {..._head(a), 'Prefer': 'resolution=merge-duplicates,return=minimal'}, body: jsonEncode([row]))
          .timeout(const Duration(seconds: 20));
    } on Object catch (e) {
      vlog.info('account', 'Alexa was not kept on the account (${e.runtimeType})');
    }
  }

  /// The account's Alexa connected here. Null when it went well, else what went wrong, in plain words.
  Future<String?> alexaTake() async {
    const lost = 'Your Lumen account did not answer. Try again in a moment.';
    Object? v;
    try {
      final a = await s.freshSession();
      if (a == null) return lost;
      final r = await http.get(Uri.parse('${s.syncUrl}/rest/v1/lumen_state?select=value&key=eq.alexa'), headers: _head(a)).timeout(const Duration(seconds: 20));
      if (r.statusCode >= 300) return lost;
      v = (jsonDecode(r.body) as List).map((x) => (x as Map)['value']).firstOrNull;
    } on Object {
      return lost;
    }
    if (v is! Map) return 'No Alexa on your account yet. Update Lumen where you connected it and open it once.';
    final code = await _alexaCode();
    final plain = code.length < 6 ? null : await LumenLists._unlock(v, code);
    if (plain == null) return 'It is locked with your password. Type your Lumen password in Account, then try again.';
    return Lights.i.takeAlexa(jsonDecode(plain) as Map);
  }
}
