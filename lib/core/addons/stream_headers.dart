import 'package:media_kit/media_kit.dart' show NativePlayer;

import '../data/player_prefs.dart' show resumeOptions;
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

class _Asks {
  String fields = '';
  bool game = false, plain = false;
}

final _now = Expando<_Asks>('addon stream');

/// [n] sends what [url]'s server must be told, from its next opening on, and to every address that one leads to.
///
/// [game]: opened as the phone opens it, without the options that pick a dropped connection up again
/// ([resumeOptions]). A game comes as a list read again every few seconds over one kept connection; when the server
/// had closed it in between, those options spoiled the next reading of the list, and the game ended by itself at
/// about 25 s on every source (the owner, 2026-12-27, report 13; the same here against a server that does that).
/// The engine still opens it again if it ends.
Future<void> sendHeaders(NativePlayer? n, String url, {bool game = false}) async {
  if (n == null) return;
  final fields = headerFields(headersFor(url));
  var a = _now[n];
  if (a == null) {
    if (fields.isEmpty && !game) return;
    final now = a = _now[n] = _Asks();
    // at each opening: the player library empties the headers as the stream before closes, and the engine sets its
    // own options before this
    n.onLoadHooks.add(() async {
      if (now.fields.isNotEmpty) await n.setProperty('http-header-fields', now.fields);
      if (now.game != now.plain || now.game) {
        now.plain = now.game;
        await n.setProperty('stream-lavf-o', now.game ? '' : resumeOptions);
      }
    });
  }
  a.fields = fields;
  a.game = game;
  await n.setProperty('http-header-fields', fields);
}

/// Plays an addon's stream with what its server must be told.
Future<void> playAddon(Engine e, Playable p, {Duration? from, bool fresh = false}) async {
  try {
    await sendHeaders(e.player.mpv, p.url, game: p.live);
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
