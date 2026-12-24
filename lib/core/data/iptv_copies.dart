import '../addons/streams.dart';
import '../addons/watch_streams.dart';
import '../db.dart';
import '../sources/titles.dart';
import '../store.dart';
import '../library.dart' show mediaShownAs;
import 'title_data.dart';

/// The group the source's own copies come in among a title's streams. Below any addon's id, so never one of theirs.
const iptvCopiesId = -7;
const iptvCopiesName = 'Your IPTV';

/// Add-ons off with Lumen's catalog (the owner, 2026-12-23): a film or series of Lumen's rows plays from the TV
/// source, its copies found by name. A kept language first (Settings → Movies' languages), English when none
/// is kept, then the others; each is a stream of its own, so the player's Sources lists every version.
extension IptvCopies on Store {
  /// The source's copies of [name] ([kind] 'movie' or 'series'), best language first. Rows of `item`.
  List<Row0> iptvCopiesOf(String kind, String name) {
    final base = readTitle(name, kind: kind).key;
    final stem = base.substring(0, base.lastIndexOf('|'));
    if (stem.isEmpty) return const [];
    final rows = sql(
      "SELECT i.id, i.title, i.name, i.source_id, i.remote_id, i.ext, i.url, i.quality, i.hdr, COALESCE(i.lang, '') lang FROM item i "
      "WHERE i.kind = ? AND i.title_key >= ? AND i.title_key < ? AND ${mediaShownAs('i', byLanguage: false)} LIMIT 40",
      [kind, '$stem|', '$stem|~'],
    );
    final kept = vodLangs;
    int rank(Row0 r) {
      final l = r['lang'] as String;
      if (kept.isNotEmpty) return kept.contains(l) ? 0 : (l.isEmpty ? 2 : 3);
      return l == 'en' ? 0 : (l.isEmpty ? 1 : 2);
    }

    return rows.toList()..sort((a, b) => rank(a) - rank(b));
  }

  /// Those copies as streams for [id] ("tt…" for a film, "tt…:2:5" for an episode); the addresses are made now,
  /// held in memory only, never stored or logged (rule 3). [name] is the title's name in Lumen's catalog.
  Future<StreamGroup> iptvStreams(String type, String id, String name) async {
    final series = type == 'series';
    final copies = iptvCopiesOf(series ? 'series' : 'movie', name);
    final parts = id.split(':');
    final season = parts.length >= 3 ? int.tryParse(parts[parts.length - 2]) : null;
    final number = parts.length >= 3 ? int.tryParse(parts.last) : null;
    final out = <Map<String, Object?>>[];
    var asked = 0;
    for (final c in copies) {
      Playable? p;
      if (!series) {
        p = await playMovie(c['id'] as String);
      } else if (season != null && number != null) {
        // a show's episodes are read from the source the first time (a few copies at most)
        if (asked++ >= 3) continue;
        List<Row0> eps;
        try {
          eps = await episodes(c['id'] as String);
        } catch (_) {
          continue;
        }
        final e = eps.where((x) => x['season'] == season && x['number'] == number).firstOrNull;
        if (e != null) p = await playEpisode(e);
      }
      if (p == null) continue;
      final lang = languageNames[c['lang']];
      out.add({
        'url': p.url,
        'name': iptvCopiesName,
        // what the player's Sources shows: the language, then the provider's own name of the copy
        'description': [?lang, '${c['name']}'].join('\n'),
      });
    }
    return StreamGroup(addonId: iptvCopiesId, addonName: iptvCopiesName, streams: parseStreams({'streams': out}, addonId: iptvCopiesId, addonName: iptvCopiesName));
  }
}
