import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../db.dart' show activeProfile;
import '../engine.dart';
import '../sources/stremio.dart';
import '../store.dart';
import 'tracking_data.dart';

/// Where a film or series from an addon was left, for Continue watching.
/// Kept in `addon_watch.json` in the support folder: titles and positions
/// only, never a stream's address.
class AddonWatched {
  const AddonWatched({required this.id, required this.type, required this.name, this.poster, this.videoId, this.season, this.episode, required this.position, required this.duration, required this.at, this.share});
  final String id;
  final String type;
  final String name;
  final String? poster;
  final String? videoId;
  final int? season;
  final int? episode;
  final int position;
  final int duration;
  final int at;

  /// How far in, from 0 to 1, when only that is known: a place read from
  /// Trakt, before this PC has played it and learned its length.
  final double? share;

  double get progress => duration <= 0 ? (share ?? 0).clamp(0, 1).toDouble() : (position / duration).clamp(0, 1).toDouble();

  Map<String, Object?> toJson() => {'id': id, 't': type, 'n': name, 'p': poster, 'v': videoId, 's': season, 'e': episode, 'pos': position, 'dur': duration, 'at': at, 'sh': ?share};
  static AddonWatched? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    return AddonWatched(id: j['id'] as String, type: '${j['t'] ?? 'movie'}', name: '${j['n'] ?? ''}', poster: j['p'] as String?, videoId: j['v'] as String?, season: j['s'] as int?, episode: j['e'] as int?, position: j['pos'] as int? ?? 0, duration: j['dur'] as int? ?? 0, at: j['at'] as int? ?? 0, share: (j['sh'] as num?)?.toDouble());
  }
}

// Past this share a title counts as seen and leaves Continue watching.
const _seen = 0.92;
const _most = 40;

List<AddonWatched>? _list;

// Each profile has its own Continue watching, My List and seen marks. The
// first profile keeps the files' first names, so nothing kept before is lost.
int? _listOf;
int? _libraryOf;
String _suffixFor(Store s) {
  final p = activeProfile(s.db);
  return p == 1 ? '' : '_$p';
}

extension AddonWatch on Store {
  File get _watchFile => File(p.join(supportDir, 'addon_watch${_suffixFor(this)}.json'));

  List<AddonWatched> _read() {
    final who = activeProfile(db);
    if (_list != null && _listOf == who) return _list!;
    _listOf = who;
    try {
      final j = jsonDecode(_watchFile.readAsStringSync());
      return _list = [for (final x in j is List ? j : const []) ?AddonWatched.fromJson(x)];
    } on Object {
      return _list = [];
    }
  }

  void _write() {
    try {
      _watchFile.writeAsStringSync(jsonEncode([for (final w in _list ?? const <AddonWatched>[]) w.toJson()]));
    } on Object {
      // A full disk only loses the place, never the stream.
    }
  }

  /// Unfinished titles of [kind], the last watched first.
  List<AddonWatched> continueWatching(String kind) => _read().where((w) => w.type == kind).toList()..sort((a, b) => b.at.compareTo(a.at));

  /// The title's entry, for the episode to resume on a series' page.
  AddonWatched? addonWatched(String id) => _read().where((w) => w.id == id).firstOrNull;

  /// Where to start [videoId] (or the film [id]) again, or null from the start.
  Duration? addonResumeAt(String id, String? videoId) {
    final w = addonWatched(id);
    if (w == null || w.videoId != videoId || w.position < 30) return null;
    return Duration(seconds: w.position);
  }

  /// Starts a title over next time: its place goes back to the beginning.
  void restartAddonWatched(String id) {
    final list = _read();
    final i = list.indexWhere((w) => w.id == id);
    if (i < 0) return;
    final w = list[i];
    list[i] = AddonWatched(id: w.id, type: w.type, name: w.name, poster: w.poster, videoId: w.videoId, season: w.season, episode: w.episode, position: 0, duration: w.duration, at: w.at);
    _write();
    changed();
  }

  void forgetAddonWatched(String id) {
    _read().removeWhere((w) => w.id == id);
    _write();
    changed();
  }

  /// Keeps [item]'s place in [e] every ten seconds while it plays it.
  void followAddonPlay(Engine e, Playable now, AddonItem item, String kind, AddonVideo? video) {
    var saved = DateTime.fromMillisecondsSinceEpoch(0);
    // A place read from Trakt has only a share, so it is found once the length is known.
    final from = addonWatched(item.id);
    var share = from != null && from.videoId == video?.id && from.position < 30 ? from.share : null;
    var told = false;
    var last = 0.0;
    void scrobble(String action) => traktScrobble(action, item.id, last * 100, season: video?.season, episode: video?.episode);
    StreamSubscription<Duration>? sub;
    StreamSubscription<bool>? playing;
    void end() {
      if (told) scrobble('stop');
      told = false;
      unawaited(sub?.cancel());
      unawaited(playing?.cancel());
    }

    playing = e.player.stream.playing.listen((on) {
      if (e.current != now) return end();
      if (on && !told) {
        told = true;
        scrobble('start');
      } else if (!on && told) {
        told = false;
        scrobble('pause');
      }
    });
    sub = e.player.stream.position.listen((pos) {
      if (e.current != now) return end();
      final dur = e.player.state.duration.inSeconds;
      if (dur > 0) last = pos.inSeconds / dur;
      if (share != null && dur > 0 && share! > 0.01 && share! < _seen) {
        unawaited(e.player.seek(Duration(seconds: (dur * share!).round())));
        share = null;
        return;
      }
      final t = DateTime.now();
      if (t.difference(saved).inSeconds < 10) return;
      saved = t;
      final list = _read()..removeWhere((w) => w.id == item.id);
      final done = dur > 0 && pos.inSeconds / dur >= _seen;
      if (done && !addonSeen(video?.id ?? item.id)) {
        _lib.seen.add(video?.id ?? item.id);
        _saveLibrary();
      }
      if (done && video == null) {
        _write();
        return;
      }
      list.insert(0, AddonWatched(id: item.id, type: kind, name: item.name, poster: item.poster, videoId: video?.id, season: video?.season, episode: video?.episode, position: pos.inSeconds, duration: dur, at: t.millisecondsSinceEpoch ~/ 1000));
      if (list.length > _most) list.removeRange(_most, list.length);
      _write();
    }, onDone: end);
  }

  /// What Trakt holds, read in: its watchlist becomes My List for IMDb titles
  /// (posters kept from here), its seen titles join the seen ones, and its
  /// unfinished ones join Continue watching unless this PC has a newer place.
  void mergeFromTrakt({required List<Listed> watchlist, required Set<String> seen, required List<AddonWatched> playback}) {
    final lib = _lib;
    final posters = {for (final x in lib.list) x.id: x.poster};
    final kept = lib.list.where((x) => !x.id.startsWith('tt')).toList();
    lib.list
      ..clear()
      ..addAll([for (final x in watchlist) (id: x.id, type: x.type, name: x.name, poster: posters[x.id])])
      ..addAll(kept);
    lib.seen.addAll(seen);
    final here = _read();
    for (final w in playback) {
      final mine = here.where((x) => x.id == w.id).firstOrNull;
      if (mine != null && mine.at >= w.at) continue;
      here
        ..removeWhere((x) => x.id == w.id)
        ..add(AddonWatched(id: w.id, type: w.type, name: w.name, poster: mine?.poster ?? posters[w.id], videoId: w.videoId, season: w.season, episode: w.episode, position: 0, duration: 0, at: w.at, share: w.share));
    }
    _write();
    _saveLibrary();
  }
}

/// A title saved to My List.
typedef Listed = ({String id, String type, String name, String? poster});

({List<Listed> list, Set<String> seen})? _library;

/// My List and what was marked as seen, in `addon_library.json` in the
/// support folder: ids, titles and poster links only.
extension AddonLibrary on Store {
  File get _libraryFile => File(p.join(supportDir, 'addon_library${_suffixFor(this)}.json'));

  ({List<Listed> list, Set<String> seen}) get _lib {
    final who = activeProfile(db);
    if (_library != null && _libraryOf == who) return _library!;
    _libraryOf = who;
    try {
      final j = jsonDecode(_libraryFile.readAsStringSync()) as Map;
      return _library = (
        list: [
          for (final x in j['l'] is List ? j['l'] as List : const [])
            if (x is Map && x['id'] is String) (id: x['id'] as String, type: '${x['t'] ?? 'movie'}', name: '${x['n'] ?? ''}', poster: x['p'] as String?),
        ],
        seen: {for (final x in j['s'] is List ? j['s'] as List : const []) if (x is String) x},
      );
    } on Object {
      return _library = (list: <Listed>[], seen: <String>{});
    }
  }

  void _saveLibrary() {
    final l = _lib;
    try {
      _libraryFile.writeAsStringSync(jsonEncode({
        'l': [for (final x in l.list) {'id': x.id, 't': x.type, 'n': x.name, 'p': x.poster}],
        's': l.seen.toList(),
      }));
    } on Object {
      // A full disk only loses the list.
    }
    changed();
  }

  /// My List for [kind], the last added first.
  List<Listed> myList(String kind) => _lib.list.where((x) => x.type == kind).toList();
  bool inMyList(String id) => _lib.list.any((x) => x.id == id);
  void setInMyList(AddonItem m, String kind, bool on) {
    _lib.list.removeWhere((x) => x.id == m.id);
    if (on) _lib.list.insert(0, (id: m.id, type: kind, name: m.name, poster: m.poster));
    _saveLibrary();
    traktWatchlist(m.id, kind, on);
  }

  bool addonSeen(String id) => _lib.seen.contains(id);

  /// Films marked seen, and series with any episode seen, by id.
  ({List<String> films, List<String> series}) seenTitles() {
    final films = <String>[], series = <String>{};
    for (final id in _lib.seen) {
      final parts = id.split(':');
      if (parts.length == 3) {
        series.add(parts.first);
      } else {
        films.add(id);
      }
    }
    return (films: films, series: series.toList());
  }

  /// Marks a film, or one episode by its video id, as seen; a seen film leaves Continue watching.
  void setAddonSeen(String id, bool on) {
    if (on) {
      _lib.seen.add(id);
      _read().removeWhere((w) => w.id == id && w.season == null);
      _write();
    } else {
      _lib.seen.remove(id);
    }
    _saveLibrary();
    traktHistory(id, on);
  }
}
