import 'skip_times.dart' show episodeOf;
import 'stremio.dart' show CastMember;
import 'vesper_catalog.dart';
import 'vesper_catalog_meta.dart' show imdbIdPattern, tmdbImage;

// Who is in the episode or film playing, from TMDB, for the player's pause
// screen: a light version of Prime's X-Ray, for the whole episode rather than
// the scene. Only the title's ids are sent. Added 2026-11-06 at the owner's
// request. See docs/SECURITY.md.

/// Off in tests, so a test never reaches TMDB unless it means to.
bool watchCastOn = true;

/// The series' regulars that lead an episode's list. Its guest stars come
/// next, then the rest of the regulars, so the few people a screen has room
/// for include the guests.
const castRegularsFirst = 3;

/// At most this many people are kept for one episode or film.
const castKept = 12;

/// Reads a TMDB credits reply: a film's `/movie/{id}/credits`, or an
/// episode's `/tv/{id}/season/{s}/episode/{e}/credits`, whose `cast` is the
/// regulars and `guest_stars` the guests. Each in TMDB's own order, a person
/// once, the first [castKept]. Empty when the reply is not one.
List<CastMember> parseCast(Object? json) {
  if (json is! Map) return const [];
  final regulars = _people(json['cast']);
  final guests = _people(json['guest_stars']);
  final ordered = [...regulars.take(castRegularsFirst), ...guests, ...regulars.skip(castRegularsFirst)];
  final seen = <Object>{};
  final out = <CastMember>[];
  for (final p in ordered) {
    final name = _text(p['name']);
    if (name == null || !seen.add(p['id'] is int ? p['id'] as int : name)) continue;
    out.add(CastMember(name, character: _text(p['character']), photo: tmdbImage(p['profile_path'], 'w185')));
    if (out.length == castKept) break;
  }
  return out;
}

List<Map> _people(Object? list) {
  final all = list is List ? list.whereType<Map>().toList() : <Map>[];
  int order(Map m) => m['order'] is int ? m['order'] as int : 1 << 20;
  // A stable sort, so people with no order keep the reply's own.
  final indexed = [for (var i = 0; i < all.length; i++) (i, all[i])]..sort((a, b) => order(a.$2) != order(b.$2) ? order(a.$2) - order(b.$2) : a.$1 - b.$1);
  return [for (final (_, m) in indexed) m];
}

String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// Who is in film [videoId], `tt1234567`, or episode [videoId],
/// `tt1234567:2:5`. Sends TMDB only the IMDb id, then TMDB's own id with the
/// season and episode. Empty when TMDB has no such title. Throws
/// `TmdbFailure` when TMDB cannot be reached or answers badly.
Future<List<CastMember>> castFor(VesperCatalogClient c, {required bool film, required String videoId}) async {
  if (film) {
    if (!imdbIdPattern.hasMatch(videoId)) return const [];
    final id = await c.tmdbIdFor('movie', videoId, soon: false);
    return id == null ? const [] : parseCast(await c.tmdb('/movie/$id/credits'));
  }
  final ep = episodeOf(videoId);
  if (ep == null || !imdbIdPattern.hasMatch(ep.$1)) return const [];
  final id = await c.tmdbIdFor('tv', ep.$1, soon: false);
  return id == null ? const [] : parseCast(await c.tmdb('/tv/$id/season/${ep.$2}/episode/${ep.$3}/credits'));
}

/// A web search for [name], which a person opens by clicking someone in the
/// cast. Only the name goes, and only in the person's own browser.
String castSearchLink(String name) => 'https://www.google.com/search?q=${Uri.encodeQueryComponent(name.trim())}';
