import 'package:http/http.dart' as http;

import '../addons/watch_release.dart';
import '../store.dart';
import 'addon_data.dart';
import 'catalog_data.dart';

/// Off in tests, which never reach the network. See test/flutter_test_config.dart.
bool watchReleaseOn = true;

/// Tests hand in a fake web client here. Null means the real one.
http.Client? watchReleaseHttp;

final _shared = http.Client();

// What TMDB said this run, by IMDb id. Kept in memory only, and a failure is
// not kept, so a later look can ask again.
final _kept = <String, Future<FilmRelease?>>{};
const _keptMost = 100;

/// Forgets every film's dates. For tests.
void forgetWatchReleases() => _kept.clear();

/// A film's cinema and streaming dates. See `addons/watch_release.dart`.
extension ReleaseData on Store {
  /// Film [imdb]'s dates, asked once a run. Null, never an error, with no
  /// key, no network, no match, or Vesper Catalog removed or turned off.
  Future<FilmRelease?> filmRelease(String imdb) {
    if (!watchReleaseOn || closed || !watchAddons(enabledOnly: true).any((a) => a.manifest.id == 'vesper.catalog')) return Future.value();
    final have = _kept.remove(imdb);
    if (have != null) return _kept[imdb] = have;
    final asking = _ask(imdb);
    _kept[imdb] = asking;
    while (_kept.length > _keptMost) {
      _kept.remove(_kept.keys.first);
    }
    return asking;
  }

  Future<FilmRelease?> _ask(String imdb) async {
    try {
      final c = await vesperCatalog(watchReleaseHttp ?? _shared);
      if (c != null) return await releaseFor(c, imdb);
    } catch (_) {
      // Nothing is said: the page simply shows no notice.
    }
    _kept.remove(imdb);
    return null;
  }
}
