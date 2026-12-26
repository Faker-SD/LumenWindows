part of 'lumen_sync.dart';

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
    final plain = old.length < 6 ? null : await LumenLists._unlock(locked, old);
    return (plain, plain != null);
  }
}
