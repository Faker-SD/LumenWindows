import 'dart:async';
import 'dart:convert';

import '../addons/streams.dart';
import '../addons/stremio.dart';
import '../addons/watch_next.dart' show nextVideo, outAt;
import '../addons/watch_rows.dart';
import '../db.dart';
import '../store.dart';
import '../sync/film_hold.dart' show placeUnsent;
import 'addon_data.dart' show AddonData, holdsAddonLink;
import 'profile_data.dart';

/// Below this, a start is not worth coming back to.
const watchKeepFrom = Duration(seconds: 30);

/// How many seconds in a title goes on Continue watching: Movies & Shows'
/// Playback settings, 30 unless chosen (the owner's call, 2026-11-09).
const watchKeepFromPref = 'watch.keep_from';
const watchKeepFromChoices = {10: '10 s', 30: '30 s', 60: '1 min', 120: '2 min', 300: '5 min'};

/// From here on a film or episode counts as finished.
const watchDoneAt = 0.92;

/// How often a finished show's details are read again, for a new episode.
const upNextRecheck = Duration(hours: 6);

/// Where someone stopped in one film or episode of Movies & Shows.
class WatchProgress {
  const WatchProgress({required this.type, required this.id, required this.videoId, required this.posMs, required this.lenMs, required this.name, this.poster, this.background, this.label, this.pick, required this.at, this.upNext = false, this.newEpisode = false});
  final String type;
  final String id;

  /// The episode's id, or the film's own id.
  final String videoId;
  final int posMs;
  final int lenMs;
  final String name;
  final String? poster;
  final String? background;

  /// Such as "S1 · E3", for an episode.
  final String? label;

  /// The stream chosen, without its link.
  final StreamPick? pick;
  final int at;

  /// A show's next episode, standing in for the finished one before it.
  final bool upNext;

  /// [upNext] came out after the episode before it was watched.
  final bool newEpisode;

  double get fraction => lenMs <= 0 ? 0 : (posMs / lenMs).clamp(0.0, 1.0);
  bool get done => fraction >= watchDoneAt;
  Duration get left => Duration(milliseconds: (lenMs - posMs).clamp(0, lenMs));
}

/// "S1 · E3", for an episode that says its season and number.
String? episodeCode(MetaVideo v) => v.season == null || v.episode == null ? null : 'S${v.season} · E${v.episode}';

/// The first episode after [afterId] that is not in [watched], by the same rule
/// as Up next: specials and videos with no season are never next.
MetaVideo? nextUnwatched(List<MetaVideo> videos, String afterId, Set<String> watched, {DateTime? at}) {
  var v = nextVideo(videos, afterId, at: at);
  while (v != null && watched.contains(v.id)) {
    v = nextVideo(videos, v.id, at: at);
  }
  return v;
}

WatchProgress _row(Row0 r) {
  StreamPick? pick;
  final raw = r['pick'] as String?;
  if (raw != null) {
    try {
      pick = StreamPick.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
    } catch (_) {}
  }
  return WatchProgress(
    type: r['type'] as String,
    id: r['id'] as String,
    videoId: r['video_id'] as String,
    posMs: r['pos_ms'] as int,
    lenMs: r['len_ms'] as int,
    name: r['name'] as String,
    poster: r['poster'] as String?,
    background: r['background'] as String?,
    label: '${r['label'] ?? ''}'.isEmpty ? null : r['label'] as String?, // the TV writes a film's as ''
    pick: pick,
    at: r['at'] as int,
  );
}

// A mark by hand is a place at its very end. Its length is a nominal minute.
const _markLen = 60000;
const _doneSql = 'pos_ms >= len_ms * $watchDoneAt';

// Shows whose next episode is being worked out, so each is asked once at a time,
// and when each was last asked, so a failing addon is not asked on every look.
final _asking = Expando<Map<String, Future<void>>>();
final _askedAt = Expando<Map<String, int>>();
const _askAgain = Duration(minutes: 10);

int _nowMs() => DateTime.now().millisecondsSinceEpoch;

extension WatchProgressData on Store {
  /// Keeps where [videoId] of [meta] stopped. Less than a minute in is not kept.
  void saveWatchProgress({required MetaPreview meta, required String videoId, required int posMs, required int lenMs, StreamPick? pick, String? label}) {
    final from = int.tryParse(watchPref(watchKeepFromPref) ?? '') ?? watchKeepFrom.inSeconds;
    if (kidsMode || posMs < from * 1000 || lenMs <= 0) return;
    // not a film or a series (a live event or channel from an addon), or from an addon kept out of it
    // (the owner, 2026-12-04, as on the phone and the TV)
    if (!const {'movie', 'series', 'anime'}.contains(meta.type)) return;
    if (pick != null && noResumeIds().contains(pick.addonId)) return;
    db.execute(
      'INSERT OR REPLACE INTO me.watch_progress (type, id, video_id, pos_ms, len_ms, name, poster, background, label, pick, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      // Artwork that carries an addon's own address, key and all, is left out.
      [meta.type, meta.id, videoId, posMs, lenMs, meta.name, _art(meta.poster), _art(meta.background), label, pick == null ? null : jsonEncode(pick.toJson()), _nowMs()],
    );
    placeUnsent = true;
  }

  /// Where [videoId] stopped, or with no [videoId] the title's newest.
  WatchProgress? watchProgress(String type, String id, {String? videoId}) {
    final r = videoId == null
        ? sql('SELECT * FROM me.watch_progress WHERE type = ? AND id = ? ORDER BY at DESC LIMIT 1', [type, id]).firstOrNull
        : sql('SELECT * FROM me.watch_progress WHERE type = ? AND id = ? AND video_id = ?', [type, id, videoId]).firstOrNull;
    return r == null ? null : _row(r);
  }

  /// Marks [videos] of [meta] watched, each with its label, in order, so the
  /// last is the newest. With [before], they are stamped just before it, so a
  /// newer place stays the one Continue watching shows. Kids keep none.
  void markWatched(MetaPreview meta, List<(String, String?)> videos, {int? before}) {
    if (kidsMode || videos.isEmpty) return;
    final end = before == null ? _nowMs() : before - 1;
    for (final (i, (video, label)) in videos.indexed) {
      db.execute(
        'INSERT OR REPLACE INTO me.watch_progress (type, id, video_id, pos_ms, len_ms, name, poster, background, label, pick, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?)',
        [meta.type, meta.id, video, _markLen, _markLen, meta.name, _art(meta.poster), _art(meta.background), label, end - (videos.length - 1 - i)],
      );
    }
    changed();
  }

  /// Forgets [videos] of a title: never started, as far as Vesper knows.
  void markUnwatched(String type, String id, Iterable<String> videos) {
    for (final v in videos) {
      db.execute('DELETE FROM me.watch_progress WHERE type = ? AND id = ? AND video_id = ?', [type, id, v]);
    }
    changed();
  }

  /// The films or episodes of a title that are finished.
  Set<String> watchedVideos(String type, String id) => {
    for (final r in sql('SELECT video_id FROM me.watch_progress WHERE type = ? AND id = ? AND $_doneSql', [type, id])) r['video_id'] as String,
  };

  /// Each title's newest finished film or episode, newest first.
  List<WatchProgress> watchHistory({int limit = 500}) {
    if (kidsMode) return const [];
    final rows = sql(
      'SELECT * FROM me.watch_progress w WHERE $_doneSql AND at = (SELECT MAX(at) FROM me.watch_progress x WHERE x.type = w.type AND x.id = w.id AND x.pos_ms >= x.len_ms * $watchDoneAt) ORDER BY at DESC LIMIT ?',
      [limit],
    );
    return [for (final r in rows) _row(r)];
  }

  /// Each title's newest place, newest first. A finished film leaves; a
  /// finished episode is replaced by the show's next one, at its start, once
  /// the show's details have been read. Reading them starts here by itself.
  List<WatchProgress> continueWatching({int limit = 20, bool ask = true}) {
    if (kidsMode) return const [];
    final (list, todo) = _continue(limit);
    if (ask && todo.isNotEmpty) unawaited(_settle(todo));
    return list;
  }

  /// Works out the next episode of every finished show on Continue watching,
  /// and waits for it.
  Future<void> settleUpNext({int limit = 20}) async {
    if (kidsMode) return;
    await _settle(_continue(limit).$2, force: true);
  }

  /// The same for every show ever watched, a few at a time: the Library says which were seen to their end.
  Future<void> settleAll({bool Function()? stop}) async {
    if (kidsMode) return;
    final todo = _continue(500).$2;
    for (var i = 0; i < todo.length; i += 6) {
      if (closed || (stop?.call() ?? false)) return;
      await _settle(todo.skip(i).take(6).toList());
    }
    // a film watched on another device came with no name or poster
    final bare = [for (final r in sql("SELECT id, MAX(at) at FROM me.watch_progress WHERE type = 'movie' AND name = '' GROUP BY id ORDER BY at DESC LIMIT 200")) r['id'] as String].where(RegExp(r'^(tt\d+|tmdb:\d+)$').hasMatch).toList();
    for (var i = 0; i < bare.length; i += 6) {
      if (closed || (stop?.call() ?? false)) return;
      await Future.wait([
        for (final id in bare.skip(i).take(6))
          () async {
            final m = await loadMeta('movie', id);
            if (m == null || closed) return;
            db.execute("UPDATE me.watch_progress SET name = ?, poster = COALESCE(poster, ?) WHERE type = 'movie' AND id = ? AND name = ''", [m.name, _art(m.poster), id]);
          }(),
      ]);
      if (!closed) changed();
    }
  }

  (List<WatchProgress>, List<WatchProgress>) _continue(int limit) {
    final rows = sql('SELECT * FROM me.watch_progress w WHERE at = (SELECT MAX(at) FROM me.watch_progress x WHERE x.type = w.type AND x.id = w.id) ORDER BY at DESC LIMIT ?', [limit * 2]);
    final now = _nowMs();
    final out = <WatchProgress>[];
    final ask = <WatchProgress>[];
    for (final w in rows.map(_row)) {
      if (!w.done) {
        out.add(w);
        continue;
      }
      if (w.type == 'movie') continue;
      final n = sql('SELECT * FROM me.watch_up_next WHERE type = ? AND id = ?', [w.type, w.id]).firstOrNull;
      final same = n != null && n['after_id'] == w.videoId;
      if (same && n['hidden'] == 1) continue;
      if (!same || now - (n['checked_at'] as int) >= upNextRecheck.inMilliseconds) ask.add(w);
      if (!same) continue;
      final video = n['video_id'] as String?;
      final released = n['released'] as int?;
      if (video == null || (released != null && released > now)) continue;
      out.add(WatchProgress(type: w.type, id: w.id, videoId: video, posMs: 0, lenMs: 0, name: w.name, poster: w.poster, background: w.background, label: n['label'] as String?, at: w.at, upNext: true, newEpisode: released != null && released > w.at));
    }
    return (out.take(limit).toList(), ask);
  }

  Future<void> _settle(List<WatchProgress> done, {bool force = false}) {
    final asking = _asking[this] ??= {};
    final askedAt = _askedAt[this] ??= {};
    final now = _nowMs();
    return Future.wait([
      for (final w in done)
        if (asking['${w.type}/${w.id}'] case final f?)
          f
        else if (force || now - (askedAt['${w.type}/${w.id}/${w.videoId}'] ?? 0) >= _askAgain.inMilliseconds)
          asking['${w.type}/${w.id}'] = () async {
            askedAt['${w.type}/${w.id}/${w.videoId}'] = now;
            try {
              await _settleOne(w);
            } finally {
              asking.remove('${w.type}/${w.id}');
            }
          }(),
    ]);
  }

  Future<void> _settleOne(WatchProgress w) async {
    final me = activeProfile(db);
    void put(Meta m) {
      if (closed || activeProfile(db) != me) return;
      // a show watched on another device came with no name or poster (core/sync/lumen_seen.dart): its own now
      db.execute("UPDATE me.watch_progress SET name = ?, poster = COALESCE(poster, ?) WHERE type = ? AND id = ? AND name = ''", [m.name, m.poster, w.type, w.id]);
      // A dated episode still to come is kept, so it shows the moment it is out;
      // one with no date after the last aired is a placeholder and is not.
      final next = nextUnwatched(m.videos, w.videoId, watchedVideos(w.type, w.id), at: DateTime.utc(9999));
      db.execute(
        'INSERT OR REPLACE INTO me.watch_up_next (type, id, after_id, video_id, label, released, checked_at, hidden) VALUES (?, ?, ?, ?, ?, ?, ?, 0)',
        [w.type, w.id, w.videoId, next?.id, next == null ? null : episodeCode(next), next == null ? null : outAt(next)?.millisecondsSinceEpoch, _nowMs()],
      );
      changed();
    }

    final m = await loadMeta(w.type, w.id, onFresh: put);
    if (m != null) put(m);
  }

  /// Takes a title off Continue watching. A place part way through is
  /// forgotten; finished episodes keep their marks, and the show comes back
  /// when another episode is finished.
  void forgetWatchProgress(String type, String id) {
    db.execute('DELETE FROM me.watch_progress WHERE type = ? AND id = ? AND NOT ($_doneSql)', [type, id]);
    final newest = watchProgress(type, id);
    if (newest == null) {
      db.execute('DELETE FROM me.watch_up_next WHERE type = ? AND id = ?', [type, id]);
    } else {
      db.execute('INSERT OR REPLACE INTO me.watch_up_next (type, id, after_id, checked_at, hidden) VALUES (?, ?, ?, ?, 1)', [type, id, newest.videoId, _nowMs()]);
    }
    changed();
  }
}

String? _art(String? url) => holdsAddonLink(url) ? null : url;
