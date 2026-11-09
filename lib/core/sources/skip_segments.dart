import 'dart:convert';

import 'package:http/http.dart' as http;

const _wait = Duration(seconds: 8);

/// A part to skip, from [start] to [end] seconds: intro, recap or credits.
typedef SkipPart = ({String kind, double start, double end});

/// What each kind is called on its key.
const skipNames = {'intro': 'Skip Intro', 'recap': 'Skip Recap', 'credits': 'Skip Credits'};

/// IntroDB (introdb.app), a free, open, community list of intro, recap and
/// credits times by IMDb id, season and episode, and AniSkip (aniskip.com)
/// for anime by MyAnimeList id. No key and no account for either.
class SkipSegments {
  SkipSegments({http.Client? client}) : _http = client ?? http.Client();
  final http.Client _http;

  Future<Object?> _get(Uri uri) async {
    try {
      final res = await _http.get(uri, headers: const {'Accept': 'application/json'}).timeout(_wait);
      if (res.statusCode != 200) return null;
      return jsonDecode(utf8.decode(res.bodyBytes));
    } on Object {
      return null;
    }
  }

  static double? _sec(Object? seg, String s, String ms) {
    if (seg is! Map) return null;
    final a = seg[s];
    if (a is num) return a.toDouble();
    final b = seg[ms];
    return b is num ? b / 1000 : null;
  }

  static SkipPart? _part(Object? seg, String kind) {
    final start = _sec(seg, 'start_sec', 'start_ms');
    final end = _sec(seg, 'end_sec', 'end_ms');
    return start == null || end == null || end <= start ? null : (kind: kind, start: start, end: end);
  }

  /// IntroDB's parts for a film (no season) or an episode.
  Future<List<SkipPart>> introDb(String imdb, {int? season, int? episode}) async {
    final j = await _get(Uri.https('api.introdb.app', '/segments', {
      'imdb_id': imdb,
      if (season != null) 'season': '$season',
      if (episode != null) 'episode': '$episode',
      if (season == null) 'is_movie': 'true',
    }));
    if (j is! Map) return const [];
    final seg = j['segments'] is Map ? j['segments'] as Map : j;
    return [?_part(seg['intro'], 'intro'), ?_part(seg['recap'], 'recap'), ?_part(seg['outro'] ?? seg['credits'], 'credits')];
  }

  /// AniSkip's opening and ending for an anime episode by MyAnimeList id.
  Future<List<SkipPart>> aniSkip(String mal, int episode) async {
    final uri = Uri.parse('https://api.aniskip.com/v2/skip-times/$mal/$episode?types[]=op&types[]=ed&types[]=recap&episodeLength=0');
    final j = await _get(uri);
    final list = j is Map && j['results'] is List ? j['results'] as List : const [];
    return [
      for (final r in list)
        if (r is Map && r['interval'] is Map)
          if (((r['interval'] as Map)['startTime'] as num?)?.toDouble() case final a?)
            if (((r['interval'] as Map)['endTime'] as num?)?.toDouble() case final b? when b > a)
              (kind: switch (r['skipType']) { 'op' => 'intro', 'ed' => 'credits', _ => 'recap' }, start: a, end: b),
    ];
  }
}
