import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../log.dart';
import 'watch_next.dart' show WatchChapter;
import 'watch_playing.dart';

// Skip times from IntroDB, a free shared list of where intros, recaps and
// credits sit in each episode and film (https://introdb.app/docs). Reads need
// no key or account. Vesper sends only the title's IMDb id and, for an
// episode, its season and number; nothing about the person. Added 2026-11-05
// at the owner's request. See docs/SECURITY.md and ADR 0016.

const skipTimesHost = 'api.introdb.app';
const _wait = Duration(seconds: 4);

/// Tests hand in a fake web client here. Null means the real one.
http.Client? skipTimesHttp;

/// Off in tests, so a test asks only when it means to.
bool skipTimesOn = true;

final _shared = http.Client();

/// What the skip-times list knows of one episode or film.
class SkipTimes {
  const SkipTimes(this.spots, {this.introKnown = false, this.postCredits = false});

  /// Intro, recap and credits, in the list's own seconds.
  final List<SkipSpot> spots;

  /// A scene after the credits, so Up next waits for the very end.
  final bool postCredits;

  /// Where the end credits start, for Up next. Null when there is a scene
  /// after them, or the list does not know.
  Duration? get creditsAt => postCredits ? null : spots.where((s) => s.kind == SkipKind.credits).firstOrNull?.start;

  /// True when the list has an intro, or says there is none: either way, a
  /// spot learned from the person's own skips is not needed.
  final bool introKnown;

  static const none = SkipTimes([]);
}

Duration? _sec(Object? v) => v is num && v >= 0 ? Duration(milliseconds: (v * 1000).round()) : null;
Duration? _ms(Object? v) => v is num && v >= 0 ? Duration(milliseconds: v.round()) : null;

SkipSpot? _spot(SkipKind kind, Object? raw) {
  if (raw is! Map) return null;
  final start = _sec(raw['start_sec']) ?? _ms(raw['start_ms']);
  final end = _sec(raw['end_sec']) ?? _ms(raw['end_ms']);
  if (start == null || end == null || end - start < const Duration(seconds: 2)) return null;
  return SkipSpot(kind, start, end);
}

/// Reads IntroDB's `/segments` reply. Its `outro` is the end credits. Its
/// `post_credits` scene is never skipped. Null when the reply is not one.
SkipTimes? parseSkipTimes(Object? json) {
  if (json is! Map) return null;
  final intro = _spot(SkipKind.intro, json['intro']);
  final spots = [?_spot(SkipKind.recap, json['recap']), ?intro, ?_spot(SkipKind.credits, json['outro'])];
  final after = json['post_credits'];
  return SkipTimes(spots, introKnown: intro != null || json['no_intro'] == true, postCredits: after is Map && (after['start_sec'] ?? after['start_ms']) is num);
}

// Answers this run, by what was asked. Failures are not kept, so a later try can work.
final _known = <String, SkipTimes>{};

/// Forgets the answers kept this run. For tests.
void clearSkipTimes() => _known.clear();

/// The season and episode in an episode's video id, `tt1234567:2:5`.
(String, int, int)? episodeOf(String videoId) {
  final p = videoId.split(':');
  if (p.length != 3 || !_imdb.hasMatch(p[0])) return null;
  final s = int.tryParse(p[1]), e = int.tryParse(p[2]);
  return s == null || e == null ? null : (p[0], s, e);
}

final _imdb = RegExp(r'^tt\d+$');

/// Asks IntroDB once per episode, or per film when [movie], and keeps the
/// answer for the rest of the run. Only IMDb ids are asked. Null when the list
/// could not be reached within 4 seconds; [SkipTimes.none] when it knows nothing.
Future<SkipTimes?> skipTimesFor(String videoId, {bool movie = false}) async {
  if (!skipTimesOn) return null;
  final Map<String, String> query;
  if (movie) {
    if (!_imdb.hasMatch(videoId)) return null;
    query = {'imdb_id': videoId, 'is_movie': 'true'};
  } else {
    final ep = episodeOf(videoId);
    if (ep == null) return null;
    query = {'imdb_id': ep.$1, 'season': '${ep.$2}', 'episode': '${ep.$3}'};
  }
  final key = query.values.join(':');
  if (_known[key] case final have?) return have;
  try {
    final r = await (skipTimesHttp ?? _shared).get(Uri.https(skipTimesHost, '/segments', query), headers: {'accept': 'application/json'}).timeout(_wait);
    if (r.statusCode == 404) return _known[key] = SkipTimes.none;
    if (r.statusCode != 200) {
      vlog.info('skip', '$skipTimesHost answered ${r.statusCode}');
      return null;
    }
    final got = parseSkipTimes(jsonDecode(utf8.decode(r.bodyBytes)));
    if (got == null) {
      vlog.info('skip', '$skipTimesHost sent a reply Vesper cannot read');
      return null;
    }
    return _known[key] = got;
  } on TimeoutException {
    vlog.info('skip', '$skipTimesHost did not answer in time');
  } catch (_) {
    // Never the error's own text: it can quote the address.
    vlog.info('skip', '$skipTimesHost could not be reached');
  }
  return null;
}

/// The list's credits are offered only when something follows them. Credits
/// that run to within this much of the end are left to Up next.
const creditsNearEnd = Duration(seconds: 20);

/// A spot learned from the person's own skips shows this much before its start.
const learnedLead = Duration(seconds: 2);

bool _inside(SkipSpot s, Duration position) => position >= s.start && s.to - position >= const Duration(seconds: 2);

/// What can be skipped at [position], in this order of trust:
///
/// 1. The file's own chapter names ([skipAt]).
/// 2. The skip-times list ([online]), for any part the chapters do not name.
///    Its credits only when they end well before the file does.
/// 3. An intro learned from the person's own skips of this show ([learned]),
///    only when neither the chapters nor the list know the intro.
SkipSpot? skipFrom(List<WatchChapter> chapters, Duration position, Duration length, {SkipTimes? online, SkipSpot? learned}) {
  final own = skipAt(chapters, position, length);
  if (own != null) return own;
  final named = {for (final c in chapters) ?skipAt(chapters, c.start, length)?.kind};
  for (final s in online?.spots ?? const <SkipSpot>[]) {
    if (named.contains(s.kind)) continue;
    if (length > Duration.zero && (s.start >= length || (s.kind == SkipKind.credits && s.to > length - creditsNearEnd))) continue;
    final spot = length > Duration.zero && s.to > length ? SkipSpot(s.kind, s.start, length) : s;
    if (_inside(spot, position)) return spot;
  }
  if (learned == null || named.contains(SkipKind.intro) || (online?.introKnown ?? false)) return null;
  final early = learned.start - learnedLead;
  final spot = SkipSpot(SkipKind.intro, early < Duration.zero ? Duration.zero : early, learned.to);
  return _inside(spot, position) ? spot : null;
}
