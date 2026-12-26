part of 'lumen_sync.dart';

const _listsBaseSecret = 'lumen-base-lists';
const _listsPlainSecret = 'lumen-lists-plain';

extension LumenLists on LumenSync {
  // ── The Live TV lists, locked with a key from the account's password (a sync code before) ──

  static final _gcm = AesGcm.with256bits();

  static Future<SecretKey> _keyFor(String code, List<int> salt) =>
      // half a second of sums: away from the thread that draws
      Isolate.run(() async => (await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 120000, bits: 256).deriveKeyFromPassword(password: code, nonce: salt)).extractBytes()).then(SecretKey.new);

  static Future<Map<String, String>> _lock(String plain, String code) async {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final box = await _gcm.encrypt(utf8.encode(plain), secretKey: await _keyFor(code, salt));
    // the tag after the text, as Java's AES/GCM keeps it
    return {'v': '1', 'salt': base64.encode(salt), 'iv': base64.encode(box.nonce), 'data': base64.encode([...box.cipherText, ...box.mac.bytes])};
  }

  static Future<String?> _unlock(Map j, String code) async {
    try {
      final all = base64.decode('${j['data']}');
      final box = SecretBox(all.sublist(0, all.length - 16), nonce: base64.decode('${j['iv']}'), mac: Mac(all.sublist(all.length - 16)));
      return utf8.decode(await _gcm.decrypt(box, secretKey: await _keyFor(code, base64.decode('${j['salt']}'))));
    } on Object {
      return null;
    }
  }

  static String _trim(String u) => u.trim().replaceAll(RegExp(r'/+$'), '');
  static String _listKey(Map l) => '${_trim('${l['url'] ?? ''}')}|${l['user'] ?? ''}';

  Future<Map<String, Map<String, Object?>>> _listsHere() async {
    final out = <String, Map<String, Object?>>{};
    for (final r in s.sql("SELECT * FROM source WHERE type IN ('xtream', 'm3u')")) {
      final xt = r['type'] == 'xtream';
      String pass = '';
      if (xt) {
        try {
          pass = await s.readSecret('source-${r['id']}') ?? '';
        } on Object {
          pass = '';
        }
      }
      final guide = s.sql('SELECT url FROM source_guide WHERE source_id = ? ORDER BY id LIMIT 1', [r['id']]).firstOrNull?['url'];
      final l = <String, Object?>{
        'name': '${r['name'] ?? ''}',
        'kind': xt ? 'xtream' : 'm3u',
        'url': _trim('${xt ? r['host'] : r['url']}'),
        'user': xt ? '${r['username'] ?? ''}' : '',
        'pass': pass,
        'epg': '${guide ?? ''}',
      };
      out[_listKey(l)] = l;
    }
    return out;
  }

  /// Null when done, else what to tell the person.
  Future<String?> _lists(Map<String, Object?> remote, List<Map<String, Object?>> up) async {
    final code = (await s.readSecret(lumenCodeSecret))?.trim() ?? '';
    final locked = remote['lists'];
    if (code.length < 6) return locked is Map ? 'Your Live TV lists are on your Lumen account, locked: type your Lumen password in Account.' : null;
    List? theirs; var relock = false; // relock: opened with the sync code used before, locked again with the key
    if (locked is Map) {
      final seen = '${locked['iv']}${locked['data']}';
      var plain = s.pref('lumen.lists_seen') == seen ? await s.readSecret(_listsPlainSecret) : null;
      // one these codes didn't open isn't tried again till it or the codes change
      if (plain == null && _shut != '$code|$seen') {
        if ((plain = await _unlock(locked, code)) == null) (plain, relock) = await _withOldCode(locked);
        _shut = plain == null ? '$code|$seen' : '';
      }
      if (plain == null) return 'Your Live TV lists on the Lumen account are still locked with a sync code. Open Lumen on your TV or phone, signed in, to unlock them.';
      s.setPref('lumen.lists_seen', seen);
      await s.writeSecret(_listsPlainSecret, plain);
      theirs = jsonDecode(plain) as List;
    }
    final mine = await _listsHere();
    Map<String, Object?>? last;
    try {
      final b = await s.readSecret(_listsBaseSecret);
      if (b != null) last = {for (final e in (jsonDecode(b) as Map).entries) '${e.key}': e.value};
    } on Object {
      last = null;
    }
    final result = <String, Object?>{for (final x in theirs ?? const []) if (x is Map) _listKey(x): x};
    if (theirs == null || last == null) {
      for (final e in mine.entries) {
        result.putIfAbsent(e.key, () => e.value);
      }
    } else {
      for (final k in last.keys) {
        if (!mine.containsKey(k)) result.remove(k);
      }
      for (final e in mine.entries) {
        if (!last.containsKey(e.key) || LumenSync._same(last[e.key]) != LumenSync._same(e.value)) result[e.key] = e.value;
      }
    }
    // here: the lists added elsewhere are added (and read in the background), those taken off go
    for (final e in result.entries) {
      if (mine.containsKey(e.key)) continue;
      final l = LumenSync._obj(e.value);
      final guides = ['${l['epg'] ?? ''}'].where((g) => g.startsWith('http')).toList();
      unawaited(Future(() async {
        try {
          if (l['kind'] == 'xtream') {
            await s.addXtream('${l['url']}', '${l['user'] ?? ''}', '${l['pass'] ?? ''}', guides: guides);
          } else {
            await s.addPlaylist('${l['url']}', guides: guides);
          }
          vlog.info('account', 'Added a Live TV list from Lumen');
        } on Object {
          vlog.info('account', 'A Live TV list from Lumen could not be added');
        }
      }));
    }
    for (final k in mine.keys) {
      if (result.containsKey(k)) continue;
      for (final r in s.sql("SELECT id, type, host, url, username FROM source WHERE type IN ('xtream', 'm3u')")) {
        final key = '${_trim('${r['type'] == 'xtream' ? r['host'] : r['url']}')}|${r['type'] == 'xtream' ? r['username'] ?? '' : ''}';
        if (key == k) await s.removeSource(r['id'] as int);
      }
    }
    final value = result.values.toList();
    if (theirs == null || relock || LumenSync._same(value) != LumenSync._same(theirs)) {
      final plain = jsonEncode(value);
      final box = await _lock(plain, code);
      up.add({'key': 'lists', 'value': box});
      s.setPref('lumen.lists_seen', '${box['iv']}${box['data']}');
      await s.writeSecret(_listsPlainSecret, plain);
    }
    await s.writeSecret(_listsBaseSecret, jsonEncode(result));
    return null;
  }
}
