import 'package:http/http.dart' as http;

import '../addons/stremio.dart' show CastMember;
import '../addons/watch_cast.dart';
import '../store.dart';
import 'addon_data.dart';
import 'catalog_data.dart';
import 'profile_data.dart';

/// Tests hand in a fake web client here. Null means the real one.
http.Client? watchCastHttp;

final _shared = http.Client();

// What TMDB said this run, by video id, newest last. Kept in memory only, and
// a failure is not kept, so the next player to open can ask again.
final _kept = <String, Future<List<CastMember>>>{};
const _keptMost = 60;

/// Forgets who was in what. For tests.
void forgetWatchCast() => _kept.clear();

/// Who is in the episode or film playing. See `addons/watch_cast.dart`.
extension CastData on Store {
  /// The people in film or episode [videoId], asked once a run. Empty, and
  /// never an error, with no key, no network, no match, a Kids profile, or
  /// Vesper Catalog removed or turned off in this profile's addons.
  Future<List<CastMember>> watchCast({required bool film, required String videoId}) {
    if (!watchCastOn || closed || kidsMode || !watchAddons(enabledOnly: true).any((a) => a.manifest.id == 'vesper.catalog')) return Future.value(const []);
    final have = _kept.remove(videoId);
    if (have != null) return _kept[videoId] = have;
    final asking = _ask(film, videoId);
    _kept[videoId] = asking;
    while (_kept.length > _keptMost) {
      _kept.remove(_kept.keys.first);
    }
    return asking;
  }

  Future<List<CastMember>> _ask(bool film, String videoId) async {
    try {
      final c = await vesperCatalog(watchCastHttp ?? _shared);
      if (c != null) return await castFor(c, film: film, videoId: videoId);
    } catch (_) {
      // Nothing is said: the pause screen simply shows no one.
    }
    _kept.remove(videoId);
    return const [];
  }
}
