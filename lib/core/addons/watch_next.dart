import 'dart:convert';

import 'streams.dart';
import 'stremio.dart';

// The Movies & Shows player's sums: when Up next looks for and shows the next
// episode, which stream it plays, what to try after a failure, and chapters.
// Kept apart from the screen so they test without video.

/// From here on, the next episode's streams are looked up quietly, so Up next
/// has no wait.
const upNextFetchAt = 0.80;

/// When nothing says where the credits start, the Up next card shows this
/// close to the end. A share of the length would come minutes early on a long
/// episode and land in the last scene of a short one.
const upNextLeft = Duration(seconds: 30);

/// From here on a stop counts as seen to the end.
const seenAt = 0.92;

enum UpNext { wait, fetch, show }

final _credits = RegExp(r'credit|outro|ending|\bend\b', caseSensitive: false);

/// A chapter named like the end credits.
bool isCredits(String? chapter) => chapter != null && _credits.hasMatch(chapter);

/// What Up next does at [position] of [length]. The card shows when the end
/// credits start, from a chapter named so or [creditsAt] from the skip-times
/// list, and otherwise [upNextLeft] before the end. Credits in the first half
/// are opening credits.
UpNext upNextAt(Duration position, Duration length, {String? chapter, Duration? creditsAt}) {
  if (length <= Duration.zero) return UpNext.wait;
  final f = position.inMilliseconds / length.inMilliseconds;
  final late = f >= 0.5;
  if (late && isCredits(chapter)) return UpNext.show;
  if (creditsAt != null && creditsAt * 2 >= length && position >= creditsAt) return UpNext.show;
  if (length - position <= upNextLeft) return UpNext.show;
  return f >= upNextFetchAt ? UpNext.fetch : UpNext.wait;
}

/// Where a stop at [position] of [length] is kept. In the end credits or near
/// the end, the film or episode counts as seen to the end, so it is marked
/// watched and the show moves on to the next one.
int keptAt(Duration position, Duration length, {String? chapter}) {
  if (length <= Duration.zero) return position.inMilliseconds;
  final f = position.inMilliseconds / length.inMilliseconds;
  return f >= seenAt || (f >= 0.5 && isCredits(chapter)) ? length.inMilliseconds : position.inMilliseconds;
}

/// The Up next card's second line. [same] is null while no stream is picked.
String upNextLine({required bool? same, required Duration left, bool loading = false}) {
  if (same == null) return loading ? 'Finding a stream' : 'Pick a stream when it ends';
  final s = left.inSeconds;
  final when = s <= 0 ? 'starting now' : (s < 60 ? 'starts in ${s}s' : 'starts in ${(s / 60).ceil()} min');
  return '${same ? 'Same source' : 'Best stream'}, $when';
}

/// A plain day, as most addons send an air date (midnight in London), counts
/// as out from this hour of that day, about when a new episode reaches the
/// streaming services. Midnight would be the evening before in the US.
const airDayFrom = Duration(hours: 20);

/// When [v] counts as out, or null when it has no date.
DateTime? outAt(MetaVideo v) {
  final d = DateTime.tryParse(v.released ?? '')?.toUtc();
  if (d == null) return null;
  return d.hour == 0 && d.minute == 0 && d.second == 0 ? d.add(airDayFrom) : d;
}

/// Whether [v] of [videos] is out at [now]. A dated one is once its day comes.
/// One with no date is when a later episode is out, as in an old show missing
/// a date, and never after the last one out: that is a place kept for a
/// season not made yet. A list with no dates at all is taken as all out.
bool isOut(List<MetaVideo> videos, MetaVideo v, DateTime now) {
  if (outAt(v) case final d?) return !d.isAfter(now);
  final i = videos.indexOf(v);
  var dated = false;
  for (final (j, o) in videos.indexed) {
    final at = outAt(o);
    if (at == null) continue;
    dated = true;
    if (j > i && (o.season ?? 0) > 0 && !at.isAfter(now)) return true;
  }
  return !dated;
}

/// The ids of [videos] that are out at [now], by [isOut].
Set<String> outVideos(List<MetaVideo> videos, DateTime now) {
  var later = false;
  var dated = false;
  final out = <String>{};
  for (final v in videos.reversed) {
    final at = outAt(v);
    if (at != null) dated = true;
    final real = (v.season ?? 0) > 0;
    if (at != null ? !at.isAfter(now) : later) out.add(v.id);
    if (real && at != null && !at.isAfter(now)) later = true;
  }
  return dated ? out : {for (final v in videos) v.id};
}

/// The episode after [currentId], in the meta's order. Specials sort last, so
/// the last real episode is never followed by one. A video with no season has
/// no known place, so it is never next and has no next.
MetaVideo? nextVideo(List<MetaVideo> videos, String currentId, {DateTime? at}) {
  final i = videos.indexWhere((v) => v.id == currentId);
  if (i < 0 || i + 1 >= videos.length) return null;
  final now = videos[i];
  final next = videos[i + 1];
  if (now.season == null || next.season == null) return null;
  if (now.season != 0 && next.season == 0) return null;
  // An episode not out yet is never next.
  if (!isOut(videos, next, at ?? DateTime.now().toUtc())) return null;
  return next;
}

/// The episode before [currentId], in the meta's order. Specials sort last, so
/// a real episode never goes back to one, and a special only to another.
MetaVideo? previousVideo(List<MetaVideo> videos, String currentId) {
  final i = videos.indexWhere((v) => v.id == currentId);
  if (i <= 0) return null;
  final now = videos[i];
  final before = videos[i - 1];
  if (now.season == null || before.season == null) return null;
  if ((now.season == 0) != (before.season == 0)) return null;
  return before;
}

/// The next episode's stream: the same release as [now] when there is one,
/// else the best ready one. The flag says whether it is the same source.
(WatchStream, bool)? pickNext(WatchStream now, List<WatchStream> next) {
  final same =
      StreamPick.of(now).find(next) ??
      (now.releaseGroup == null ? null : next.where((s) => s.playable && s.addonId == now.addonId && s.releaseGroup == now.releaseGroup && s.quality == now.quality).firstOrNull);
  if (same != null) return (same, true);
  final best = bestStream(next);
  return best == null ? null : (best, false);
}

bool _sameStream(WatchStream a, WatchStream b) => identical(a, b) || (a.url != null && a.url == b.url);

/// After a failure: the best ranked stream that can play and was not [tried].
WatchStream? nextRanked(List<WatchStream> ranked, Iterable<WatchStream> tried) => ranked.where((s) => s.playable && !tried.any((t) => _sameStream(s, t))).firstOrNull;

/// One chapter of a file.
class WatchChapter {
  const WatchChapter(this.title, this.start);
  final String title;
  final Duration start;
}

/// mpv's chapter-list, which it gives as JSON. Anything unreadable is none.
List<WatchChapter> parseChapters(String? json) {
  if (json == null || json.trim().isEmpty) return const [];
  try {
    final list = jsonDecode(json);
    if (list is! List) return const [];
    return [
      for (final (i, c) in list.indexed)
        if (c is Map && c['time'] is num)
          WatchChapter(
            c['title'] is String && (c['title'] as String).trim().isNotEmpty ? (c['title'] as String).trim() : 'Chapter ${i + 1}',
            Duration(milliseconds: ((c['time'] as num) * 1000).round()),
          ),
    ]..sort((a, b) => a.start.compareTo(b.start));
  } catch (_) {
    return const [];
  }
}

/// The chapter playing at [position].
WatchChapter? chapterAt(List<WatchChapter> chapters, Duration position) {
  WatchChapter? at;
  for (final c in chapters) {
    if (c.start > position) break;
    at = c;
  }
  return at;
}

/// How far one press of a held seek key goes, by how many repeats it has sent.
Duration holdSeek(int held) => Duration(seconds: held < 6 ? 10 : (held < 14 ? 20 : (held < 24 ? 30 : 60)));

/// "4K", "1080p", "SD".
String qualityName(int q) => q >= 2160 ? '4K' : (q <= 480 ? 'SD' : '${q}p');

/// The quiet line under the title: "4K HDR · Duck Streams". Never the link.
String streamLine(WatchStream s) {
  final look = [if (s.quality != null) qualityName(s.quality!), if (s.hdr) 'HDR'].join(' ');
  return [if (look.isNotEmpty) look, s.addonName].join(' · ');
}
