import '../../core/addons/watch_next.dart' show outVideos;
import '../../core/addons/stremio.dart';
import '../../core/data/watch_progress_data.dart';
import '../../core/store.dart';

export '../../core/data/watch_progress_data.dart' show episodeCode;

String _short(MetaVideo v) => v.season == null || v.episode == null ? '' : ' S${v.season}E${v.episode}';

/// A title's own page.
String watchTitlePath(String type, String id) => '/watch/title/${Uri.encodeComponent(type)}/${Uri.encodeComponent(id)}';

/// Where the streams for one film or episode are picked.
String watchStreamsPath(String type, String id, {String? videoId}) {
  final at = '/watch/streams/${Uri.encodeComponent(type)}/${Uri.encodeComponent(id)}';
  return videoId == null || videoId == id ? at : '$at?video=${Uri.encodeQueryComponent(videoId)}';
}

/// What a title page's Play starts, and what it says: the place someone
/// stopped, or the first unwatched episode after a finished one, or else the
/// first episode not yet watched. [watched] are the finished episodes.
({String? videoId, String label}) nextToWatch(Meta m, WatchProgress? newest, {Set<String> watched = const {}}) {
  final eps = m.videos;
  if (m.type == 'movie' || eps.isEmpty) return (videoId: null, label: newest != null && !newest.done ? 'Resume' : 'Play');
  if (newest != null) {
    final i = eps.indexWhere((v) => v.id == newest.videoId);
    if (!newest.done) return (videoId: newest.videoId, label: 'Resume${i < 0 ? '' : _short(eps[i])}');
    // The same rule as Up next: specials and videos with no season are never next.
    final after = i < 0 ? null : nextUnwatched(eps, eps[i].id, {...watched, newest.videoId});
    if (after != null) return (videoId: after.id, label: 'Play${_short(after)}');
    final out = outVideos(eps, DateTime.now().toUtc());
    final left = eps.where((v) => (v.season ?? 0) > 0 && v.id != newest.videoId && !watched.contains(v.id) && out.contains(v.id)).firstOrNull;
    if (left != null) return (videoId: left.id, label: 'Play${_short(left)}');
  }
  return (videoId: eps.first.id, label: 'Play');
}

/// [nextToWatch] for [m], from this profile's own places and finished episodes.
({String? videoId, String label}) watchNextFor(Store s, Meta m) => nextToWatch(m, s.watchProgress(m.type, m.id), watched: s.watchedVideos(m.type, m.id));

/// What "Mark watched up to here" marks: every episode with a season before
/// [v] in the show's order, specials aside, then [v] itself.
List<MetaVideo> episodesUpTo(List<MetaVideo> eps, MetaVideo v) {
  final i = eps.indexWhere((e) => e.id == v.id);
  if (i < 0) return [v];
  return [
    for (final e in eps.take(i))
      if ((e.season ?? 0) > 0) e,
    v,
  ];
}

/// Marks [eps] of [m] watched. They become the newest place, so Continue
/// watching moves past them, unless the newest place sits later in the show.
/// Specials sort last but are never next, so they never move it either.
void markEpisodesWatched(Store s, Meta m, List<MetaVideo> eps) {
  if (eps.isEmpty) return;
  final newest = s.watchProgress(m.type, m.id);
  final order = {for (final (i, v) in m.videos.indexed) v.id: i};
  final specials = eps.every((v) => (v.season ?? 0) == 0);
  final later = newest != null && (specials || (order[newest.videoId] ?? -1) > (order[eps.last.id] ?? -1));
  s.markWatched(m, [for (final v in eps) (v.id, episodeCode(v))], before: later ? newest.at : null);
}

/// "23:10", or "1:05:00" past an hour.
String clockText(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(d.inMinutes)}:${two(s)}';
}

/// "42m left", "1h 5m left".
String leftText(Duration d) {
  final m = (d.inSeconds / 60).ceil();
  if (m < 1) return 'Almost done';
  if (m < 60) return '${m}m left';
  return m % 60 == 0 ? '${m ~/ 60}h left' : '${m ~/ 60}h ${m % 60}m left';
}
