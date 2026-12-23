import '../db.dart';
import '../sources/youtube.dart';
import '../store.dart';
import 'sports_data.dart' show sidesInOrder;

const youtubeKeyName = 'youtube-key';

// One search per game while Vesper is open: a search costs the owner's daily
// allowance, and a game's highlights do not change. A game with none yet is
// asked again after a while, since they go up some time after the final whistle.
final _found = <String, (int, List<String>)>{};
final _blocked = <String>{};
const _askAgainS = 15 * 60;

extension HighlightsData on Store {
  /// The saved key, or null. A keystore that cannot be read counts as no key.
  Future<String?> youtubeKey() async {
    try {
      final k = (await readSecret(youtubeKeyName))?.trim();
      return k == null || k.isEmpty ? null : k;
    } catch (_) {
      return null;
    }
  }

  /// The highlights video of game [g], or null when there is no key or none
  /// is up yet. Only the two team names, the kickoff time and the key are sent.
  Future<String?> matchHighlight(Row0 g) async => (await matchHighlights(g)).firstOrNull;

  /// Every video that may be game [g]'s highlights, best first, the ones that wouldn't play here left out.
  Future<List<String>> matchHighlights(Row0 g) async {
    final gameId = '${g['id']}';
    final had = _found[gameId];
    if (had != null && (had.$2.isNotEmpty || nowS() - had.$1 < _askAgainS)) return [for (final id in had.$2) if (!_blocked.contains(id)) id];
    final k = await youtubeKey();
    if (k == null) return const [];
    final yt = YoutubeClient(k);
    try {
      final (left, right) = sidesInOrder(g);
      final kickoff = DateTime.fromMillisecondsSinceEpoch(((g['start_at'] as int?) ?? 0) * 1000, isUtc: true);
      final ids = await yt.matchHighlights('${g[left] ?? ''}', '${g[right] ?? ''}', kickoff);
      _found[gameId] = (nowS(), ids);
      return [for (final id in ids) if (!_blocked.contains(id)) id];
    } on YoutubeFailure {
      return const [];
    } finally {
      yt.close();
    }
  }

  /// A video whose owner won't let it play outside YouTube: not offered again this run.
  void highlightBlocked(String id) => _blocked.add(id);

  /// Checks a key with YouTube, then keeps it in the keystore. The error text,
  /// if any, is safe to show.
  Future<String?> saveYoutubeKey(String key) async {
    final k = key.trim();
    if (k.isEmpty) return 'Paste your key first.';
    final yt = YoutubeClient(k);
    try {
      if (!await yt.checkKey()) return 'YouTube did not accept this key.';
    } on YoutubeFailure catch (e) {
      return e.message;
    } finally {
      yt.close();
    }
    await writeSecret(youtubeKeyName, k);
    _found.clear();
    changed();
    return null;
  }

  Future<void> removeYoutubeKey() async {
    await writeSecret(youtubeKeyName, null);
    _found.clear();
    changed();
  }
}
