import '../sources/normalize.dart';
import 'stremio.dart';

// Filler episodes of anime, from Anime Filler List (animefillerlist.com), the
// list fans keep. It has no feed for apps, so Vesper reads its pages: the
// index of shows once a run, then one show's episode table. The table gives
// every episode's number, kind and first air date. The dates are how Vesper
// makes sure its own episode numbers line up with the list's before it tags
// anything, so a show it cannot line up gets no tags rather than wrong ones.
// The owner chose this source on 2026-11-06. See ADR 0016.

const fillerSite = 'https://www.animefillerlist.com';

/// What the list says an episode is. Canon episodes get no tag.
enum FillerKind { filler, mixed }

/// One row of a show's episode table.
class FillerRow {
  const FillerRow(this.number, this.kind, this.aired);
  final int number;

  /// Null for canon, and for anime canon, which is story the anime added that
  /// still counts.
  final FillerKind? kind;
  final DateTime? aired;
}

/// How much of the episodes that have a date on both sides must air within
/// [_sameDay] of the list's for the numbers to be trusted.
const fillerAgreeLeast = 0.7;
const _sameDay = Duration(days: 2);

final _link = RegExp(r'<a href="/shows/([^"/#?]+)">([^<]+)</a>');
final _row = RegExp(r'<tr class="([a-z_/]+)[^"]*" id="eps-(\d+)">(.*?)</tr>', dotAll: true);
final _date = RegExp(r'<td class="Date">(\d{4}-\d{2}-\d{2})</td>');
final _spaces = RegExp(r'\s+');
final _bracket = RegExp(r'\s*\(([^)]*)\)\s*$');

String _plain(String s) => s.replaceAll('&#039;', "'").replaceAll('&amp;', '&').replaceAll('&quot;', '"').replaceAll('&#39;', "'");
String _key(String s) => norm(_plain(s)).replaceAll(_spaces, ' ');

/// The list's shows: each one's names, as the list writes them, by its page.
/// "Bleach: Thousand-Year Blood War (Bleach: Sennen Kessen-hen)" is known by
/// both names.
Map<String, String> parseFillerIndex(String html) {
  final out = <String, String>{};
  final links = [for (final m in _link.allMatches(html)) (slug: m.group(1)!, name: _plain(m.group(2)!).trim())];
  void add(String n, String slug) {
    final k = _key(n);
    if (k.isNotEmpty) out.putIfAbsent(k, () => slug);
  }

  // A show's own full name wins over another's name in brackets, such as
  // "One Pace (One Piece)", which must not take One Piece's place.
  for (final l in links) {
    add(l.name, l.slug);
  }
  for (final l in links) {
    add(l.name.replaceFirst(_bracket, ''), l.slug);
  }
  for (final l in links) {
    if (_bracket.firstMatch(l.name)?.group(1) case final other?) add(other, l.slug);
  }
  return out;
}

/// The page for a show named [name], or null when the list has no such show.
String? fillerSlugFor(Map<String, String> index, String name) => index[_key(name)];

/// A show page's episode table, in order.
List<FillerRow> parseFillerShow(String html) => [
  for (final m in _row.allMatches(html))
    FillerRow(
      int.parse(m.group(2)!),
      switch (m.group(1)!) {
        'filler' => FillerKind.filler,
        'mixed_canon/filler' => FillerKind.mixed,
        _ => null,
      },
      DateTime.tryParse('${_date.firstMatch(m.group(3)!)?.group(1) ?? ''}T00:00:00Z'),
    ),
];

/// Which of a show's [videos] the list marks, by video id. Episodes are lined
/// up by their place counted across the seasons, as fans number them, when
/// the air dates agree; else each by its own air date where only one of the
/// list's episodes aired that day. Specials are never tagged. Empty when
/// nothing lines up.
Map<String, FillerKind> matchFiller(List<MetaVideo> videos, List<FillerRow> rows) {
  if (rows.isEmpty) return const {};
  final eps = [
    for (final v in videos)
      if ((v.season ?? 0) > 0 && v.episode != null) v,
  ]..sort((a, b) => a.season != b.season ? a.season!.compareTo(b.season!) : a.episode!.compareTo(b.episode!));
  final byNumber = {for (final r in rows) r.number: r};
  DateTime? aired(MetaVideo v) => DateTime.tryParse(v.released ?? '')?.toUtc();
  bool near(DateTime a, DateTime b) => a.difference(b).abs() <= _sameDay;

  // Counted across the seasons.
  var both = 0, agree = 0;
  for (final (i, v) in eps.indexed) {
    final r = byNumber[i + 1];
    final a = aired(v);
    if (r?.aired == null || a == null) continue;
    both++;
    if (near(a, r!.aired!)) agree++;
  }
  final byNumbers = both > 0 && agree / both >= fillerAgreeLeast;

  // Each by its own day, where that day is not shared.
  final byDay = <String, List<FillerRow>>{};
  for (final r in rows) {
    if (r.aired case final d?) (byDay['${d.year}-${d.month}-${d.day}'] ??= []).add(r);
  }
  FillerRow? onDay(DateTime a) {
    final same = {
      for (final d in [a.subtract(const Duration(days: 1)), a, a.add(const Duration(days: 1))]) ...?byDay['${d.year}-${d.month}-${d.day}'],
    };
    return same.length == 1 ? same.first : null;
  }

  final out = <String, FillerKind>{};
  for (final (i, v) in eps.indexed) {
    final a = aired(v);
    final r = byNumber[i + 1];
    // By number only where this episode's own day agrees, or one side has
    // none, so numbers that drift apart late in a long show never shift
    // tags onto the wrong episodes.
    final row = byNumbers && r != null && (a == null || r.aired == null || near(a, r.aired!)) ? r : (a == null ? null : onDay(a));
    if (row?.kind case final k?) out[v.id] = k;
  }
  return out;
}

/// Whether [m] looks like anime, so the list is worth asking.
bool looksLikeAnime(Meta m) {
  if (m.type != 'series') return false;
  final drawn = m.genres.any((g) => const {'animation', 'anime'}.contains(g.toLowerCase()));
  if (!drawn) return false;
  final where = '${m.country ?? ''} ${m.language ?? ''}'.toLowerCase();
  return where.trim().isEmpty || where.contains('japan') || where.contains('ja');
}

/// Whether [m], a show or a film, is anime, for its subtitles' font. An anime
/// addon's own id, or an Anime genre, says so. Animation alone only counts
/// once the full details say it is from Japan, so cartoons from elsewhere don't.
bool isAnime(MetaPreview m) {
  if (const ['kitsu:', 'mal:', 'anilist:', 'anidb:'].any(m.id.startsWith)) return true;
  final genres = {for (final g in m.genres) g.toLowerCase()};
  if (genres.contains('anime')) return true;
  if (!genres.contains('animation') || m is! Meta) return false;
  final where = '${m.country ?? ''} ${m.language ?? ''}'.toLowerCase();
  return where.contains('japan') || where.split(RegExp(r'[\s,]+')).contains('ja');
}

/// The tag's words.
String fillerLabel(FillerKind k) => switch (k) {
  FillerKind.filler => 'Filler',
  FillerKind.mixed => 'Part filler',
};
