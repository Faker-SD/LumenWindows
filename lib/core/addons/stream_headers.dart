import 'package:media_kit/media_kit.dart' show NativePlayer;

import '../engine.dart';
import '../store.dart' show Playable;
import 'streams.dart';

// What an addon says its stream's server must be told: which app and which page is asking ("User-Agent",
// "Referer"). The phone and the TV send it; the PC's player didn't, so some never opened and others played what
// they had in hand and stopped (the owner, 2026-12-27: Sports Streams, always at the same second). In memory only,
// by the stream's address, never kept or logged: both can hold a key.

final _asked = <String, Map<String, String>>{};
const _most = 4000;

/// Keeps what [found] ask for, for when one of them plays.
void rememberHeaders(Iterable<WatchStream> found) {
  for (final s in found) {
    final url = s.url;
    if (url == null || s.headers.isEmpty) continue;
    _asked.remove(url);
    _asked[url] = s.headers;
  }
  while (_asked.length > _most) {
    _asked.remove(_asked.keys.first);
  }
}

Map<String, String> headersFor(String url) => _asked[url] ?? const {};

/// As mpv takes them in one line: split on commas, so a value's own (every browser's name has one, "KHTML, like
/// Gecko") is marked.
String headerFields(Map<String, String> headers) => [
  for (final h in headers.entries)
    if (!RegExp('[\r\n]').hasMatch('${h.key}${h.value}')) '${h.key}: ${h.value}'.replaceAll(r'\', r'\\').replaceAll(',', r'\,'),
].join(',');

final _now = Expando<String>('headers');

/// [n] sends what [url]'s server must be told, from its next opening on, and to every address that one leads to.
Future<void> sendHeaders(NativePlayer? n, String url) async {
  if (n == null) return;
  final fields = headerFields(headersFor(url));
  if (_now[n] == null) {
    if (fields.isEmpty) return;
    // the player library empties them as the stream before closes, so they are given again at each opening
    n.onLoadHooks.add(() async {
      final f = _now[n] ?? '';
      if (f.isNotEmpty) await n.setProperty('http-header-fields', f);
    });
  }
  _now[n] = fields;
  await n.setProperty('http-header-fields', fields);
}

/// Plays an addon's stream with what its server must be told.
Future<void> playAddon(Engine e, Playable p, {Duration? from, bool fresh = false}) async {
  try {
    await sendHeaders(e.player.mpv, p.url);
  } on Object {
    // It opens without them, as before.
  }
  await e.play(p, from: from, fresh: fresh);
}

/// A game's stream that keeps ending: the same one again once, then another.
class ShortEnds {
  DateTime? _from;
  int _n = 0;

  void began(DateTime now) => _from = now;

  /// It ended; true when another should be tried.
  bool ended(DateTime now) {
    final from = _from;
    _n = from != null && now.difference(from) > const Duration(minutes: 2) ? 1 : _n + 1;
    _from = now;
    if (_n < 2) return false;
    _n = 0;
    return true;
  }
}
