import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;

import '../addons/stremio.dart';
import '../addons/watch_filler.dart';
import '../store.dart';

/// Off in tests, which never reach the network. See test/flutter_test_config.dart.
bool watchFillerOn = true;

/// Tests hand in a fake web client here. Null means the real one.
http.Client? watchFillerHttp;

final _shared = http.Client();
const _wait = Duration(seconds: 10);
const _readAwayAt = 100 * 1024;

// What the list said this run. Kept in memory only, and a failure is not
// kept, so a later look can ask again.
Future<Map<String, String>>? _index;
final _shows = <String, Future<Map<String, FillerKind>>>{};
const _showsKept = 30;

/// Forgets the list. For tests.
void forgetWatchFiller() {
  _index = null;
  _shows.clear();
}

/// Filler episodes of anime. See `addons/watch_filler.dart`.
extension FillerData on Store {
  /// Which of [m]'s episodes are filler, by video id, asked once a run. Empty,
  /// never an error, for a show that is not anime, one the list does not
  /// have, one whose episodes do not line up with it, or with no network.
  Future<Map<String, FillerKind>> watchFiller(Meta m) {
    if (!watchFillerOn || closed || !looksLikeAnime(m) || m.videos.isEmpty) return Future.value(const {});
    final key = '${m.id} ${m.videos.length}';
    final have = _shows.remove(key);
    if (have != null) return _shows[key] = have;
    final asking = _ask(m, key);
    _shows[key] = asking;
    while (_shows.length > _showsKept) {
      _shows.remove(_shows.keys.first);
    }
    return asking;
  }

  Future<Map<String, FillerKind>> _ask(Meta m, String key) async {
    try {
      final Map<String, String> index;
      try {
        index = await (_index ??= _read('/shows').then(parseFillerIndex));
      } catch (_) {
        _index = null;
        rethrow;
      }
      final slug = fillerSlugFor(index, m.name);
      if (slug == null) return const {};
      final html = await _read('/shows/$slug');
      final rows = html.length > _readAwayAt ? await Isolate.run(() => parseFillerShow(html)) : parseFillerShow(html);
      return matchFiller(m.videos, rows);
    } catch (_) {
      // Nothing is said: the episodes simply carry no tags.
      _shows.remove(key);
      return const {};
    }
  }

  Future<String> _read(String path) async {
    final res = await (watchFillerHttp ?? _shared).get(Uri.parse('$fillerSite$path'), headers: const {'Accept': 'text/html'}).timeout(_wait);
    if (res.statusCode != 200) throw const FormatException('no page');
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }
}
