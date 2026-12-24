// Anime season numbers for Vesper Catalog. TMDB often lumps an anime's
// seasons into one long season (Frieren as one season of 38), while stream
// addons, skip times and subtitles look episodes up by the usual IMDb-style
// numbers (28, then 10). Cinemeta, Stremio's public catalog, numbers them the
// usual way, so for anime its season and episode split is used, with TMDB's
// words and pictures kept wherever the two line up. Pure, so tests can feed it
// hand-written replies. The owner asked for this on 2026-11-06. ADR 0016.

/// Cinemeta's details for a series, which list its episodes. Public, no key.
String cinemetaSeriesUrl(String imdb) => 'https://v3-cinemeta.strem.io/meta/series/$imdb.json';

// TMDB's Animation, the same number for films and series.
const _animation = 16;

/// Two air dates this close are the same episode.
const animePairWithin = Duration(days: 2);

// Cinemeta builds every thumbnail from one pattern on this host, whether or
// not a picture is there.
const _genericThumbs = 'episodes.metahub.space';

final _placeholder = RegExp(r'^(episode|ep\.?)\s*\d+$', caseSensitive: false);

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
int? _int(Object? v) => v is int ? v : (v is num && v == v.roundToDouble() ? v.toInt() : null);

/// Whether TMDB's details [d] are Japanese animation: Animation made in
/// Japan, or anything first made in Japanese.
bool tmdbIsAnime(Map d) {
  if (d['original_language'] == 'ja') return true;
  final genres = d['genres'];
  final drawn = genres is List && genres.any((g) => g is Map && g['id'] == _animation);
  final where = d['origin_country'];
  return drawn && where is List && where.contains('JP');
}

/// The episodes in Cinemeta's [reply] for [imdb], in the shape Vesper Catalog
/// sends: one per season and episode number, each id built here. Empty when
/// the reply is for another title or holds none.
List<Map<String, Object?>> cinemetaEpisodes(String imdb, Object? reply) {
  final meta = reply is Map ? reply['meta'] : null;
  if (meta is! Map) return const [];
  if (meta['id'] case final String id when id != imdb) return const [];
  final videos = meta['videos'];
  if (videos is! List) return const [];
  final seen = <String>{};
  final out = <Map<String, Object?>>[];
  for (final v in videos) {
    if (v is! Map) continue;
    final s = _int(v['season']);
    final n = _int(v['episode'] ?? v['number']);
    if (s == null || n == null || s < 0 || s >= 1000 || n < 1 || n >= 100000) continue;
    if (!seen.add('$s:$n')) continue;
    final name = _str(v['name']) ?? _str(v['title']) ?? 'Episode $n';
    final thumb = _str(v['thumbnail']);
    final aired = DateTime.tryParse(_str(v['released']) ?? _str(v['firstAired']) ?? '');
    out.add({
      'id': '$imdb:$s:$n',
      'title': name,
      'name': name,
      'season': s,
      'episode': n,
      'overview': ?(_str(v['overview']) ?? _str(v['description'])),
      'thumbnail': ?(thumb != null && thumb.startsWith('https://') ? thumb : null),
      'released': ?aired?.toUtc().toIso8601String(),
    });
  }
  return out;
}

/// Cinemeta's numbering with TMDB's words and pictures, and which TMDB
/// season's poster still fits each new season.
class AnimeNumbers {
  const AnimeNumbers(this.videos, this.posterFrom);
  final List<Map<String, Object?>> videos;

  /// For a season in [videos], the TMDB season whose poster it may show.
  final Map<int, int> posterFrom;
}

int _season(Map v) => v['season'] as int;
int _episode(Map v) => v['episode'] as int;

List<Map<String, Object?>> _inOrder(Iterable<Map<String, Object?>> l) =>
    l.toList()..sort((a, b) => _season(a) != _season(b) ? _season(a) - _season(b) : _episode(a) - _episode(b));

Map<int, int> _counts(List<Map> l) {
  final out = <int, int>{};
  for (final v in l) {
    out[_season(v)] = (out[_season(v)] ?? 0) + 1;
  }
  return out;
}

bool _sameCounts(Map<int, int> a, Map<int, int> b) => a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

bool _near(Object? a, Object? b) {
  final x = DateTime.tryParse('${a ?? ''}');
  final y = DateTime.tryParse('${b ?? ''}');
  return x != null && y != null && x.difference(y).abs() <= animePairWithin;
}

bool _generic(Object? thumb) => thumb is String && (Uri.tryParse(thumb)?.host ?? '') == _genericThumbs;

// Cinemeta's own name for an episode, unless it only says "Episode 4".
String? _realName(Map c) {
  final n = _str(c['name']);
  return n == null || _placeholder.hasMatch(n) ? null : n;
}

// One episode under Cinemeta's numbers, with TMDB's pictures and words; its name is Cinemeta's, the one Stremio
// apps show and stream addons go by (the owner, 2026-12-23: Yu Yu Hakusho's names differed from the phone's).
Map<String, Object?> _paired(Map<String, Object?> c, Map<String, Object?> t) {
  final title = _str(t['name']);
  final name = _realName(c) ?? (title == null || _placeholder.hasMatch(title) ? c['name'] : title);
  final cThumb = c['thumbnail'];
  return {
    'id': c['id'],
    'title': name,
    'name': name,
    'season': c['season'],
    'episode': c['episode'],
    'overview': ?(t['overview'] ?? c['overview']),
    'thumbnail': ?(cThumb != null && !_generic(cThumb) ? cThumb : (t['thumbnail'] ?? cThumb)),
    'released': ?(t['released'] ?? c['released']),
    'runtime': ?t['runtime'],
  };
}

/// TMDB's episodes [tmdb] renumbered by Cinemeta's [cinemeta], both in the
/// shape Vesper Catalog sends. Episodes outside the specials pair by their
/// place counted across the seasons, and only when their air dates are
/// within [animePairWithin]; an episode that does not pair is Cinemeta's own.
/// Specials are Cinemeta's, or TMDB's when Cinemeta has none. Null, so
/// TMDB's stay exactly as they are, when Cinemeta has no episodes outside
/// the specials or splits the seasons just as TMDB does.
AnimeNumbers? renumberAnime(List<Map<String, Object?>> tmdb, List<Map<String, Object?>> cinemeta) {
  final tRegular = _inOrder(tmdb.where((v) => _season(v) > 0));
  final cRegular = _inOrder(cinemeta.where((v) => _season(v) > 0));
  if (cRegular.isEmpty || _sameCounts(_counts(tRegular), _counts(cRegular))) return null;
  final cSpecials = _inOrder(cinemeta.where((v) => _season(v) == 0));
  final tSpecials = _inOrder(tmdb.where((v) => _season(v) == 0));
  final videos = [...cSpecials.isEmpty ? tSpecials : cSpecials];
  // Which TMDB seasons each new season's paired episodes came from.
  final sources = <int, Set<int>>{};
  for (final (i, c) in cRegular.indexed) {
    final t = i < tRegular.length ? tRegular[i] : null;
    if (t != null && _near(c['released'], t['released'])) {
      videos.add(_paired(c, t));
      (sources[_season(c)] ??= {}).add(_season(t));
    } else {
      videos.add(c);
    }
  }
  // A season keeps a TMDB poster only when its paired episodes all came from
  // one TMDB season that no other season drew on, so the picture still
  // belongs to it. A lumped season fits none of the seasons cut from it.
  final drawnOn = <int, int>{};
  for (final from in sources.values) {
    for (final m in from) {
      drawnOn[m] = (drawnOn[m] ?? 0) + 1;
    }
  }
  final posterFrom = <int, int>{
    for (final e in sources.entries)
      if (e.value.length == 1 && drawnOn[e.value.single] == 1) e.key: e.value.single,
    if (cSpecials.isEmpty && tSpecials.isNotEmpty) 0: 0,
  };
  return AnimeNumbers(videos, posterFrom);
}

/// An anime TMDB already splits as Cinemeta does: each episode keeps TMDB's pictures and words where the two air
/// within [animePairWithin] of each other, under Cinemeta's name; one whose dates disagree is Cinemeta's own.
List<Map<String, Object?>> withCinemetaNames(List<Map<String, Object?>> tmdb, List<Map<String, Object?>> cinemeta) {
  final byId = {for (final c in cinemeta) c['id']: c};
  return [
    for (final t in tmdb)
      if (byId[t['id']] case final c?) _near(c['released'], t['released']) ? {...t, 'title': _realName(c) ?? t['title'], 'name': _realName(c) ?? t['name']} : c else t,
  ];
}
