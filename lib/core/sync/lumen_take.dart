part of 'lumen_sync.dart';

/// One of the account's other devices, for Sync from.
typedef LumenDevice = ({String id, String name, String kind, int at});

/// "Sync from…", as on the phone and the TV (the owner's ask, 2026-12-02): another device's copy from its
/// last sync put on the account as it is, then taken here whole. What's only on this PC goes, the
/// Live TV lists too; the other devices take it at their next sync.
extension LumenTake on LumenSync {
  /// The account's other devices, newest sync first. Null when the server can't be reached.
  Future<List<LumenDevice>?> otherDevices() async {
    final a = await s.freshSession();
    if (a == null) return null;
    try {
      final res = await http
          .get(Uri.parse('${s.syncUrl}/rest/v1/lumen_state?select=key,value&key=like.device:*'), headers: _head(a))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode >= 300) return null;
      final out = <LumenDevice>[
        for (final x in jsonDecode(utf8.decode(res.bodyBytes)) as List)
          if (x is Map && '${x['key']}' != 'device:$_device' && x['value'] is Map)
            (
              id: '${x['key']}'.substring(7),
              name: '${(x['value'] as Map)['name'] ?? 'Device'}',
              kind: '${(x['value'] as Map)['kind'] ?? ''}',
              at: ((x['value'] as Map)['at'] as num?)?.toInt() ?? 0,
            ),
      ]..sort((a, b) => b.at.compareTo(a.at));
      return out;
    } on Object {
      return null;
    }
  }

  /// Takes [id]'s copy. Null when done, or what went wrong in plain words.
  Future<String?> takeFrom(String id) async {
    await _now;
    final a = await s.freshSession();
    if (a == null) return 'Sign in to your Lumen account again: the session ended.';
    try {
      final r = await http
          .get(Uri.parse('${s.syncUrl}/rest/v1/lumen_state?select=value&key=eq.snap:${Uri.encodeComponent(id)}'), headers: _head(a))
          .timeout(const Duration(seconds: 30));
      if (r.statusCode >= 300) return 'The Lumen server didn\'t answer (${r.statusCode}).';
      final rows = jsonDecode(utf8.decode(r.bodyBytes)) as List;
      final snap = rows.isEmpty ? null : rows.first['value'];
      final parts = snap is Map ? snap['parts'] : null;
      if (parts is! Map) return 'That device hasn\'t kept a copy yet: sync it once, then try again.';
      final now = DateTime.now().toUtc().toIso8601String();
      final up = [
        for (final e in parts.entries) {'key': '${e.key}', 'value': e.value, 'updated_at': now},
        if (snap['lists'] is Map) {'key': 'lists', 'value': snap['lists'], 'updated_at': now},
      ];
      final w = await http
          .post(Uri.parse('${s.syncUrl}/rest/v1/lumen_state?on_conflict=user_id,key'),
              headers: {..._head(a), 'Prefer': 'resolution=merge-duplicates,return=minimal'}, body: jsonEncode(up))
          .timeout(const Duration(seconds: 30));
      if (w.statusCode >= 300) return 'The Lumen server didn\'t keep the changes (${w.statusCode}).';
      // This PC as if nothing changed here since the last sync: the next sync then takes the account's whole.
      if (!kidsModeOf(s)) {
        _writeBase(a.user, {'addons': await _addonsHere(), 'library': await _libraryHere(), 'progress': await _progressHere()});
      }
      await s.writeSecret(_listsBaseSecret, jsonEncode(await _listsHere()));
    } on Object {
      return 'Couldn\'t reach the Lumen server. Check the connection.';
    }
    _takingAll = true;
    try {
      await syncNow();
    } finally {
      _takingAll = false;
    }
    vlog.info('account', 'Took another device\'s copy from Lumen');
    return syncState.value.problem;
  }
}

/// Two parts of the account's settings to send, as one; null when neither has anything.
Map<String, Object?>? _joined(Map<String, Object?>? a, Map<String, Object?>? b) => a == null && b == null ? null : {...?a, ...?b};

/// This PC's keys for TMDB, MDBList and YouTube onto the account where it has none of its own, so they come
/// back after signing out, and to the phone and the TV, as the phone keeps them there (the owner's OK,
/// 2026-12-21; docs/SECURITY.md). Null when nothing is to go.
extension LumenKeysUp on LumenSync {
  Future<Map<String, Object?>?> _keysUp(Map prefs) async {
    final out = <String, Object?>{};
    for (final (to, from) in [('tmdb_key', tmdbKeyName), ('mdblist_key', mdbListKeyName), ('youtube_key', youtubeKeyName)]) {
      if ('${prefs[to] ?? ''}'.trim().isNotEmpty) continue;
      try {
        final mine = (await s.readSecret(from))?.trim() ?? '';
        if (mine.isNotEmpty) out[to] = mine;
      } on Object {
        // left out
      }
    }
    return out.isEmpty ? null : out;
  }
}

/// The lists on the account opened with the sync code used before the password's key (the owner, 2026-12-22), and
/// whether that worked, so they're locked again with the key.
extension LumenOldCode on LumenSync {
  Future<(String?, bool)> _withOldCode(Map locked) async {
    final old = (await s.readSecret(oldListCodeSecret))?.trim() ?? '';
    final plain = old.length < 6 ? null : await LumenSync._unlock(locked, old);
    return (plain, plain != null);
  }
}
