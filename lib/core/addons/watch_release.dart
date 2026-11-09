import 'vesper_catalog.dart';

// When a film reaches cinemas, and then streaming, where the person lives, so
// a film that is only in cinemas says so instead of looking like nothing was
// found. From TMDB's release dates, through Vesper Catalog. See ADR 0016.

/// A film's cinema and streaming dates. Either can be unknown.
class FilmRelease {
  const FilmRelease({this.cinema, this.streaming});
  final DateTime? cinema;

  /// When it can be bought, rented or streamed at home.
  final DateTime? streaming;
}

/// After this long in cinemas with no streaming date known, a film is taken
/// to be out at home: TMDB often leaves that date out for older films.
const cinemaRunMost = Duration(days: 150);

// TMDB's release types: 2 a limited cinema release, 3 a wide one, 4 digital.
const _limited = 2, _wide = 3, _digital = 4;

/// Reads a `/movie/{id}/release_dates` reply. The person's country first,
/// then the US for any date it lacks.
FilmRelease readRelease(Object? reply, String region) {
  final results = reply is Map && reply['results'] is List ? (reply['results'] as List).whereType<Map>().toList() : const <Map>[];
  List<(int, DateTime)> datesIn(String country) => [
    for (final r in results.where((r) => r['iso_3166_1'] == country))
      for (final d in r['release_dates'] is List ? (r['release_dates'] as List).whereType<Map>() : const <Map>[])
        if (d['type'] case final int type)
          if (DateTime.tryParse('${d['release_date']}') case final at?) (type, at.toUtc()),
  ];
  DateTime? first(List<(int, DateTime)> dates, Set<int> types) {
    final at = [for (final (t, d) in dates) if (types.contains(t)) d]..sort();
    return at.firstOrNull;
  }

  DateTime? pick(Set<int> types) => first(datesIn(region), types) ?? first(datesIn('US'), types);
  return FilmRelease(cinema: pick({_wide}) ?? pick({_limited}), streaming: pick({_digital}));
}

/// What a film's page says while it is not out at home yet: a short tag and
/// one line. Null once it can be streamed, or when nothing is known.
({String tag, String line})? releaseNote(FilmRelease r, DateTime now) {
  final cinema = r.cinema;
  final home = r.streaming;
  if (home != null && !home.isAfter(now)) return null;
  // A date still ahead is often the studio's plan, not a promise, so it is worded as expected.
  final homeLine = home == null ? null : 'Expected on streaming from ${releaseDay(home)}';
  if (cinema != null && cinema.isAfter(now)) {
    return (tag: 'Coming to cinemas', line: ['In cinemas from ${releaseDay(cinema)}', ?homeLine].join('. '));
  }
  if (cinema != null) {
    if (home == null && now.difference(cinema) > cinemaRunMost) return null;
    return (tag: 'In cinemas', line: homeLine ?? 'Not out for streaming yet');
  }
  return homeLine == null ? null : (tag: 'Coming soon', line: homeLine);
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// "October 6, 2026".
String releaseDay(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

/// Whether a film released on [released] (an ISO date, as addons send it) in
/// [year] could still be on its way to streaming, so its dates are worth
/// asking for. Unknown dates are asked.
bool mayBeInCinemas(String? released, String? year, DateTime now) {
  final at = DateTime.tryParse(released ?? '');
  if (at != null) return now.difference(at) < const Duration(days: 400);
  final y = int.tryParse((year ?? '').split(RegExp(r'\D')).first);
  return y == null || y >= now.year - 1;
}

/// Asks TMDB for film [imdb]'s dates. Null when TMDB has no such film.
Future<FilmRelease?> releaseFor(VesperCatalogClient c, String imdb) async {
  final id = await c.tmdbIdFor('movie', imdb, soon: false);
  if (id == null) return null;
  return readRelease(await c.tmdb('/movie/$id/release_dates'), c.region);
}
